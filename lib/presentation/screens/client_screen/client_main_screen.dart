import 'package:iljujob/widget/push_permission.dart';
import 'package:iljujob/widget/referral_ask_sheet.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'client_home_screen.dart';
import 'client_my_page_screen.dart';
import '../../chat/chat_list_screen.dart';
import '../../../config/constants.dart';
import '../../../data/services/authenticated_http_client.dart';
import 'worker_map_screen.dart';
import '../../../data/services/ai_api.dart';
import 'applicant_management_screen.dart';
import '../../ari/work_tab/work_tab.dart';
import '../../ari/ari_attendance_ui.dart';
import '../../ari/ari_guide.dart';
import '../../ari/ari_float.dart';
import '../../../data/services/ari_service.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/data/services/ari_ask_service.dart';
import 'package:iljujob/main.dart' show openPendingAiTrial;
import 'package:iljujob/data/services/ai_consent.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';

class ClientMainScreen extends StatefulWidget {
  final int initialTabIndex;
  /// 알림으로 근무 칸 안쪽 탭을 열 때(WorkTab.initialTab 값). 주면 근무 칸을 켠다
  final int? workSubtab;

  const ClientMainScreen({super.key, this.initialTabIndex = 2, this.workSubtab}); // 기본은 '내 공고'

  @override
  State<ClientMainScreen> createState() => _ClientMainScreenState();
}

