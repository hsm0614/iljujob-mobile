import 'package:iljujob/utils/work_days.dart';
import 'package:iljujob/data/services/ari_ask_service.dart';
import 'package:iljujob/presentation/ari/ari_ask_sheet.dart' show showAriAskSheet;
import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/widget/app_kit.dart' show AppFilterPill, AppStatusChip, AppTone;
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/utils/apply_cancel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:intl/intl.dart';

import 'chat_room_screen.dart';
import 'chat_room_helpers.dart' show parseServerTime;
import '../phone_interview/phone_interview_status.dart';
import '../../config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'dart:async';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:iljujob/widget/push_permission.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/widget/ad_banner_widget.dart';
import 'package:iljujob/widget/safe_snackbar.dart';
import '../../config/messages.dart';

/// 채팅 목록 미리보기 한 줄. 마지막 말이 아리(bot)면 '아리: ' — 사람 말과 구분(12-06 대표)
String chatPreviewText(String lastMessage, String senderType, {bool isMine = false}) {
  if (lastMessage.isEmpty) return '대화가 시작되지 않았어요';
  if (senderType == 'bot') return '아리: $lastMessage';
  return '${isMine ? '나: ' : ''}$lastMessage';
}

class ChatListScreen extends StatefulWidget {
  final VoidCallback? onMessagesRead;
  final bool isClient;
  String get screenName => isClient ? 'client_chat_list' : 'worker_chat_list';

  /// 아리 대화에서 화면 열기를 골랐을 때 — 메인 화면이 탭을 바꿔 처리한다(못 하면 false)
  final bool Function(String route, Map<String, dynamic> args)? onAriOpen;

  const ChatListScreen({super.key, this.isClient = false, this.onMessagesRead, this.onAriOpen});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen>
    with WidgetsBindingObserver {
  // ====== State ======
  List<dynamic> chatRooms = [];
  bool isLoading = true;
  String get userType => widget.isClient ? 'client' : 'worker';
  int? myId;
  bool _showNotificationBanner = false;
  IO.Socket? _socket;
  Timer? _listRefreshTimer;
  Timer? _interviewRefresh;
  String _query = '';
  ChatFilter _filter = ChatFilter.all;
  bool _loadFailed = false; // 못 불러온 것을 '채팅이 없어요'로 보이지 않게
  final Set<int> _leavingRoomIds = {};
  bool _ariOn = false;

  void _openAri() => showAriAskSheet(context, worker: userType == 'worker', onOpen: widget.onAriOpen);

  @override
  void initState() {
    super.initState();
    AriAskService.enabled().then((v) => mounted && v ? setState(() => _ariOn = true) : null);
    WidgetsBinding.instance.addObserver(this);
    _loadChats();

    // 채팅 진입 자체를 막지 않도록 자동 팝업 대신 상단 배너만 노출합니다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkNotificationBannerNeeded();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listRefreshTimer?.cancel();
    _interviewRefresh?.cancel();
    _socket?.clearListeners();
    _socket?.disconnect();
    _socket = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _interviewRefresh?.cancel();
    if (state == AppLifecycleState.resumed) {
      _fetchChatRooms();
      _socket?.connect();
    }
  }

  Future<void> _checkNotificationBannerNeeded() async {
    final NotificationSettings settings;
    try {
      settings = await FirebaseMessaging.instance.getNotificationSettings();
    } catch (_) {
      return; // 알림 상태를 모르면 배너를 띄우지 않는다
    }
    if (!mounted) return;
    setState(() {
      _showNotificationBanner =
          settings.authorizationStatus != AuthorizationStatus.authorized;
    });
  }

  /* ---------------- 기본 유저 정보 로드 ---------------- */

  Future<void> _loadChats() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (!mounted) return;
    myId = prefs.getInt('userId');
    // 계정 전환 직후에도 현재 탭과 같은 역할로 기록한다.
    ScreenAnalyticsService.instance.logScreenView(widget.screenName);
    await _fetchChatRooms();
    if (!mounted) return;
    widget.onMessagesRead?.call();
    await _initSocket(prefs.getString('userPhone') ?? '');
  }

  /* ---------------- 실시간 목록 갱신 ---------------- */

  // 목록에 소켓이 아예 없어서, 화면을 열어둔 채로는 새 메시지가 와도 갱신되지
  // 않았다(앱을 백그라운드에 보냈다 돌아와야 반영). 새 메시지·새 채팅방 신호를
  // 받아 목록만 다시 불러온다.
  Future<void> _initSocket(String userPhone) async {
    if (_socket != null || userPhone.isEmpty) return;
    final token = await AuthenticatedHttpClient.accessToken();
    if (token.isEmpty) return;

    _socket = IO.io(baseUrl, <String, dynamic>{
      'transports': ['websocket'],
      // 화면마다 새 연결(지금 로그인 토큰으로). 없으면 앱 안에서 첫 소켓 하나를 같이 써서
      // 계정을 바꿔도 처음 토큰으로 보내 알바생 글이 사장님 글로 저장됐다(12-06).
      'forceNew': true,
      'autoConnect': false,
      'reconnection': true,
      'auth': {'token': token},
      'extraHeaders': {'Authorization': 'Bearer $token'},
    });

    _socket!.onConnect((_) {
      _socket!.emit('register_user', {'userPhone': userPhone});
    });

    // 여러 방에서 동시에 오면 요청이 겹치므로 묶어서 한 번만 다시 받는다.
    void refresh(dynamic _) {
      if (!mounted) return;
      _listRefreshTimer?.cancel();
      _listRefreshTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _fetchChatRooms();
      });
    }

    _socket!.on('unreadCountUpdated', refresh);
    _socket!.on('new_chat_room', refresh);
    _socket!.connect();
  }

  /* ---------------- 시간 처리 ---------------- */

  DateTime? _parseServerTime(dynamic v) {
    if (v == null) return null;

    // 이미 DateTime이면 그대로 (로컬 기준)
    if (v is DateTime) return v;

    // 🔹 1) 숫자(타임스탬프)인 경우: UTC라고 가정하지 말고 "그냥" 에폭 기준 시간으로 처리
    if (v is int) {
      final len = v.toString().length;
      if (len >= 16) {
        // 마이크로초
        return DateTime.fromMicrosecondsSinceEpoch(v);
      } else if (len >= 13) {
        // 밀리초
        return DateTime.fromMillisecondsSinceEpoch(v);
      } else {
        // 초
        return DateTime.fromMillisecondsSinceEpoch(v * 1000);
      }
    }

    String s = v.toString().trim();
    if (s.isEmpty) return null;

    // 🔹 2) 숫자 문자열(타임스탬프)도 위와 동일하게 처리
    if (RegExp(r'^\d+$').hasMatch(s)) {
      final n = int.tryParse(s);
      if (n != null) {
        final len = s.length;
        if (len >= 16) {
          return DateTime.fromMicrosecondsSinceEpoch(n);
        } else if (len >= 13) {
          return DateTime.fromMillisecondsSinceEpoch(n);
        } else {
          return DateTime.fromMillisecondsSinceEpoch(n * 1000);
        }
      }
    }

    // 🔹 3) 문자열 날짜 처리
    try {
      // MySQL DATETIME 형식: "2025-11-23 13:15:00"
      if (s.contains(' ') && !s.contains('T')) {
        final dt = DateTime.parse('${s.replaceFirst(' ', 'T')}Z'); // UTC 명시
        return dt.toLocal(); // KST로 변환해서 화면 표시
      }

      // ISO 형식: "2025-11-23T04:15:00.000Z" 또는 "2025-11-23T13:15:00+09:00"
      final dt = DateTime.parse(s);
      return dt.isUtc ? dt.toLocal() : dt;
    } catch (_) {
      return null;
    }
  }

  String _formatTime(dynamic timeValue) {
    final parsedTime = _parseServerTime(timeValue);
    if (parsedTime == null) return '';

    final now = DateTime.now();
    var diff = now.difference(parsedTime);

    // 미래 시간이면 0으로 보정
    if (diff.isNegative) diff = Duration.zero;

    if (diff.inMinutes < 1) {
      return '방금 전';
    }
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}분 전';
    }
    if (diff.inHours < 24) {
      return '${diff.inHours}시간 전';
    }
    if (diff.inDays == 1) {
      return '어제';
    }
    if (diff.inDays < 7) {
      return '${diff.inDays}일 전';
    }

    return DateFormat('MM/dd').format(parsedTime);
  }
  /* ---------------- 채팅방 목록 API ---------------- */

  Future<void> _fetchChatRooms() async {
    _interviewRefresh?.cancel();
    if (chatRooms.isEmpty) setState(() => isLoading = true);
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    // ⚠️ userPhone으로 막지 않는다. 서버는 토큰의 id를 우선으로 신원을 정하고,
    // 카카오/애플로 로그인한 사장님은 prefs에 userPhone이 없다 — 여기서 막으면
    // 채팅방이 멀쩡히 있는데도 목록이 영영 비어 보인다(2026-09-07 client 643).
    final userPhone = prefs.getString('userPhone') ?? '';
    final userId = prefs.getInt('userId');
    if (userPhone.isEmpty && userId == null) {
      _showSnackbar(Msg.loginRequired);
      setState(() => isLoading = false);
      return;
    }

    final url = Uri.parse(
      '$baseUrl/api/chat/list'
      '?userType=$userType'
      '${userId != null ? '&userId=$userId' : ''}'
      '${userPhone.isNotEmpty ? '&userPhone=$userPhone' : ''}',
    );

    try {
      final response = await AuthenticatedHttpClient.get(url);
      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          chatRooms = List.from(data)..sort(compareChatRooms);
          _loadFailed = false;
        });
      } else {
        debugPrint('채팅방 목록 불러오기 실패 (${response.statusCode})');
        _loadFailed = true;
        if (chatRooms.isNotEmpty) _showSnackbar(Msg.chatListFailed);
      }
    } on AuthSessionExpiredException {
      _showSnackbar(Msg.loginRequired);
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/onboarding', (_) => false);
      }
    } catch (e) {
      _loadFailed = true;
      if (chatRooms.isNotEmpty) _showSnackbar(Msg.network);
    } finally {
      if (mounted) {
        setState(() => isLoading = false);
        // 지원자가 시간을 바꾸거나 통화를 마쳐도 사장님 목록에는 새 메시지 신호가 오지 않는다.
        if (widget.isClient && chatRooms.any((c) =>
            const {'awaiting', 'queued', 'calling', 'inbound'}.contains(c['ari_status']))) {
          _interviewRefresh?.cancel();
          _interviewRefresh = Timer(const Duration(seconds: 30), () {
            if (mounted && ModalRoute.of(context)?.isCurrent == true) _fetchChatRooms();
          });
        }
      }
    }
  }

  /* ---------------- 채팅방 나가기 확인 ---------------- */

  Future<void> _confirmLeaveChat(Map chat) async {
    final roomId = int.tryParse(chat['id']?.toString() ?? '');
    if (roomId == null) {
      _showSnackbar('채팅방 정보를 확인할 수 없어요.');
      return;
    }
    final title = (chat['job_title'] ?? '이 채팅방').toString();
    final leaveDescription =
        userType == 'worker'
            ? '채팅 목록에서 사라지고, 확정되지 않은 지원은 취소돼요.\n사장님에게 나갔다는 안내가 가요.'
            : '내 채팅 목록에서만 사라져요.\n알바생에게 채팅이 끝났다는 안내가 가요.';

    final confirm = await showAppSheet(
      context,
      title: '채팅방 나가기',
      message: '$title\n$leaveDescription',
      cancelLabel: '취소',
      confirmLabel: '나가기',
      destructive: true,
    );

    if (confirm == true) {
      await _leaveChatRoom(roomId);
    }
  }

  /* ---------------- 채팅방 나가기 ---------------- */

  Future<void> _leaveChatRoom(int roomId) async {
    if (_leavingRoomIds.contains(roomId)) return;
    final url = Uri.parse('$baseUrl/api/chat/leave/$roomId');
    if (mounted) setState(() => _leavingRoomIds.add(roomId));

    try {
      final response = await AuthenticatedHttpClient.delete(url);

      if (response.statusCode == 200 ||
          response.statusCode == 204 ||
          response.statusCode == 404) {
        _showSnackbar('채팅방을 나갔어요.');
        setState(() {
          chatRooms.removeWhere(
            (r) =>
                r is Map && int.tryParse(r['id']?.toString() ?? '') == roomId,
          );
        });
        widget.onMessagesRead?.call();
      } else if (response.statusCode == 403) {
        _showSnackbar('권한이 없어요.');
      } else {
        debugPrint('채팅방 나가기 실패 (${response.statusCode})');
        _showSnackbar(Msg.chatLeaveFailed);
      }
    } on AuthSessionExpiredException {
      _showSnackbar(Msg.loginRequired);
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/onboarding', (_) => false);
      }
    } catch (e) {
      _showSnackbar(Msg.chatLeaveFailed);
    } finally {
      if (mounted) setState(() => _leavingRoomIds.remove(roomId));
    }
  }

  /* ---------------- 지원 취소 (채팅 목록에서) ---------------- */

  Future<void> _confirmCancelApplication(Map chat) async {
    if (userType != 'worker') {
      _showSnackbar('지원 취소는 구직자만 가능합니다.');
      return;
    }

    final jobId = chat['job_id'];
    if (jobId == null) {
      _showSnackbar('공고 정보가 없어 취소할 수 없어요.');
      return;
    }

    final confirmed = await showApplyCancelConfirm(context, withRule: true);

    if (confirmed) {
      await _cancelApplicationFromChat(chat);
    }
  }

  Future<void> _cancelApplicationFromChat(Map chat) async {
    final jobId = chat['job_id'];
    if (jobId == null) {
      _showSnackbar('공고 정보가 없어 취소할 수 없어요.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final workerId = myId ?? prefs.getInt('userId');

    if (workerId == null) {
      _showSnackbar(Msg.loginExpired);
      return;
    }

    final uri = Uri.parse('$baseUrl/api/applications/cancel');

    try {
      final response = await AuthenticatedHttpClient.postJson(
        uri,
        body: {'jobId': jobId, 'workerId': workerId},
      );

      if (response.statusCode == 200) {
        if (mounted) await showApplyCancelResult(context, response.body);
        await _fetchChatRooms();
      } else {
        String message = Msg.applyCancelFailed;
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['message'] is String) {
            message = data['message'];
          }
        } catch (_) {}
        _showSnackbar(message);
      }
    } on AuthSessionExpiredException {
      _showSnackbar(Msg.loginRequired);
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/onboarding', (_) => false);
      }
    } catch (e) {
      debugPrint('지원 취소 중 오류가 발생했습니다: $e');
      _showSnackbar(Msg.applyCancelFailed);
    }
  }

  /* ---------------- 채팅 아이템 UI ---------------- */

  Future<void> _showChatActions(Map chat) async {
    final roomId = int.tryParse(chat['id']?.toString() ?? '');
    final isLeaving = roomId != null && _leavingRoomIds.contains(roomId);
    final title = (chat['job_title'] ?? '채팅방').toString();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return AppSheetFrame(
          title: title,
          bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (userType == 'worker')
                AppSheetTile(
                  icon: Icons.cancel_outlined,
                  title: '지원 취소',
                  subtitle: '지원이 취소돼요. 다시 하려면 새로 지원해야 해요.',
                  destructive: true,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmCancelApplication(chat);
                  },
                ),
              AppSheetTile(
                icon: Icons.logout_rounded,
                title: '채팅방 나가기',
                subtitle: '목록에서 정리하고 새 메시지 알림을 받지 않아요.',
                trailing:
                    isLeaving
                        ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : null,
                onTap:
                    isLeaving
                        ? null
                        : () {
                          Navigator.pop(sheetContext);
                          _confirmLeaveChat(chat);
                        },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNotificationBanner() {
    if (!_showNotificationBanner) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: AppColors.bgMuted,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Icon(
              Icons.notifications_none_rounded,
              color: AppColors.textSecondary,
              size: 17,
            ),
          ),
          const SizedBox(width: 8),
          // '켜 / 주세요'로 꺾이고 옆 버튼과 '켜기'가 겹쳤다(교차 검토 #14)
          Expanded(
            child: Text(
              keepWords('답변과 출근 확정을 바로 알려 드려요'),
              style: TextStyle(
                fontSize: AppFontSize.body2,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          GestureDetector(
            onTap: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('notification_dialog_shown', true);
              // 이미 거부했으면 OS 가 다시 안 물어서 '켜기'가 아무 일도 안 했다 → 설정으로.
              await requestPushPermission(source: 'chat_list_banner');
              await _checkNotificationBannerNeeded(); // 허용하면 배너 사라짐
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                '알림 켜기',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: AppFontSize.body2,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => _showNotificationBanner = false),
            child: const Icon(
              Icons.close,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatItem(Map chat) {
    final unreadCount =
        userType == 'worker'
            ? (chat['unread_count_worker'] ?? 0)
            : (chat['unread_count_client'] ?? 0);
    final hasUnread = unreadCount > 0;
    final isClient = widget.isClient;
    final stage = chatListStage(chat, isWorker: !isClient);
    final days = dayStatusLine(parseWorkDays(chat['work_days']), isWorker: !isClient);
    final workDay = days == null ? chatWorkDayText(chat) : '';
    final todo = chatHasTodo(chat, isWorker: !isClient);

    String resolveProfileImageUrl(String? url) {
      if (url == null || url.trim().isEmpty) return '';
      if (url.startsWith('http')) return url;
      return '$baseUrl/${url.replaceFirst(RegExp(r'^/+'), '')}';
    }

    final rawUrl =
        userType == 'worker'
            ? (chat['client_thumbnail_url'] ?? '')
            : (chat['user_thumbnail_url'] ?? '');
    final profileImageUrl = resolveProfileImageUrl(rawUrl);

    final lastTime = _formatTime(chat['last_sent_at']);
    final jobTitle = chat['job_title'] ?? '공고 제목 없음';
    final otherParty =
        userType == 'worker'
            ? (chat['client_company_name'] ?? '업체')
            : (chat['user_name'] ?? '알바생');

    final lastMessage = (chat['last_message'] ?? '').toString().trim();
    final lastSenderType = chat['last_sender_type'] ?? '';
    final lastSenderId = chat['last_sender_id'] ?? 0;

    final isMine = myId != null && lastSenderType == userType && lastSenderId == myId;

    final fallbackText =
        userType == 'worker'
            ? (chat['client_company_name'] ?? '업체')
            : (chat['user_name'] ?? '알바생');

    final showCancel = (userType == 'worker');
    final roomId = int.tryParse(chat['id']?.toString() ?? '');
    final isLeaving = roomId != null && _leavingRoomIds.contains(roomId);

    final previewText = chatPreviewText(lastMessage, '$lastSenderType', isMine: isMine);

    return Slidable(
      key: ValueKey('room_${chat['id']}'),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: showCancel ? 0.6 : 0.3,
        children: [
          if (showCancel)
            CustomSlidableAction(
              backgroundColor: AppColors.error,
              onPressed: (_) => _confirmCancelApplication(chat),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  Icon(Icons.cancel_outlined, color: Colors.white),
                  SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '지원 취소',
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: AppFontSize.body2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          CustomSlidableAction(
            backgroundColor: AppColors.textSecondary,
            onPressed: (_) {
              if (isLeaving) return;
              _confirmLeaveChat(chat);
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isLeaving)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(Icons.logout_rounded, color: Colors.white),
                const SizedBox(height: 4),
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '나가기',
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: AppFontSize.body2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      // 2026-10 리디자인(당근 채팅 목록): 떠 있는 카드·안읽음 파란 바탕·'새 메시지' 뱃지(숫자와 중복)·⋯ 버튼
      // → 흰 줄 + 구분선. 누가(굵게) · 무슨 공고 · 마지막 말 순서. 더보기는 길게 누르기/밀기로
      child: Material(
        color: AppColors.bgCard,
        child: InkWell(
          onTap: () => _openRoom(chat),
          onLongPress: () => _showChatActions(chat),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.borderSub)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.bgMuted,
                  backgroundImage:
                      profileImageUrl.isNotEmpty
                          ? NetworkImage(profileImageUrl)
                          : null,
                  child:
                      profileImageUrl.isEmpty
                          ? Text(
                            fallbackText.isNotEmpty ? fallbackText[0] : '?',
                            style: AppTextStyles.h3.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          )
                          : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            // 누구와 말하는지 먼저(12-25 시안), 무슨 일인지는 바로 아랫줄 — 큰 글씨면 상태가 다음 줄로
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '$otherParty',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.jobTitle,
                                ),
                                if (stage != null)
                                  AppStatusChip(
                                    stage.label,
                                    tone: stage.needsAction
                                        ? AppTone.orange
                                        : stage.color == AppColors.badgeSameDay
                                        ? AppTone.green
                                        : AppTone.gray,
                                  ),
                                if (isClient && chat['user_available_today'] == 1)
                                  const JobSignalBadge(label: '오늘 가능', signal: JobSignal.time),
                              ],
                            ),
                          ),
                          if (lastTime.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(lastTime, style: AppTextStyles.caption),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [if (workDay.isNotEmpty) workDay, '$jobTitle'].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.jobMeta,
                      ),
                      if (days != null)
                        Text(keepWords(days), style: AppTextStyles.jobMeta.copyWith(color: AppColors.textBody)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (todo)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                '답할 일',
                                style: AppTextStyles.body2.copyWith(color: AppColors.warningText, fontWeight: FontWeight.w700),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              previewText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body2.copyWith(
                                color:
                                    lastMessage.isEmpty
                                        ? AppColors.textTertiary
                                        : hasUnread
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary,
                                fontWeight:
                                    hasUnread
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                              ),
                            ),
                          ),
                          if (hasUnread)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              constraints: const BoxConstraints(minWidth: 20),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                // 주황은 '답할 일'에만 — 안 읽은 수는 누르면 열리는 파랑(12-25 시안)
                                color: AppColors.primaryDark,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.full,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                unreadCount > 99 ? '99+' : '$unreadCount',
                                style: AppTextStyles.captionBold.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (widget.isClient) AriInterviewChip(chat),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openRoom(Map chat) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder:
                    (_) => ChatRoomScreen(
                      chatRoomId: chat['id'],
                      jobInfo: {
                        'id': chat['job_id'],
                        'title': chat['job_title'] ?? '공고 제목 없음',
                        'pay': chat['pay']?.toString() ?? '0',
                        'created_at': chat['created_at'] ?? '',
                        'client_company_name':
                            chat['client_company_name'] ?? '기업',
                        'client_thumbnail_url':
                            chat['client_thumbnail_url'] ?? '',
                        'user_name': chat['user_name'] ?? '알바생',
                        'user_thumbnail_url': chat['user_thumbnail_url'] ?? '',
                        'client_id': chat['client_id'],
                        'worker_id': chat['worker_id'],
                        'lat': double.tryParse(chat['lat'].toString()) ?? 0.0,
                        'lng': double.tryParse(chat['lng'].toString()) ?? 0.0,
                        'is_urgent_call': chat['is_urgent_call'],
                        'direct_message_log_id': chat['direct_message_log_id'],
                        'direct_message_status': chat['direct_message_status'],
                      },
                    ),
              ),
            ).then((_) {
              if (mounted) {
                _fetchChatRooms();
                widget.onMessagesRead?.call();
              }
            });
  }

  void _showSnackbar(String message) {
    if (!mounted) return;
    showSafeSnackBar(context, message);
  }

  /* ---------------- Build ---------------- */

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    List<dynamic> filtered =
        chatRooms.where((c) {
          final title = (c['job_title'] ?? '').toString().toLowerCase();
          final other =
              (userType == 'worker'
                      ? (c['client_company_name'] ?? '')
                      : (c['user_name'] ?? ''))
                  .toString()
                  .toLowerCase();
          final lastMsg = (c['last_message'] ?? '').toString().toLowerCase();
          if (q.isEmpty) return true;
          return title.contains(q) || other.contains(q) || lastMsg.contains(q);
        }).toList();

    final worker = !widget.isClient;
    final todoCount = filtered.where((c) => chatHasTodo(c, isWorker: worker)).length;
    filtered = filtered.where((c) => _filter.matches(c, isWorker: worker)).toList();
    final showAll = q.isEmpty && _filter == ChatFilter.all;
    final wide = MediaQuery.textScalerOf(context).scale(1) > 1.15;

    return Scaffold(
      backgroundColor: AppColors.bgCard,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
              child: Row(
                children: [
                  const Expanded(child: Text('채팅', style: AppTextStyles.tabTitle)),
                  if (_ariOn) _AriButton(onTap: _openAri) else const SizedBox(height: 48),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: _SearchField(
                hint: wide
                    ? '채팅 검색'
                    : worker
                    ? '근무지, 공고, 메시지 검색'
                    : '이름, 공고, 메시지 검색',
                onChanged: (q) => setState(() => _query = q),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                key: const ValueKey('chat_filters'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final f in ChatFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AppFilterPill(
                        f == ChatFilter.todo && todoCount > 0 ? '답할 일 $todoCount' : f.title(worker),
                        selected: _filter == f,
                        onTap: () {
                          setState(() => _filter = f);
                          ScreenAnalyticsService.instance.logEvent('chat_list_filter', params: {'filter': f.name, 'user_type': userType});
                        },
                      ),
                    ),
                ],
              ),
            ),
            _buildNotificationBanner(),
            const Divider(height: 1, color: AppColors.borderSub),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _fetchChatRooms,
                color: AppColors.primary,
                child: isLoading
                    ? const AppSkeletonList(avatar: true)
                    : _PrettyListView(
                        items: filtered,
                        itemBuilder: _buildChatItem,
                        afterFirst: showAll && !_loadFailed ? const AdBannerWidget(placement: 'app_chat_list') : null,
                        emptyState: chatRooms.isEmpty && _loadFailed
                            ? AppEmptyState(
                                icon: Icons.wifi_off_rounded,
                                title: '채팅을 불러오지 못했어요',
                                message: '연결을 확인하고 다시 시도해 주세요.',
                                actionLabel: '다시 불러오기',
                                secondaryAction: true,
                                onAction: _fetchChatRooms,
                              )
                            : chatRooms.isEmpty
                            ? (worker ? const _EmptyState() : const _EmptyState.client())
                            : q.isNotEmpty
                            ? _EmptyState.search(query: _query)
                            : _EmptyState.filter(_filter, worker: worker),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 목록 위 아리 — 누르면 아리 대화가 화면 가득 열린다(예전 탭 자리, 12-11 대표)
class _AriButton extends StatelessWidget {
  const _AriButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Iljui(size: 24),
            const SizedBox(width: 6),
            Text('아리', style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
            ValueListenableBuilder<int>(
              valueListenable: AriAskService.todoCount,
              builder: (_, n, __) => n <= 0
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        n > 99 ? '99+' : '$n',
                        style: AppTextStyles.body1.copyWith(color: AppColors.badgeUrgent, fontWeight: FontWeight.w700),
                      ),
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

/* ---------- Search Field ---------- */
class _SearchField extends StatefulWidget {
  final ValueChanged<String> onChanged;
  final String hint;
  const _SearchField({required this.onChanged, required this.hint});

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          const Icon(Icons.search, color: AppColors.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: widget.hint,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onChanged: (v) {
                widget.onChanged(v);
                setState(() {});
              },
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: '닫기',
              onPressed: () {
                controller.clear();
                widget.onChanged('');
                setState(() {});
              },
              icon: const Icon(
                Icons.close,
                size: 18,
                color: AppColors.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

/* ---------- Pretty ListView Wrapper ---------- */
class _PrettyListView extends StatelessWidget {
  final List<dynamic> items;
  final Widget Function(Map chat) itemBuilder;
  final Widget emptyState;
  final Widget? afterFirst;
  const _PrettyListView({
    required this.items,
    required this.itemBuilder,
    this.emptyState = const _EmptyState(),
    this.afterFirst,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      // 비어 있어도 당겨서 새로고침이 되게
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 40, bottom: 120),
        children: [emptyState, if (afterFirst != null) afterFirst!],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 120),
      itemBuilder: (_, i) {
        // 배너는 세 번째 대화 뒤 — 첫 대화 바로 뒤에 끼면 흐름이 끊겼다. 대화가 3개 미만이면 맨 끝
        final slot = items.length < 3 ? items.length : 3;
        if (afterFirst != null && i == slot) {
          // 배너 위젯이 자기 여백을 갖는다 — 광고가 없을 때 바깥 여백만 빈 띠로 남던 것(12-15 시험)
          return afterFirst!;
        }
        final itemIndex = afterFirst != null && i > slot ? i - 1 : i;
        final chat = items[itemIndex] as Map;
        return AppFadeSlideIn(
          key: ValueKey('room_in_${chat['id']}'),
          index: itemIndex,
          child: itemBuilder(chat),
        );
      },
      itemCount: items.length + (afterFirst == null ? 0 : 1),
    );
  }
}

/* ---------- Empty State ---------- */
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState()
    : icon = Icons.chat_bubble_outline,
      title = '지원하면 채팅이 열려요',
      message = '마음에 드는 공고에 지원하면 사장님과 바로 대화를 시작할 수 있어요.';

  // 사장님에게 '지원하면 채팅이 열려요'가 뜨던 것(12-15 디자인 점검)
  const _EmptyState.client()
    : icon = Icons.chat_bubble_outline,
      title = '알바생이 지원하면 채팅이 열려요',
      message = '공고에 지원이 오면 여기서 바로 대화하고 채용 제안까지 할 수 있어요.';

  const _EmptyState.search({required String query})
    : icon = Icons.search_off_rounded,
      title = '검색 결과가 없어요',
      message = '"$query"와 일치하는 채팅이 없어요.';

  _EmptyState.filter(ChatFilter f, {required bool worker})
    : icon = f == ChatFilter.unread || f == ChatFilter.todo ? Icons.mark_chat_read_outlined : Icons.chat_bubble_outline,
      title = switch (f) {
        ChatFilter.unread => '안 읽은 채팅이 없어요',
        ChatFilter.before => worker ? '지원 중인 채팅이 없어요' : '채용 전 채팅이 없어요',
        ChatFilter.work => '근무가 잡힌 채팅이 없어요',
        _ => '지금 답할 일이 없어요',
      },
      message = '[전체]에서 다른 채팅을 볼 수 있어요.';

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(icon: icon, title: title, message: message);
  }
}

/// 목록 순서(최근 먼저): 서버 sort_at(마지막 메시지와 근무 약속 마지막 변경 중 늦은 시각, #419), 없으면 last_sent_at.
/// 제안만 오간 방도 위로 온다. 화면에 보이는 시각은 last_sent_at 그대로
int compareChatRooms(dynamic a, dynamic b) {
  DateTime at(dynamic r) => parseServerTime(r['sort_at'] ?? r['last_sent_at']) ?? DateTime(2000);
  return at(b).compareTo(at(a));
}

/// 사장님 목록 '확인해 주세요' 묶음에 넣을 방인가.
/// 최근 7일 안에 말이 오간 방만 — 오래된 미답 방이 쌓이면(12-17 시험 계정 52개 중 51개가 7일 넘음)
/// 방금 답한 방이 그 아래로 밀려 사라진 것처럼 보였다(12-18 대표).
bool chatAwaitingReply(dynamic c, {DateTime? now}) {
  // 공고 없는 방(job_id 0 — '알바일주 안내' 운영 메시지)은 지원자가 아니다. 읽어도 계속 여기 남았다(11-11)
  final jobId = int.tryParse('${c['job_id'] ?? ''}') ?? 0;
  if (jobId <= 0) return false;
  final status = c['application_status'];
  if (status == 'cancelled' || status == 'completed') return false;
  final at = parseServerTime(c['sort_at'] ?? c['last_sent_at']);
  if (at == null || (now ?? DateTime.now()).difference(at) > const Duration(days: 7)) return false;
  if ((c['ari_status'] == 'queued' || c['ari_status'] == 'done') && c['ari_owner_action_at'] == null) {
    return true;
  }
  final replied = c['client_replied'] == 1 || c['client_replied'] == true;
  return !replied || c['last_sender_type'] == 'worker';
}

/// 목록 위 고르기(12-25 시안). 답할 일은 양쪽 같은 뜻 — 상대 말에 답하거나 제안·호출에 답해야 하는 방
enum ChatFilter {
  all, todo, unread, before, work; // 답할 일이 두 번째 — 320 큰 글씨에서도 보이게

  String title(bool isWorker) => switch (this) {
    all => '전체',
    unread => '안 읽음',
    before => isWorker ? '지원 중' : '채용 전',
    work => '근무',
    todo => '답할 일',
  };

  bool matches(dynamic c, {required bool isWorker}) => switch (this) {
    all => true,
    unread => ((c[isWorker ? 'unread_count_worker' : 'unread_count_client'] ?? 0) as num) > 0,
    before => (int.tryParse('${c['job_id'] ?? ''}') ?? 0) > 0 && c['application_status'] != 'cancelled' && !_hasWork(c),
    work => _hasWork(c),
    todo => chatHasTodo(c, isWorker: isWorker),
  };
}

/// 근무가 하루라도 잡혔던 방. 여러 날 묶음은 서버가 마지막 날 상태만 주지만 is_confirmed(application_status)는 하루만 수락해도 confirmed다
bool _hasWork(dynamic c) =>
    const {'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in', 'completed', 'no_show'}
        .contains(c['work_status']) ||
    const {'confirmed', 'completed'}.contains(c['application_status']);

/// 내가 답할 일이 있는 방인가(목록 표시·필터·숫자 공통)
bool chatHasTodo(dynamic c, {required bool isWorker, DateTime? now}) {
  if (chatListStage(c, isWorker: isWorker, now: now)?.needsAction ?? false) return true;
  if (!isWorker) {
    if (!chatAwaitingReply(c, now: now)) return false;
    // 채용 전엔 지원자의 말이 모두 사장님 차례(홈 '답장을 기다려요'와 같은 수). 확정 뒤 '알겠습니다'는 끝난 말
    return c['application_status'] != 'confirmed' || asksReply('${c['last_message'] ?? ''}');
  }
  if ((int.tryParse('${c['job_id'] ?? ''}') ?? 0) <= 0 || c['last_sender_type'] != 'client') return false;
  if (const {'cancelled', 'completed'}.contains(c['application_status'])) return false;
  final at = parseServerTime(c['last_sent_at']);
  // '2번 출구 앞으로 오시면 돼요' 같은 안내는 읽으면 끝이다 — 묻거나 답을 부탁한 말만(12-25 Codex)
  return at != null && (now ?? DateTime.now()).difference(at) <= const Duration(days: 7) && asksReply('${c['last_message'] ?? ''}');
}

/// 답을 바라는 말인가 — 물음표, 묻는 끝말, 답·연락 부탁
// ponytail: 글자 규칙 짐작. 놓쳐도 안 읽음 숫자는 그대로 남는다
bool asksReply(String text) => RegExp(
  r'[?？]|(나요|까요|을까|신가요|은가요|인가요)(\s|[.~!]|$)|(알려|말씀해|답장|답변|회신|답)\s*(좀\s*)?(해\s*)?(주|부탁)|확인\s*부탁',
).hasMatch(text);

/// 목록 상태 한 칸. 여러 날 묶음은 서버가 마지막 하루의 상태만 주므로 나머지 날을 추정하지 않는다 —
/// 답할 날이 확실히 있으면 그 말만, 아니면 '날짜별 확인'으로 방에 들어가 보게 한다(12-25 Codex 검증)
ChatStage? chatListStage(dynamic chat, {required bool isWorker, DateTime? now}) {
  if ((int.tryParse('${chat['job_id'] ?? ''}') ?? 0) <= 0) return null; // 운영 안내 방
  const plain = AppColors.textSecondary;
  final known = parseWorkDays(chat['work_days']);
  if ((known?.length ?? 0) > 1 && chat['application_status'] != 'cancelled') {
    final s = splitWorkDays(known, now: now);
    if (s.hired.isNotEmpty && s.open.isNotEmpty) {
      return isWorker
          ? const ChatStage('남은 날 답변 필요', AppColors.badgeUrgent, needsAction: true)
          : const ChatStage('일부 확정 · 답변 대기', plain);
    }
    if (s.open.isNotEmpty) {
      return isWorker ? const ChatStage('제안 답변 필요', AppColors.badgeUrgent, needsAction: true) : const ChatStage('제안 답변 대기', plain);
    }
    if (s.hired.isNotEmpty) return ChatStage(isWorkDateToday(s.hired.first, now: now) ? '오늘 근무' : '근무 확정', AppColors.badgeSameDay);
    if (known!.any((d) => hiredDayStatus.contains(d.status))) return const ChatStage('지난 근무', plain);
  }
  final dates = _workDates(chat);
  final many = dates.length > 1;
  final date = many ? dates.last : chat['work_date']?.toString();
  final status = chat['work_status']?.toString();
  if (many && status != null && status != 'proposed' && chat['application_status'] != 'cancelled') {
    return isWorkDatePast(date, now: now) ? const ChatStage('지난 근무', plain) : const ChatStage('날짜별 확인', plain);
  }
  final s = chatStageOf(
    isWorker: isWorker,
    workStatus: status,
    workDate: date,
    urgentStatus: chat['direct_message_status']?.toString(),
    isUrgent: chat['is_urgent_call'] == 1 || chat['is_urgent_call'] == true,
    applicationStatus: chat['application_status']?.toString(),
    now: now,
  );
  return switch (s?.label) {
    null => ChatStage(isWorker ? '지원 중' : '채용 전', plain),
    '답해 주세요' => ChatStage('제안 답변 필요', s!.color, needsAction: true),
    '답 기다리는 중' => const ChatStage('제안 답변 대기', plain),
    '확정' => ChatStage(isWorkDateToday(date, now: now) ? '오늘 근무' : '근무 확정', s!.color),
    '근무일 지남' || '끝남' => const ChatStage('지난 근무', plain),
    _ => s,
  };
}

/// 그 방 최신 묶음의 날짜들(배열 또는 쉼표 문자열), 순서대로
List<String> _workDates(dynamic chat) {
  final raw = chat['work_dates'];
  return <String>{
    for (final d in raw is List ? raw : '${raw ?? ''}'.split(','))
      if ('$d'.trim().length >= 10) '$d'.trim().substring(0, 10),
  }.toList()..sort();
}

/// 목록 근무일 — 이틀이면 두 날 다, 사흘부터 다가오는 첫날 + '외 N일'(12-05 시험: 12/6~8 묶음에 마지막 날 12/8만 보였다).
/// 서버 `work_dates`가 없으면 `work_date` 하루만
String chatWorkDayText(Map chat, {DateTime? now}) {
  final dates = _workDates(chat);
  final one = '${chat['work_date'] ?? ''}';
  if (dates.isEmpty && one.length >= 10) dates.add(one.substring(0, 10));
  if (dates.isEmpty) return '';
  final t = now ?? DateTime.now();
  final today = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  final upcoming = dates.where((d) => d.compareTo(today) >= 0).toList();
  final first = upcoming.isEmpty ? dates.last : upcoming.first;
  String md(String d) => '${int.parse(d.substring(5, 7))}/${int.parse(d.substring(8, 10))}';
  if (upcoming.length == 2) return upcoming.map(md).join('·');
  return upcoming.length > 1 ? '${md(first)} 외 ${upcoming.length - 1}일' : md(first);
}