class _ClientMainScreenState extends State<ClientMainScreen>
    with WidgetsBindingObserver {
  int _selectedIndex = 2;
  int unreadCount = 0;
  int _applicantTurns = 0;
  int _badgeGeneration = 0;
  String userPhone = '';
  String userType = 'client';
  Timer? _unreadTimer;
  IO.Socket? socket;
  late final AiApi _api;
  late final List<Widget> _cachedScreens;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  static const _promoEtagKey = 'promo_etag_client_v1';
  static const _promoSkipKey = 'promo_skip_until_client_v1';
  bool _promoShownThisSession = false;
  @override
  void initState() {
    super.initState();
    _api = AiApi(baseUrl); // ← 한 번만 생성
    WidgetsBinding.instance.addObserver(this);

    _selectedIndex = widget.initialTabIndex;
    if (widget.workSubtab != null) {
      _workSubtab = widget.workSubtab!;
      AriService.attendanceTab.value = true;
    }
    _cachedScreens = _buildScreens();
    _refreshApplicantBadge();

    _initialize();
    AriService.attendanceTab.addListener(_onAttendanceTab);
    ariAttendanceChanges.addListener(_refreshAttendance);
    _refreshAttendance(); // 시범 가게면 두 번째 칸이 '근무'(12-06 대표 안 A)
    // 끝나지 않은 App Store 거래·늦은 PortOne 결제를 어느 화면에 있든 검증·지급한다(수신기는 앱에 하나)
    PlanCheckout.ensureListening();
    _startUnreadTimer();
    _listenFirebaseNotifications();
    WidgetsBinding.instance.addPostFrameCallback((_) => openPendingAiTrial());

    // 초기 탭이 내 공고이면 모달 체크
    // 가입 직후 첫 홈이면 '어디서 알게 되셨어요?'(#696)를 먼저, 그때는 프로모를 겹치지 않는다.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || await openSheetShownToday()) return; // 하루 하나(12-14)
      if (!mounted) return;
      if (await maybeShowReferralAsk(context)) return markOpenSheetShown();
      // 설명 없는 OS 팝업 대신 구직자와 같은 안내 시트 → 권한(교차 검토 #8)
      if (!mounted) return;
      if (await maybeShowPushPrimer(
        context,
        source: 'client_home_primer',
        title: '지원자가 오면\n바로 알려드릴까요?',
        message: '지원·채팅·출근 확인을 놓치지 않게 알려드려요. 답이 빠를수록 사람이 빨리 구해져요.',
      )) {
        return markOpenSheetShown();
      }
      // AI 안내문(12-14 대표): 아직 안 물은 사장님에게 한 번 — 마이까지 가야 켜졌다
      if (mounted && await maybeShowAiIntro(context, track: (e, p) => ClientTrackingService.instance.track(e, properties: p))) {
        return markOpenSheetShown();
      }
      if (mounted && _selectedIndex == 2) {
        _maybeFetchAndShowServerPromo();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ariAttendanceChanges.removeListener(_refreshAttendance);
    AriService.attendanceTab.removeListener(_onAttendanceTab);
    _unreadTimer?.cancel();
    socket?.disconnect();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _initSocket();
      _refreshAttendance();
      _refreshApplicantBadge();
      _fetchUnreadCount();
    }
  }

  Future<void> _maybeFetchAndShowServerPromo() async {
    if (_promoShownThisSession || await openSheetShownToday()) return;

    final prefs = await SharedPreferences.getInstance();

    // 1) 로컬 스누즈(오프라인 시에도 존중)
    final skipStr = prefs.getString(_promoSkipKey);
    if (skipStr != null) {
      final skip = DateTime.tryParse(skipStr);
      if (skip != null && DateTime.now().isBefore(skip)) return;
    }

    // 2) 서버 호출 (ETag 조건부요청)
    final savedEtag = prefs.getString(_promoEtagKey);
    final appVer = '1.4.0';
    final platform = Platform.isIOS ? 'ios' : 'android';
    final city = '';
    final uri = Uri.parse(
      '$baseUrl/api/app/promo?userType=client&appVer=$appVer&platform=$platform&city=$city',
    );
    final headers = <String, String>{
      'Accept': 'application/json',
      if (savedEtag != null && savedEtag.isNotEmpty) 'If-None-Match': savedEtag,
      if (skipStr != null) 'x-promo-skip-until': skipStr, // 선택: 서버와 스누즈 동기화
      if (userPhone.isNotEmpty) 'x-user-id': userPhone, // 선택: 퍼센트 롤아웃 키
    };

    http.Response res;
    try {
      res = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('promo fetch failed: $e');
      return;
    }

    if (res.statusCode == 304) {
      // 변경 없음 → 이전 표시 상태 유지(세션 중복 방지 원칙상 패스)
      return;
    }

    // 새 ETag 저장
    final newEtag = res.headers['etag'];
    if (newEtag != null && newEtag.isNotEmpty) {
      await prefs.setString(_promoEtagKey, newEtag);
    }

    // 3) 본문 파싱
    Map<String, dynamic>? body;
    try {
      body = json.decode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('promo json parse failed: $e');
      return;
    }

    final bool enabled = body['enabled'] is bool ? body['enabled'] : true;
    final bool snoozed = body['snoozed'] == true;
    final String? skipUntilIso = body['skipUntil']?.toString();

    if (!enabled || snoozed) {
      if (skipUntilIso != null) {
        await prefs.setString(_promoSkipKey, skipUntilIso);
      }
      return;
    }

    // 이미지 경로 추출
    String imageUrl = '';
    if (body['image'] is Map) {
      imageUrl = body['image']['url']?.toString() ?? '';
    } else if (body['url'] != null) {
      imageUrl = body['url'].toString();
    }
    if (imageUrl.isEmpty) return;

    // CTA 라벨 (없으면 기본값)
    final String checkboxLabel =
        (body['cta']?['checkboxLabel']?.toString()) ?? '일주일간 보지 않기';
    final String dismissLabel =
        (body['cta']?['dismissLabel']?.toString()) ?? '닫기';

    // 깜빡임 방지: 이미지 프리캐시
    try {
      await precacheImage(NetworkImage(imageUrl), context);
    } catch (_) {}

    // 세션 노출 플래그 & 모달 표시
    _promoShownThisSession = true;
    markOpenSheetShown();
    if (!mounted) return;

    // 서버가 snoozeDays를 주면 사용(없으면 7일)
    final int snoozeDays =
        (body['snoozeDays'] is int) ? body['snoozeDays'] as int : 7;
    final promoTitle = body['title']?.toString() ?? '';
    final promoMessage = body['message']?.toString() ?? '';

    _showServerPromoModal(
      imageUrl: imageUrl,
      checkboxLabel: checkboxLabel,
      dismissLabel: dismissLabel,
      snoozeDays: snoozeDays,
      title: promoTitle,
      message: promoMessage,
    );
  }

  void _showServerPromoModal({
    required String imageUrl,
    required String checkboxLabel,
    required String dismissLabel,
    int snoozeDays = 7,
    String title = '',
    String message = '',
  }) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        final mq = MediaQuery.of(dialogCtx);
        final maxW = (mq.size.width - 40).clamp(280.0, 600.0);
        final maxH = (mq.size.height * 0.8).clamp(320.0, 720.0);

        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 이미지
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppRadius.lg),
                  ),
                  child: Container(
                    color: Colors.black,
                    width: double.infinity,
                    height: maxH * 0.5,
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: Image.network(
                        imageUrl,
                        cacheWidth: 1080,
                        errorBuilder:
                            (c, e, s) => const Icon(
                              Icons.image_not_supported,
                              size: 36,
                              color: Colors.white70,
                            ),
                      ),
                    ),
                  ),
                ),
                // 서버가 준 문구만 — 예전엔 어떤 안내든 '한정 이벤트·보너스'라고 적혀 있었다
                if (title.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: AppFontSize.titleLg,
                        fontWeight: FontWeight.w800,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                if (message.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      message,
                      style: const TextStyle(
                        fontSize: AppFontSize.button,
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Row(
                    children: [
                      // 일주일간 보지 않기
                      Expanded(
                        child: AppGrayButton(
                          label: checkboxLabel,
                          onPressed: () async {
                            final prefs = await SharedPreferences.getInstance();
                            final skipUntil = DateTime.now().add(
                              Duration(days: snoozeDays),
                            );
                            final iso = skipUntil.toIso8601String();
                            await prefs.setString(_promoSkipKey, iso);
                            // 서버와 동기화하고 싶으면: 이후 첫 /promo 호출 시 헤더 x-promo-skip-until 로 전달됨
                            if (mounted) Navigator.of(dialogCtx).pop();
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      // 닫기
                      Expanded(
                        child: AppGrayButton(
                          label: dismissLabel,
                          onPressed: () => Navigator.of(dialogCtx).pop(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SafeArea(
                  top: false,
                  bottom: true,
                  child: SizedBox(height: 0),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    userPhone = prefs.getString('userPhone') ?? '';
    userType = prefs.getString('userType') ?? 'client';

    await _fetchUnreadCount();
    _initSocket();
  }

  void _listenFirebaseNotifications() {
    FirebaseMessaging.instance.getToken().then((token) {
      debugPrint('FCM token: $token');
    });

    // 앱이 켜져 있을 때 오는 푸시는 main.dart 가 한 번만 띄운다(탭하면 열 화면 정보 포함).
    // 여기서도 띄우면 같은 id 로 덮어써 탭해도 아무 데도 안 갔다.
  }

  Future<void> _initSocket() async {
    try {
      if (socket != null) {
        if (socket!.connected) {
          return;
        }

        socket!.connect();
        return;
      }

      // 서버가 handshake에서 JWT를 요구한다. 없으면 연결이 거부된다.
      final socketToken = await AuthenticatedHttpClient.accessToken();
      if (socketToken.isEmpty) return;
      socket = IO.io(baseUrl, <String, dynamic>{
        'transports': ['websocket'],
        // 화면마다 새 연결(지금 로그인 토큰으로). 없으면 앱 안에서 첫 소켓 하나를 같이 써서
        // 계정을 바꿔도 처음 토큰으로 보내 알바생 글이 사장님 글로 저장됐다(12-06).
        'forceNew': true,
        'autoConnect': false,
        'reconnection': true,
        'auth': {'token': socketToken},
        'extraHeaders': {'Authorization': 'Bearer $socketToken'},
      });

      socket!.onConnect((_) {
        socket!.emit('register_user', {'userPhone': userPhone});
      });

      // 예전엔 소켓을 연결만 하고 리스너가 하나도 없었다 — 뱃지는 30초 폴링에만
      // 의존했다. 서버가 보내주는 값을 그대로 받아 즉시 반영한다.
      socket!.on('unreadCountUpdated', (data) {
        if (!mounted || data is! Map) return;
        if (data['userType'] != userType) return;
        final n = int.tryParse('${data['newCount']}');
        if (n != null) setState(() => unreadCount = n);
      });

      socket!.on('new_chat_room', (_) {
        if (mounted) {
          _fetchUnreadCount();
          _refreshApplicantBadge();
        }
      });

      socket!.onConnectError((error) {
        debugPrint('socket connect error: $error');
      });

      socket!.onError((error) {
        debugPrint('socket error: $error');
      });

      socket!.onDisconnect((_) {});

      socket!.connect();
    } catch (e) {
      debugPrint('socket init failed: $e');
    }
  }

  Future<void> _fetchUnreadCount() async {
    AriAskService.loadTodos();
    if (userPhone.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId')?.toString() ?? '';
    final url = Uri.parse(
      '$baseUrl/api/chat/unread-count?userId=$userId&userType=$userType',
    );

    try {
      final response = await AuthenticatedHttpClient.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final newCount = int.tryParse(data['unreadCount'].toString()) ?? 0;

        if (!mounted) return;
        setState(() {
          unreadCount = newCount;
        });
      } else {
        debugPrint('unread count server error: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('unread count network error: $e');
    }
  }

  void _startUnreadTimer() {
    _unreadTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _fetchUnreadCount();
      if (_att) _refreshAttendance();
      _refreshApplicantBadge();
    });
  }

  void _onItemTapped(int index) {
    if (index == 1) _workSubtab = 0;
    setState(() => _selectedIndex = index);

    if (index == 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeFetchAndShowServerPromo();
      });
    }
  }

  int _todayTodos = 0;
  int _attendanceGeneration = 0;
  Future<void> _refreshAttendance() async {
    final generation = ++_attendanceGeneration;
    try {
      final data = await AriService.attendance('today');
      if (!mounted || generation != _attendanceGeneration) return;
      AriService.attendanceTab.value = data['enabled'] == true;
      setState(() => _todayTodos = ariAttendanceTodos(data).length);
    } catch (_) {
      // 연결이 돌아오면 다음 조회에서 갱신한다.
    }
  }

  int _workSubtab = 0;
  int _workJump = 0; // 같은 칸으로 다시 보내도 근무 칸이 옮기게(WorkTab.jump)
  bool get _att => AriService.attendanceTab.value;

  Future<void> _refreshApplicantBadge() async {
    if (_selectedIndex == 0) return;
    final generation = ++_badgeGeneration;
    try {
      final count = await ApplicantManagementScreen.loadTurnCount();
      if (mounted && generation == _badgeGeneration && _selectedIndex != 0) {
        setState(() => _applicantTurns = count);
      }
    } catch (_) {
      // 다음 조회 때 마지막으로 확인한 숫자를 갱신한다.
    }
  }

  void _onAttendanceTab() {
    if (mounted) setState(() {});
  }

  List<Widget> _buildScreens() {
    return [
      ApplicantManagementScreen(
        onGoWork: () {
          if (_att) {
            _onItemTapped(1);
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('근무 칸은 현재 시범 가게에서 이용할 수 있어요.')),
            );
          }
        },
        onTurnCount: (count) {
          _badgeGeneration++;
          if (mounted && _applicantTurns != count) {
            setState(() => _applicantTurns = count);
          }
        },
      ),
      const WorkerMapScreen(),
      ClientHomeScreen(
        api: _api,
        onOpenApplicants: () => setState(() => _selectedIndex = 0),
        onOpenWork: () => _ariOpen('work_today', const {}),
      ),
      ChatListScreen(isClient: true, onMessagesRead: _fetchUnreadCount, onAriOpen: _ariOpen),
      const ClientMyPageScreen(),
    ];
  }

  // ─────────────────────────────────────────────
  // 커스텀 바텀 내비게이션
  // ─────────────────────────────────────────────
  Widget _buildBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 16,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _navItem(
                index: 2,
                icon: Icons.home_outlined,
                activeIcon: Icons.home_rounded,
                label: '홈', // 12-25 시안: 홈이 맨 왼쪽. 번호(2)는 알림·딥링크가 쓰고 있어 그대로 둔다
              ),
              // 탭 칸은 Expanded라 아리 테두리(AriSpot) 바깥에서 폭을 나눈다(12-12 '지원자·근무' 칸 쏠림)
              Expanded(child: AriSpot('nav_applicants', child: Row(children: [_navItem(
                index: 0,
                icon: Icons.people_alt_outlined,
                activeIcon: Icons.people_alt_rounded,
                label: '지원자',
              )]))),
              _att
                  ? Expanded(child: AriSpot('nav_work', child: Row(children: [AriAttendanceNavItem(
                    active: _selectedIndex == 1,
                    count: _todayTodos,
                    onTap: () => _onItemTapped(1),
                  )])))
                  : _navItem(
                    index: 1,
                    icon: Icons.location_on_outlined,
                    activeIcon: Icons.location_on_rounded,
                    label: '공고 지도',
                  ),
              _navItemChat(),
              _navItem(
                index: 4,
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                label: '마이',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isActive = _selectedIndex == index;
    return AppBottomNavItem(
      isActive: isActive,
      icon: icon,
      activeIcon: activeIcon,
      label: label,
      badgeLabel:
          index == 0 && _applicantTurns > 0
              ? (_applicantTurns > 99 ? '99+' : '$_applicantTurns')
              : null,
      onTap: () => _onItemTapped(index),
    );
  }

  Widget _navItemChat() {
    final isActive = _selectedIndex == 3;
    // 안 읽은 채팅만 — 아리 챙길 일은 떠 있는 아리 숫자가 보여 준다(12-14 리팩: 숫자 겹침)
    final n = unreadCount;
    return AppBottomNavItem(
      isActive: isActive,
      icon: Icons.chat_bubble_outline_rounded,
      activeIcon: Icons.chat_bubble_rounded,
      label: '채팅',
      onTap: () => _onItemTapped(3),
      badgeLabel: n > 0 ? (n > 99 ? '99+' : '$n') : null,
    );
  }

  // 아리 카드의 화면 열기는 탭을 바꿔서
  bool _ariOpen(String route, Map<String, dynamic> args) {
    const sub = {'work_week': 0, 'work_today': 2, 'work_records': 2, 'work_staff': 3, 'work_pay': 4};
    if (sub.containsKey(route)) {
      AriService.attendanceTab.value = true;
      setState(() {
        _workSubtab = sub[route]!;
        _workJump++;
        _selectedIndex = 1;
      });
      return true;
    }
    if (route == 'applicants') {
      final jobId = int.tryParse('${args['job_id']}');
      if (jobId != null && jobId > 0) openApplicantsForJob.value = jobId;
      setState(() => _selectedIndex = 0);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 목록을 움직이는 동안 떠 있는 아리를 접는다
      body: NotificationListener<UserScrollNotification>(
        onNotification: AriFloat.onScroll,
        child: Stack(
        fit: StackFit.expand,
        children: [
          _selectedIndex == 1 && _att
              // 근무 칸은 자기 머리줄(달 ▾·가게·🔔·☰)을 그린다. 공고는 (+) 메뉴 '빈자리 공고'(12-07 v7)
              ? WorkTab(initialTab: _workSubtab, jump: _workJump)
              : _cachedScreens[_selectedIndex],
          // 떠 있는 아리(12-13 대표) — 채팅 탭은 아리 방이 맨 위라 뺀다
          if (_selectedIndex != 3) AriFloat(onOpen: _ariOpen, lift: _selectedIndex == 1 ? 72 : 0), // 근무 탭 (+) 위로
        ],
      ),
      ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }
}
