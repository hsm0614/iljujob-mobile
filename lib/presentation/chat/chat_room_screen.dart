// lib/presentation/chat/chat_room_screen.dart
//
// 채팅방 화면 — build() 전담.
// 모든 상태/로직은 ChatRoomController에 있음.

import 'package:iljujob/utils/store_review.dart';
import 'dart:async';
import 'package:flutter/rendering.dart';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'dart:convert';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/ari_confirm_card.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/config/messages.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/presentation/contract/contract_sheets.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_detail_screen.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/utiles/keyboard_mode.dart';

import 'chat_room_controller.dart';
import 'checkin_request_sheet.dart';
import 'chat_room_components.dart';
import '../../utils/applicant_contact.dart';
import '../../utils/apply_cancel.dart';
import '../screens/client_screen/applicant_management_screen.dart' show JobApplicantGroup;
import 'chat_room_job_panel.dart';
import 'schedule_end_sheet.dart';
import 'message_list.dart';
import 'chat_room_helpers.dart';
import 'work_confirmation_card.dart';
import '../ari/ari_assignment_screen.dart';
import '../phone_interview/phone_interview.dart';
import '../../data/services/billing_service.dart';
import '../../utils/publish_timing.dart' show kstNow;
import '../phone_interview/phone_interview_status.dart';
import '../../data/services/client_tracking_service.dart';
import '../ari/ari_hiring_screens.dart' show showAriClosingSheet;
import '../../utils/pay_display.dart' show formatJobPay;
import '../../data/services/work_confirmation_service.dart';
import '../../data/services/ari_service.dart';
import '../../utils/chat_stage.dart' show ChatStage, inShiftWindow, isPoliteKo, isWorkDateToday, isWorkDatePast;
import '../screens/worker_calendar_screen.dart';
import '../screens/worker_screen/home_screen.dart';

class ChatRoomScreen extends StatelessWidget {
  final int chatRoomId;
  final Map<String, dynamic> jobInfo;

  const ChatRoomScreen({
    super.key,
    required this.chatRoomId,
    required this.jobInfo,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create:
          (_) => ChatRoomController(chatRoomId: chatRoomId, jobInfo: jobInfo),
      child: ChatRoomView(jobInfo: jobInfo),
    );
  }
}

// ─────────────────────────────────────────────
// 실제 화면
// ─────────────────────────────────────────────

class ChatRoomView extends StatefulWidget {
  final Map<String, dynamic> jobInfo;
  const ChatRoomView({super.key, required this.jobInfo});

  @override
  State<ChatRoomView> createState() => _ChatRoomViewState();
}

class _ChatRoomViewState extends State<ChatRoomView> {
  // 쓰던 글 — 방마다, 계정마다. 나갔다 오거나 앱이 닫혀도 남는다(다른 방으로 옮겨 가지 않는다)
  String? _draftKey;
  late final AppLifecycleListener _life = AppLifecycleListener(onInactive: _saveDraft);

  Future<void> _restoreDraft(int roomId) async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    _draftKey = chatDraftKey(p, roomId);
    final saved = p.getString(_draftKey!) ?? '';
    if (saved.isNotEmpty && _messageController.text.isEmpty) _messageController.text = saved;
  }

  void _saveDraft() {
    final key = _draftKey, text = _messageController.text;
    if (key == null) return;
    SharedPreferences.getInstance().then((p) => text.trim().isEmpty ? p.remove(key) : p.setString(key, text));
  }

  double _inputOverlayH = 112; // 첫 그림 전 기본값, 그린 뒤 실제 높이로
  final _scrollController = ScrollController();
  final _messageController = TextEditingController();
  final _inputFocusNode = FocusNode();
  /// 위로 올려 읽는 중에 새 메시지가 도착했는지. 자동 스크롤을 막는 대신
  /// "새 메시지" 버튼으로 알린다.
  bool _hasNewBelow = false;

  // 사장님에게 보이는 알바생 요약 한 줄 — 프로필을 열지 않고도 누군지 알게
  String? _workerSummary;
  bool _summaryAsked = false;

  // 채용 확정 뒤 '다른 지원자 마감 안내' 명단(서버 /ari/jobs/:id/closing — 시범 가게만 열려 있고 나머지는 실패 → 안 보임)
  Map<String, dynamic>? _closing;
  bool _closingAsked = false;

  Future<void> _loadClosing(int jobId) async {
    _closingAsked = true;
    try {
      final c = await AriService.closing(jobId);
      if (mounted) setState(() => _closing = c);
    } catch (_) {}
  }

  /// 모집 인원(없으면 1명)이 다 찼고 아직 안내 안 받은 지원자가 있을 때만 [마감 안내]
  VoidCallback? _closeNoticeAction(ChatRoomController ctrl) {
    final c = _closing;
    final jobId = int.tryParse('${ctrl.jobSource['id'] ?? ctrl.jobSource['job_id'] ?? ''}');
    if (c == null || jobId == null || c['ready'] != true) return null;
    // 하루 인원이 정해진 여러 날 공고는 사람 수만으로 다 찼는지 알 수 없다
    if (int.tryParse('${ctrl.jobSource['headcount_per_day'] ?? ''}') != null) return null;
    final headcount = int.tryParse('${ctrl.jobSource['headcount'] ?? ''}') ?? 1;
    final hired = (c['hired'] as List?)?.length ?? 0;
    if (hired < headcount || ((c['recipients'] as List?) ?? const []).isEmpty) return null;
    return () async {
      ScreenAnalyticsService.instance.logEvent('chat_close_notice_tap', params: {'job_id': jobId});
      await showAriClosingSheet(context, jobId, c);
      if (mounted) await _loadClosing(jobId); // 보냈으면 명단이 비어 버튼이 사라진다
    };
  }

  Future<void> _loadWorkerSummary(int workerId) async {
    _summaryAsked = true;
    Future<Map?> getJson(String path) async {
      try {
        final res = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl$path'),
        ).timeout(const Duration(seconds: 5));
        final body = res.statusCode == 200 ? jsonDecode(res.body) : null;
        return body is Map ? body : null;
      } catch (_) {
        return null;
      }
    }

    final r = await Future.wait([
      getJson('/api/worker/profile?id=$workerId'),
      getJson('/api/worker/activity-score?workerId=$workerId'),
    ]);
    if (!mounted) return;
    final score = (r[1]?['total_score'] as num?)?.toInt() ?? 0;
    final done = int.tryParse('${r[0]?['completed_count'] ?? 0}') ?? 0;
    final grade = AppGradeBadge.gradeOf(score);
    setState(() {
      _workerSummary = [
        grade == 'NEW' ? '신규' : '$grade등급',
        done > 0 ? '출근 $done번' : '첫 알바',
        '프로필 보기',
      ].join(' · ');
    });
  }

  // 사장님 빠른 답장 (시안 BQvB3zzVYLBcMNbGP6Kznk 5번) — 알바생 마지막 말 하나당 AI 1회
  List<String> _suggestions = const [];
  Object? _suggestedFor;

  Map<String, dynamic>? _lastTalk(ChatRoomController ctrl) {
    for (final m in ctrl.messages.reversed) {
      final s = m['sender'];
      if (s == 'worker' || s == 'client') return m;
    }
    return null;
  }

  /// 알바생 마지막 말에 사장님이 아직 답하지 않았으면 그 말 시각
  DateTime? _workerWaitingSince(ChatRoomController ctrl) {
    final m = _lastTalk(ctrl);
    if (m?['sender'] != 'worker') return null;
    final ms = m!['createdAtMs'];
    if (ms is int && ms > 0) return DateTime.fromMillisecondsSinceEpoch(ms);
    return DateTime.tryParse('${m['createdAt'] ?? ''}')?.toLocal() ?? parseServerTime(m['timestamp'] ?? m['created_at'] ?? m['sent_at']);
  }

  // 외부 AI 동의 전에는 답장 추천을 부르지 않고 '답장 추천 받기' 칩 하나만(12-08 Apple 5.1.2(i))
  bool _askAiConsent = false;

  Future<void> _maybeFetchSuggestions(ChatRoomController ctrl) async {
    if (widget.jobInfo['_ariWorkReview'] == true) return;
    final last = _lastTalk(ctrl);
    if (!ctrl.isClient || last == null || last['sender'] != 'worker' || last['id'] == null) return;
    if (_suggestedFor == last['id']) return;
    _suggestedFor = last['id'];
    _suggestions = const [];
    if (await AiConsent.status() != true) {
      if (mounted) setState(() => _askAiConsent = true);
      return;
    }
    AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl/api/chat/reply-suggestions/${ctrl.chatRoomId}'),
        )
        .timeout(const Duration(seconds: 10))
        .then((res) {
          if (!mounted || res.statusCode != 200 || _suggestedFor != last['id']) return;
          // AI가 가끔 반말로 만든다(12-06 대표) — 존댓말(…요·…니다·…까)로 끝나는 것만 칩으로
          final list = (jsonDecode(res.body)['suggestions'] as List?)
                  ?.whereType<String>()
                  .where(isPoliteKo)
                  .toList() ?? [];
          setState(() => _suggestions = list);
        })
        .catchError((_) {});
  }

  Widget _buildQuickReplies(ChatRoomController ctrl) {
    if (!ctrl.inputEnabled) return const SizedBox.shrink();
    final last = _lastTalk(ctrl);
    if (ctrl.isClient) {
      if (last?['sender'] != 'worker') return const SizedBox.shrink();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _maybeFetchSuggestions(ctrl),
      );
      // 바로 보내지 않고 입력창에 넣는다 — 고쳐서 보낼 수 있게. [채용 제안하기]는 공고 줄 한 곳에만(12-06 대표)
      // 아리 표시로 통일(12-08 아리 비서·에이전트 E) — 기능은 그대로
      if (_askAiConsent) {
        return _chipRow([
          ('답장 추천 받기', () async {
            if (!await ensureAiConsent(context) || !mounted) return;
            setState(() => _askAiConsent = false);
            _suggestedFor = null;
            _maybeFetchSuggestions(ctrl);
          }),
        ], lead: const AriMark('아리 추천'));
      }
      return _chipRow([
        for (final (i, s) in _suggestions.indexed)
          (s, () {
            ScreenAnalyticsService.instance.logEvent('ai_reply_chip_tap', params: {'index': i, 'chat_room_id': ctrl.chatRoomId});
            _fillInput(s);
          }),
      ], lead: const AriMark('아리 추천'));
    }
    // 알바생: 아리가 묻고 아직 답 안 했으면 빠른 답(12-06 대표). 무엇이든 보내면 사라진다
    if (!ctrl.aiAsking || !_ariWaitingForWorker(ctrl)) return const SizedBox.shrink();
    void send(String text) {
      _messageController.text = text;
      _sendMessage(ctrl);
    }
    return _chipRow([
      for (final a in const ['공고 시간 다 돼요', '해본 적 있어요', '처음이에요']) (a, () => send(a)),
      ('다른 시간만 돼요', () => _fillInput('다른 시간만 돼요: ')),
    ]);
  }

  /// 아리 질문 뒤에 알바생이 아직 아무 말도 안 했다
  bool _ariWaitingForWorker(ChatRoomController ctrl) {
    for (final m in ctrl.messages.reversed) {
      final s = m['sender'];
      if (s == 'worker') return false;
      if (s == 'bot') return true;
    }
    return false;
  }

  void _fillInput(String text) {
    _messageController.text = text;
    _messageController.selection = TextSelection.collapsed(offset: text.length);
    _inputFocusNode.requestFocus();
  }

  Widget _chipRow(List<(String, VoidCallback)> chips, {Widget? lead}) {
    if (chips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        children: [
          if (lead != null) Padding(padding: const EdgeInsets.only(left: 4, right: 8), child: Center(child: lead)),
          for (final (label, onTap) in chips)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Material(
                color: AppColors.bgCard,
                shape: const StadiumBorder(
                  side: BorderSide(color: AppColors.border),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onTap,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    child: Text(
                      label, style: AppTextStyles.body2.copyWith(
                        fontSize: AppFontSize.button, color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // 시범 가게 알바생이 이 화면에서 [퇴근했어요]를 마쳤다 — 다시 받기 전까지(그 뒤엔 서버 ari_out_at) 버튼을 다시 띄우지 않는다
  bool _clockedOut = false;

  // 긴급호출 수락/거절 상태 (worker 전용)
  String? _urgentCallStatus;
  bool _urgentCallBusy = false;

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('chat_room');
    _urgentCallStatus = widget.jobInfo['direct_message_status']?.toString();
    KeyboardMode.setAdjustResize();
    _inputFocusNode.addListener(() {
      if (_inputFocusNode.hasFocus && _plusOpen && mounted) setState(() => _plusOpen = false);
      if (_pi?['status'] == 'queued' && mounted) setState(() {}); // 예약 중 입력칸 → '지금 답하면 취소돼요'
    });

    // 컨트롤러에 UI 콜백 주입
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctrl = context.read<ChatRoomController>();
      _life; // 앱이 뒤로 갈 때 초안 저장 시작
      _restoreDraft(ctrl.chatRoomId);
      _openContractFromPush(ctrl);

      ctrl.onShowSnackbar = (msg) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(msg)));
      };

      ctrl.onScrollToBottom =
          ({bool force = false}) => _scrollToBottom(force: force);

      ctrl.onPopScreen = () {
        if (mounted) Navigator.of(context).maybePop();
      };


      ctrl.onShowCalendarBlockedDialog =
          () => _showCancelBlockedByCalendarDialog(ctrl);

      ctrl.onWorkConfirmationAccepted =
          (conf) => _showAddToCalendarDialog(conf);
      ctrl.onWorkConfirmationsAccepted =
          (days) => _showAddToCalendarDialog(days.first, days);

      ctrl.onOpenAriAssignment = (id) {
        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => AriAssignmentScreen(id: id, fromChat: true),
          ),
        );
      };

      ctrl.init();
    });
  }

  @override
  void dispose() {
    _piRefresh?.cancel();
    _saveDraft();
    _life.dispose();
    KeyboardMode.setAdjustPan();
    _scrollController.dispose();
    _messageController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────
  // 스크롤
  // ─────────────────────────────────────────────

  /// 목록이 reverse: true 라 "맨 아래"는 offset 0 이다.
  /// 최신 메시지가 바닥에 붙어 있으므로 첫 진입엔 스크롤할 것도 없다.
  static const _nearBottomPx = 120.0;
  static const _liveWork = {
    'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in',
  };

  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;

      // 지난 대화를 읽는 중이면 끌어내리지 않는다. 예전엔 상대 메시지가 올 때마다
      // 조건 없이 바닥으로 당겨서, 위로 올려 읽던 사람이 계속 튕겨 내려갔다.
      // 내가 보낸 직후엔 이미 바닥이라 이 조건을 자연히 통과한다.
      if (!force && position.pixels > _nearBottomPx) {
        // 안 내려간다고 조용히 넘어가면 새 메시지가 온 줄도 모른다.
        // 아래에 새 글이 있다는 표시를 띄워 준다.
        if (!_hasNewBelow && mounted) setState(() => _hasNewBelow = true);
        return;
      }

      if (_hasNewBelow && mounted) setState(() => _hasNewBelow = false);
      _scrollController.animateTo(
        position.minScrollExtent,
        duration: AppMotion.base,
        curve: AppMotion.out,
      );
    });
  }

  /// 바닥 근처로 돌아오면 "새 메시지" 표시를 거둔다.
  bool _onScrollUpdate(ScrollUpdateNotification n) {
    if (_hasNewBelow && n.metrics.pixels <= _nearBottomPx) {
      setState(() => _hasNewBelow = false);
    }
    return false;
  }

  // ─────────────────────────────────────────────
  // 이미지 전송
  // ─────────────────────────────────────────────

  // 번호는 사장님이 이 버튼을 눌렀을 때만 나간다(AI 응대도 번호를 주지 않는다). 메시지는 소켓으로 들어온다.
  Future<void> _sharePhone(ChatRoomController ctrl) async {
    final ok = await showAppSheet(
      context,
      title: '내 번호를 보낼까요?',
      message: '알바생에게 사장님 휴대폰 번호가 그대로 보여요.',
      confirmLabel: '보내기',
      cancelLabel: '취소',
    );
    if (!ok || !mounted) return;
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/chat/${ctrl.chatRoomId}/share-phone'),
        body: const {},
      );
      if (resp.statusCode == 200 || !mounted) return;
      final msg = (jsonDecode(resp.body) as Map?)?['message']?.toString();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(msg ?? '번호를 보내지 못했어요.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('번호를 보내지 못했어요.')));
    }
  }

  String _peerName(ChatRoomController ctrl) {
    final n = '${widget.jobInfo[ctrl.isClient ? 'user_name' : 'client_company_name'] ?? ''}'.trim();
    if (n.isEmpty) return ctrl.isClient ? '지원자' : '사장님';
    return ctrl.isClient ? '$n님' : n;
  }

  // ─────────────────────────────────────────────
  // 전화 — 사장님: 직접 전화(정식 조회)·내 번호 보내기·아리 전화 면접은 서로 다른 일(12-25 시안)
  //        알바생: 사장님이 채팅에 직접 남긴 번호만
  // ─────────────────────────────────────────────

  static final _sharedPhone = RegExp(r'사장님 연락처:\s*([0-9][0-9\- ]{7,14}[0-9])');

  Future<void> _showPhoneSheet(ChatRoomController ctrl) async {
    ScreenAnalyticsService.instance.logEvent('chat_phone_open', params: {'room_id': ctrl.chatRoomId, 'user_type': ctrl.userType});
    final name = _peerName(ctrl);
    if (!ctrl.isClient) {
      String? shared;
      for (final m in ctrl.messages) {
        if (m['sender'] == 'client') shared = _sharedPhone.firstMatch('${m['message'] ?? ''}')?.group(1) ?? shared;
      }
      if (shared != null) return _showNumber('$name이 공유한 번호예요', formatPhone(shared));
      final ask = await showAppSheet(
        context,
        title: '공유받은 번호가 없어요',
        message: '사장님이 번호를 보내면 여기서 전화할 수 있어요. 지원한 공고의 사장님은 채용 연락을 위해 내 번호를 볼 수 있어요.',
        confirmLabel: ctrl.inputEnabled ? '요청 문구 쓰기' : '확인',
        cancelLabel: ctrl.inputEnabled ? '닫기' : null,
      );
      if (ask && mounted && ctrl.inputEnabled) {
        // 쓰던 글이 있으면 지우지 않고 뒤에 붙인다. 보내는 건 본인이
        final now = _messageController.text.trim();
        _fillInput([if (now.isNotEmpty) now, '근무 조건을 여쭤보고 싶은데 잠깐 통화 가능하세요?'].join('\n'));
      }
      return;
    }
    final canAri = _piAvailable && _pi == null && _beforeProposal(ctrl);
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '전화와 연락처',
        bodyPadding: const EdgeInsets.only(top: 4, bottom: 20),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetTile(
              icon: Icons.phone_outlined, title: '$name에게 직접 전화', subtitle: '지원자 번호를 확인한 뒤 내가 걸어요.',
              onTap: () => Navigator.pop(ctx, 'call'),
            ),
            if (ctrl.inputEnabled)
              AppSheetTile(
                icon: Icons.contact_phone_outlined, title: '내 번호 보내기', subtitle: '이 채팅에 내 번호를 남겨요.',
                onTap: () => Navigator.pop(ctx, 'share'),
              ),
            if (canAri)
              AppSheetTile(
                leading: const Iljui(size: 24), title: '아리 전화 면접', subtitle: '질문과 이용 조건을 먼저 확인해요.',
                onTap: () => Navigator.pop(ctx, 'ari'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'call':
        await _callApplicant(ctrl, name);
      case 'share':
        await _sharePhone(ctrl);
      case 'ari':
        await _askPhone(ctrl, widget.jobInfo['user_name']?.toString());
    }
  }

  Future<void> _callApplicant(ChatRoomController ctrl, String name) async {
    final plain = '${widget.jobInfo['user_name'] ?? '지원자'}'.trim();
    if (!await confirmApplicantPhone(context, plain.isEmpty ? '지원자' : plain) || !mounted) return;
    try {
      final jobId = int.tryParse('${ctrl.jobSource['id'] ?? ctrl.jobSource['job_id'] ?? ''}');
      final me = (await SharedPreferences.getInstance()).getInt('userId');
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/applicants/by-client/$me?includeCanceled=1'),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) throw Exception('지원 내역 조회 실패');
      final a = [
        for (final j in ((jsonDecode(res.body)['jobs'] as List?) ?? const []).cast<Map<String, dynamic>>().map(JobApplicantGroup.fromJson))
          if (j.jobId == jobId) ...j.applicants.where((x) => x.workerId == ctrl.roomWorkerId),
      ].firstOrNull;
      if (a == null || a.isCanceled || a.applicationId <= 0) {
        throw const ApplicantContactException('지원이 취소됐거나 연락처를 볼 수 있는 지원 내역이 없어요.');
      }
      final phone = await fetchApplicantPhone(a.applicationId);
      if (mounted) await _showNumber('$name 전화번호', phone);
    } on ApplicantContactException catch (e) {
      if (mounted) await showAppSheet(context, title: '지금은 연락처를 볼 수 없어요', message: e.message);
    } catch (_) {
      if (mounted) ctrl.onShowSnackbar?.call('연락처를 불러오지 못했어요. 다시 눌러 주세요.');
    }
  }

  Future<void> _showNumber(String title, String phone) async {
    final call = await showAppChoiceSheet(
      context,
      title: title,
      message: '전화를 걸면 내 번호가 상대에게 보일 수 있어요.',
      child: Text(phone, style: AppTextStyles.h2),
      confirmLabel: '전화 앱 열기',
      cancelLabel: '복사',
    );
    if (call == null || !mounted) return;
    if (call && await launchUrl(Uri(scheme: 'tel', path: phone.replaceAll('-', ''))).catchError((_) => false)) return;
    await Clipboard.setData(ClipboardData(text: phone));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(call ? '전화 앱을 열지 못해 번호를 복사했어요.' : '번호를 복사했어요.')));
    }
  }

  Future<void> _pickAndSendImage(ChatRoomController ctrl) async {
    if (!ctrl.inputEnabled) {
      ctrl.onShowSnackbar?.call('아직 채팅이 열리지 않았어요.');
      return;
    }
    final XFile? pickedFile;
    try {
      pickedFile = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (_) {
      ctrl.onShowSnackbar?.call('사진을 열지 못했어요. 휴대폰 설정에서 사진 권한을 확인해 주세요.');
      return;
    }
    if (pickedFile == null || !mounted) return;

    final imageFile = File(pickedFile.path);
    final name = _peerName(ctrl);
    final job = '${ctrl.jobSource['title'] ?? ctrl.jobSource['job_title'] ?? ''}'.trim();
    final shouldSend = await showAppSheet(
      context,
      title: '$name에게 이 사진을 보낼까요?',
      message: '${job.isEmpty ? '' : '$job\n'}이름표, 번호, 다른 사람의 얼굴이 찍혔는지 확인해 주세요.',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Image.file(imageFile, height: 220, fit: BoxFit.contain),
      ),
      cancelLabel: '취소',
      confirmLabel: '사진 보내기',
    );
    if (!shouldSend || !mounted) return;
    await ctrl.sendImage(imageFile);
  }

  // ─────────────────────────────────────────────
  // 메시지 전송
  // ─────────────────────────────────────────────

  /// '계약서도 바로' 푸시(hire_contract·contract_compose)로 들어오면 그 약속의 [계약서 보내기]를 바로 연다 (#576)
  Future<void> _openContractFromPush(ChatRoomController ctrl) async {
    final id = int.tryParse('${widget.jobInfo['_openContractFor'] ?? ''}');
    if (id == null) return;
    await ctrl.fetchWorkConfirmations();
    if (!ctrl.isClient) return;
    final c = ctrl.workConfirmations
        .where((c) => c.id == id && c.contractStatus == null)
        .firstOrNull;
    if (c == null || !mounted) return;
    await showSendContractSheet(
      context, c, onDone: ctrl.fetchWorkConfirmations,
    );
  }

  bool _coachHidden = false; // 통화 답 시트에서 [채팅 계속] — 이 화면에서는 답 줄을 다시 띄우지 않는다
  bool _plusOpen = false; // + 판

  /// + 판(12-16 시안): 수락 뒤 계약서를 맨 위 한 줄로, 나머지 도구는 짧은 이름 네 칸
  Widget _plusPanel(ChatRoomController ctrl, String? workerName, VoidCallback? onProfile) {
    final pick = coachPick(ctrl.workConfirmations, isClient: true, checkedIn: ctrl.checkedIn);
    final phone = _piAvailable && _pi == null && _beforeProposal(ctrl);
    final hired = ctrl.isConfirmed || ctrl.hasAcceptedWork;
    final name = (workerName ?? '').trim().isEmpty ? '알바생' : workerName!.trim();
    void go(String a, VoidCallback f) {
      ScreenAnalyticsService.instance.logEvent('chat_plus_tap', params: {'room_id': ctrl.chatRoomId, 'action': a});
      setState(() => _plusOpen = false);
      f();
    }
    // 320pt·큰 글씨에서 이름이 넘쳤다 — 칸 높이는 글자에 맞추고 이름은 두 줄까지
    Widget item(String label, IconData icon, VoidCallback onTap) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 52, height: 52,
              decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(18)),
              child: Icon(icon, color: AppColors.primaryDark),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: AppColors.textPrimary)),
          ]),
        ),
      ),
    );
    Widget row(String title, String sub, IconData icon, VoidCallback onTap) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(children: [
          Icon(icon, color: AppColors.textPrimary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
              Text(sub, style: AppTextStyles.body2),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
        ]),
      ),
    );
    final client = ctrl.isClient;
    final active = ctrl.status == 'active';
    final rows = [
      if (client && active && !ctrl.isCompleted)
        row(hired ? '다른 날 제안' : '근무 제안', '날짜와 조건을 확인하고 보내요', Icons.event_available_outlined,
            () => go('propose', () => _showProposeSheet(ctrl, via: 'plus'))),
      if (client && phone && active)
        row('아리 전화 면접', '질문과 이용 조건을 먼저 확인해요', Icons.phone_in_talk_outlined,
            () => go('ari_call', () => _askPhone(ctrl, workerName))),
    ];
    final tools = [
      item('사진', Icons.image_outlined, () => go('photo', () => _pickAndSendImage(ctrl))),
      item('전화', Icons.phone_outlined, () => go('call', () => _showPhoneSheet(ctrl))),
      item('공고', Icons.work_outline_rounded, () => go('job', () => _openJobDetail(ctrl))),
      if (client)
        item('내 번호', Icons.contact_phone_outlined, () => go('phone', () => _sharePhone(ctrl)))
      else if (onProfile != null)
        item('업체 정보', Icons.storefront_outlined, () => go('profile', onProfile)),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (client && pick.step == 'contract' && pick.target != null) ...[
            Material(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => go('contract', () => showSendContractSheet(context, pick.target!, onDone: ctrl.fetchWorkConfirmations)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(children: [
                    const Icon(Icons.description_outlined, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('계약서 보내기', style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
                        Text('$name 님이 ${shortDay(pick.target!.workDate)} 근무를 수락했어요', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          ...rows,
          if (rows.isNotEmpty) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [...tools, for (var i = tools.length; i < 4; i++) const Spacer()],
          ),
        ],
      ),
    );
  }
  // ── 전화 면접 — 사장님 GET /room/:id, 알바생 GET /by-job/:jobId ──
  Map<String, dynamic>? _pi;
  bool _piAsked = false;
  bool _piAvailable = false;
  bool _piCancelling = false;
  bool _ownerTyped = false;
  int _piMsgN = -1;
  int _piRequest = 0;
  Timer? _piRefresh;

  Future<void> _loadPi(ChatRoomController ctrl) async {
    if (!mounted) return;
    final request = ++_piRequest;
    _piRefresh?.cancel();
    Map<String, dynamic>? r;
    if (ctrl.isClient) {
      final room = await PhoneInterviewApi.room(ctrl.chatRoomId);
      if (!mounted || request != _piRequest) return;
      if (room != null) {
        _piAvailable = room.available;
        r = room.interview;
      } else {
        r = _pi; // 일시적인 오류로 예약이 없어진 것처럼 보이지 않게 한다.
      }
      // 통화 시작·재예약은 새 메시지 없이 바뀔 수 있다. 진행 중인 방만 다시 확인한다.
      if (const {'awaiting', 'queued', 'calling', 'inbound'}.contains(r?['status'])) {
        _piRefresh = Timer(const Duration(seconds: 30), () => _loadPi(ctrl));
      }
    } else {
      final j = ctrl.jobSource;
      final id = int.tryParse('${j['id'] ?? j['job_id'] ?? j['jobId'] ?? ''}');
      if (id == null) return;
      r = await PhoneInterviewApi.workerByJob(id);
    }
    if (mounted && request == _piRequest) setState(() => _pi = r);
  }

  Future<void> _cancelPi(ChatRoomController ctrl) async {
    if (_piCancelling || _piStatus != 'queued') return;
    setState(() => _piCancelling = true);
    ClientTrackingService.instance.track('phone_interview_cancel', properties: {'room_id': ctrl.chatRoomId});
    final error = await PhoneInterviewApi.cancelRoom(ctrl.chatRoomId);
    if (!mounted) return;
    setState(() => _piCancelling = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      await _loadPi(ctrl);
      return;
    }
    ++_piRequest; // 먼저 시작한 방 조회가 지난 예약을 되살리지 않도록 한다.
    _piRefresh?.cancel();
    setState(() => _pi = {'status': 'skipped', 'reason': 'owner_cancel'});
    _inputFocusNode.requestFocus();
  }

  String get _piStatus => '${_pi?['status'] ?? ''}';
  Object? get _piAt => _pi?['scheduled_at'] ?? _pi?['scheduledAt'];
  bool get _piMissedChat => const {'no_answer', 'machine'}.contains(_piStatus) && (_pi?['chat_fallback_at'] ?? _pi?['chatAt']) != null;

  /// 채팅방 맨 위 고정 띠 — 전화 예정(파랑+취소)·통화 중·안 받음(주황). 없으면 null
  Widget? _phonePin(ChatRoomController ctrl, String? workerName) {
    // 방 정보 다음에 로그인 역할과 메시지가 채워진다. 그 전에는 사장님도 기본값인 알바생으로 보인다.
    if (ctrl.isLoadingJobInfo || ctrl.isLoading) return null;
    if (!_piAsked) {
      _piAsked = true;
      _piMsgN = ctrl.messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPi(ctrl));
      return null;
    }
    // 아리 알림·요약 메시지가 오면 다시 읽는다(예정 → 통화 중 → 끝·안 받음)
    if (_piMsgN != ctrl.messages.length) {
      _piMsgN = ctrl.messages.length;
      if (_pi == null || const {'awaiting', 'queued', 'calling', 'inbound', 'partial', 'no_answer', 'machine'}.contains(_piStatus)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadPi(ctrl));
      }
    }
    if (_pi == null) {
      if (!_piAvailable || !_beforeProposal(ctrl) || _ownerTyped ||
          ctrl.messages.any((m) => m['sender'] == 'client')) {
        return null;
      }
      return _helperRow(
        '아리가 전화로 물어볼까요?',
        sub: '일정·경력을 묻고 답변을 여기에 정리해요.',
        action: ('질문 확인', () => _askPhone(ctrl, workerName)),
      );
    }
    final name = (workerName ?? '').trim().isEmpty ? '지원자님' : '${workerName!.trim()}님';
    Widget bar(String text, {bool warn = false, (String, VoidCallback)? action}) => Container(
          width: double.infinity,
          color: warn ? AppColors.warningLight : AppColors.primaryLight,
          padding: EdgeInsets.fromLTRB(14, action == null ? 11 : 4, 4, action == null ? 11 : 4),
          child: Row(children: [
            Icon(Icons.phone_in_talk_rounded, size: 18, color: warn ? AppColors.warning : AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, height: 1.35))),
            if (action != null)
              TextButton(
                onPressed: action.$2,
                child: Text(action.$1, style: AppTextStyles.body2.copyWith(color: warn ? AppColors.warning : AppColors.primary, fontWeight: FontWeight.w700)),
              ),
          ]),
        );
    final when = callTimeText(_piAt);
    if (!ctrl.isClient) {
      // 지원 직후 시간 창을 닫았거나 사장님이 나중에 요청해도 여기서 한 번에 바꾼다(Codex 사용성 v2 관문3·6)
      final id = int.tryParse('${_pi?['id'] ?? ''}');
      if (_piStatus == 'queued' && id != null) {
        final now = kstNow();
        Future<void> pick(String w) async {
          ScreenAnalyticsService.instance.logEvent('phone_interview_when', params: {'when': w, 'where': 'chat_pin'});
          final err = await PhoneInterviewApi.chooseWhen(id, w);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? (w == 'chat' ? '채팅으로 여쭤볼게요.' : '전화 시간을 변경했어요.'))));
          _loadPi(ctrl);
        }
        Widget opt(String label, String w) => TextButton(
              onPressed: () => pick(w),
              style: TextButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 10)),
              child: Text(label, style: AppTextStyles.body2.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
            );
        return Column(mainAxisSize: MainAxisSize.min, children: [
          bar('070-5235-7982 알바일주 아리(AI)가 $when 전화해요'),
          Container(
            color: AppColors.primaryLight,
            padding: const EdgeInsets.only(left: 32, bottom: 4),
            alignment: Alignment.centerLeft,
            child: Wrap(children: [
              if (interviewTimeOpen(now)) opt('지금 받기', 'now'),
              if (canDelayInterview(now)) opt('30분 뒤', 'later'),
              opt('채팅으로', 'chat'),
            ]),
          ),
        ]);
      }
      return switch (_piStatus) {
        'queued' => bar('070-5235-7982 알바일주 아리(AI)가 $when 전화해요'),
        'calling' => bar('070-5235-7982 알바일주 아리(AI)가 지금 전화하고 있어요'),
        _ => null,
      };
    }
    if (!ctrl.inputEnabled || ctrl.isCompleted) return null;
    if (_piStatus == 'queued') {
      if (_ownerTyped || ctrl.messages.any((m) => m['sender'] == 'client')) return null;
      return _inputFocusNode.hasFocus
          ? bar('지금 답하면 아리 전화 예약이 취소돼요', warn: true)
          : AriInterviewBand.scheduled(at: _piAt, onDirect: _piCancelling ? null : () => _cancelPi(ctrl));
    }
    if (_pi?['reason'] == 'owner_cancel' && !_ownerTyped && !ctrl.messages.any((m) => m['sender'] == 'client')) {
      return bar('아리 전화를 취소했어요\n지원자에게 직접 답장해 주세요');
    }
    if (_piStatus == 'done' && _beforeProposal(ctrl) && !_coachHidden) {
      final summary = '${_pi?['summary'] ?? ''}'.trim();
      if (summary.isEmpty) return null;
      final answers = _piAnswers;
      return AriInterviewBand.done(
        verdict: _pi?['verdict'],
        summary: summary,
        onPropose: () => _showProposeSheet(ctrl, via: 'phone_interview'),
        onAnswers: answers.isEmpty ? null : () => _showPhoneAnswers(ctrl, workerName, answers),
      );
    }
    if (_piStatus == 'calling' || _piStatus == 'inbound') return bar('아리가 지금 $name과 통화하고 있어요');
    if (_piMissedChat) return bar('$name이 전화를 안 받아서 아리가 채팅으로 물어봤어요', warn: true);
    if (const {'no_answer', 'machine'}.contains(_piStatus)) return bar('$name이 전화를 안 받았어요. 30분 뒤 한 번 더 걸어요');
    // 중간에 끊김·거절도 사장님이 알아야 기다리지 않는다(12-16 대표 실기기 시험: partial인데 아무것도 안 보였다)
    final chatted = (_pi?['chat_fallback_at'] ?? _pi?['chatAt']) != null;
    if (_piStatus == 'partial') {
      final answers = _piAnswers;
      return bar(
        chatted ? '통화가 끊겨서 남은 질문은 채팅으로 물어봤어요' : '통화가 중간에 끊겼어요. 채팅으로 이어 가 주세요',
        warn: true,
        action: answers.isNotEmpty && _beforeProposal(ctrl) ? ('답 자세히', () => _showPhoneAnswers(ctrl, workerName, answers)) : null,
      );
    }
    if (_piStatus == 'refused' || _pi?['reason'] == 'refused') return bar('$name이 전화 대신 채팅을 골랐어요${chatted ? '. 아리가 채팅으로 물어봤어요' : ''}', warn: true);
    if (chatted && !_ownerTyped) return bar('아리 · 채팅으로 물어보는 중');
    return null;
  }

  /// 통화 끝난 답(질문별) — 카드에 그대로
  List<(String, String)> get _piAnswers => [
        for (final a in (_pi?['answers'] is List ? _pi!['answers'] as List : const []))
          if (a is Map && '${a['answer'] ?? ''}'.trim().isNotEmpty) ('${a['label'] ?? a['key'] ?? ''}', '${a['answer']}'.trim()),
      ];
  /// 사장님 앱바 이름 옆 상태 칩(12-16 시안) — 공고 줄 단계 바·상태 문장 대신. 알바생은 null
  ChatStage? _ownerStage(ChatRoomController ctrl) {
    if (!ctrl.isClient) return null;
    const ok = AppColors.badgeSameDay, plain = AppColors.textSecondary;
    final w = ctrl.openWorkConfirmation;
    if (ctrl.isCompleted) return const ChatStage('근무 완료', ok);
    final group = pinnedWorkGroup(groupWorkConfirmations(ctrl.workConfirmations));
    if (group != null && isPartlyAccepted(group)) return const ChatStage('일부 확정', plain);
    if (w != null) {
      return switch (w.progressStep) {
        1 => const ChatStage('제안 보냄', plain),
        2 when isArrived(w, checkedIn: ctrl.checkedIn) => const ChatStage('출근함', ok),
        2 => const ChatStage('근무 확정', ok),
        3 => const ChatStage('출근함', ok),
        _ => null,
      };
    }
    if (ctrl.workConfirmations.any((c) => c.status == 'completed')) return const ChatStage('근무 끝남', plain);
    if (ctrl.isConfirmed || ctrl.hasAcceptedWork) return const ChatStage('근무 확정', ok);
    if (ctrl.status == 'pending') return const ChatStage('수락 대기', plain);
    if (ctrl.status != 'active') return null;
    // 알바생 말에 1시간 넘게 답이 없으면 주황(예전 공고 줄 '답장 기다린 지 N시간째')
    final since = _workerWaitingSince(ctrl);
    final waited = since == null ? null : DateTime.now().difference(since);
    if (waited != null && waited >= const Duration(hours: 1)) {
      return ChatStage('답장 ${waited.inHours >= 24 ? '${waited.inDays}일' : '${waited.inHours}시간'}째', AppColors.badgeUrgent, needsAction: true);
    }
    return const ChatStage('대화 중', plain);
  }

  // 전화 면접은 위 띠에만 둔다. 입력창 위는 계약서 > 제안 권유 > 아리 답장 추천 중 하나만.
  //    예전 대화 맨 아래 큰 아리 카드(바로 제안·계약서)는 알바생 마지막 말을 화면 밖으로 밀어냈다
  Widget _composerHelper(ChatRoomController ctrl, String? workerName) {
    if (_plusOpen) return const SizedBox.shrink();
    if (ctrl.isClient) {
      if (MediaQuery.viewInsetsOf(context).bottom == 0) {
        final line = _contractNudge(ctrl, workerName) ?? _proposeNudge(ctrl, workerName);
        if (line != null) return line;
      }
    }
    return _buildQuickReplies(ctrl);
  }

  bool _jobClosed(ChatRoomController ctrl) {
    final j = ctrl.jobSource;
    return const {'closed', 'deleted', 'expired'}.contains('${j['job_status'] ?? j['status'] ?? ''}');
  }

  /// 사장님이 아직 근무를 보내지 않은 방인가(제안·확정 전)
  bool _beforeProposal(ChatRoomController ctrl) =>
      ctrl.isClient && ctrl.status == 'active' && !ctrl.isCompleted && !ctrl.isLoadingJobInfo && !_jobClosed(ctrl) &&
      ctrl.openWorkConfirmation == null && !ctrl.isConfirmed && !ctrl.hasAcceptedWork;

  Future<void> _showPhoneAnswers(ChatRoomController ctrl, String? workerName, List<(String, String)> answers) async {
    ScreenAnalyticsService.instance.logEvent('ari_coach_tap', params: {'room_id': ctrl.chatRoomId, 'action': 'phone_answers'});
    final name = (workerName ?? '').trim().isEmpty ? '지원자' : workerName!.trim();
    final go = await showAppChoiceSheet(
      context,
      title: '아리가 들은 답변',
      message: '$name 님과 통화했어요.',
      child: Text(answers.map((a) => '${a.$1}  ${a.$2}').join('\n'),
          style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600, height: 1.5)),
      confirmLabel: '근무 제안',
      cancelLabel: '채팅 계속',
    );
    if (!mounted || go == null) return;
    if (go) return _showProposeSheet(ctrl, via: 'phone_answers');
    setState(() => _coachHidden = true);
    _inputFocusNode.requestFocus();
  }

  bool _askingPhone = false;
  Future<void> _askPhone(ChatRoomController ctrl, String? workerName) async {
    if (_askingPhone || !_beforeProposal(ctrl)) return;
    _askingPhone = true;
    try {
      final j = ctrl.jobSource;
      final id = int.tryParse('${j['id'] ?? j['job_id'] ?? j['jobId'] ?? ''}');
      final roomId = ctrl.chatRoomId;
      ScreenAnalyticsService.instance.logEvent('ari_coach_tap', params: {'room_id': roomId, 'action': 'phone'});
      ClientTrackingService.instance.track('phone_interview_offer_tap', properties: {'room_id': roomId, 'where': 'chat_helper'});
      Future<Map<String, dynamic>?> readJob() async => id == null ? null :
          PhoneInterviewApi.job(id).timeout(const Duration(seconds: 7)).catchError((_) => null);
      final job = await readJob();
      if (!mounted) return;
      final q = job?['quota'];
      if (job == null || job['available'] != true || q is! Map || interviewQuestions(job).isEmpty) {
        await showAppSheet(context, title: '전화 면접을 확인하지 못했어요', message: '잠시 뒤 다시 시도해 주세요.');
        return;
      }
      if ((q['left'] ?? 0) == 0 || q['minutesLeft'] == 0) {
        final bill = q['kind'] == 'trial' || q['kind'] == 'job' ? await BillingService.fetchSummary() : null;
        if (!mounted) return;
        final offer = bill != null && !bill.fromLegacy && bill.subscription == null && bill.subscriptionFor('many')?.phoneTerms != null;
        final go = await showAppSheet(context, title: '남은 전화 면접이 없어요',
          message: '횟수 또는 통화 시간을 모두 썼어요. 채팅은 계속할 수 있어요.',
          confirmLabel: offer ? '구독 혜택 보기' : '확인', cancelLabel: offer ? '채팅 계속' : null);
        if (mounted && offer && go == true) await Navigator.pushNamed(context, '/subscribe', arguments: 'chat_phone_limit');
        return;
      }
      if (!interviewTimeOpen(kstNow())) {
        await showAppSheet(context, title: '지금은 전화할 수 없어요', message: '오전 9시부터 오후 8시 48분 전까지 요청할 수 있어요. 지금은 채팅으로 연락해 주세요.');
        return;
      }
      final yes = await confirmInterview(
        context, job: job, title: '${j['title'] ?? '전화 면접'}',
        names: [(workerName ?? '').trim().isEmpty ? '지원자' : workerName!.trim()],
      );
      if (yes != true || !mounted || !await ensureAiConsent(context) || !mounted) return;
      final latest = await readJob();
      if (!mounted || !_beforeProposal(ctrl) || roomId != ctrl.chatRoomId) return;
      final quota = latest?['quota'];
      if (!interviewTimeOpen(kstNow()) || latest?['available'] != true || quota is! Map ||
          (quota['left'] ?? 0) == 0 || quota['minutesLeft'] == 0 ||
          jsonEncode(interviewQuestions(latest)) != jsonEncode(interviewQuestions(job))) {
        await showAppSheet(context, title: '전화는 요청하지 않았어요', message: '질문과 남은 통화량, 요청 가능한 시간을 다시 확인해 주세요.');
        return;
      }
      final msg = await PhoneInterviewApi.callRoom(roomId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      _loadPi(ctrl);
    } finally {
      _askingPhone = false;
    }
  }

  bool _ariProposalChecked = false;

  Future<void> _reviewAriProposal(ChatRoomController ctrl) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      final latest = await ctrl.loadRoomWork();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (latest.isNotEmpty || !_beforeProposal(ctrl) || !ctrl.inputEnabled) {
        ctrl.onShowSnackbar?.call('제안할 수 있는지 채팅과 기존 근무를 확인해 주세요.');
        return;
      }
      await _showProposeSheet(ctrl, via: 'ari_work_review');
    } catch (_) {
      if (mounted) ctrl.onShowSnackbar?.call('최신 근무를 확인하지 못했어요. 채팅에서 다시 확인해 주세요.');
    }
  }

  // 한 줄 권유의 [나중에] — 방마다 저장(propose_nudge_off_<방>·contract_nudge_off_<방>). 읽는 동안은 숨김
  final Map<String, bool> _nudgeOff = {};
  bool _nudgeShownLogged = false;

  bool _isNudgeOff(String key) {
    if (_nudgeOff[key] case final v?) return v;
    _nudgeOff[key] = true;
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _nudgeOff[key] = p.getBool(key) ?? false);
    });
    return true;
  }

  void _turnNudgeOff(String key) {
    setState(() => _nudgeOff[key] = true);
    SharedPreferences.getInstance().then((p) => p.setBool(key, true));
  }

  /// 수락 뒤 계약서 — ＋ 판 맨 위와 같은 조건. 판을 열기 전에도 보이게(12-16 사용성 검사)
  Widget? _contractNudge(ChatRoomController ctrl, String? workerName) {
    final pick = coachPick(ctrl.workConfirmations, isClient: true, checkedIn: ctrl.checkedIn);
    if (pick.step != 'contract' || pick.target == null) return null;
    final key = 'contract_nudge_off_${ctrl.chatRoomId}';
    if (_isNudgeOff(key)) return null;
    final name = (workerName ?? '').trim().isEmpty ? '알바생' : workerName!.trim();
    void log(String a) => ScreenAnalyticsService.instance.logEvent('chat_contract_nudge', params: {'room_id': ctrl.chatRoomId, 'action': a});
    return _helperRow(
      '$name 님이 ${shortDay(pick.target!.workDate)} 근무를 수락했어요',
      later: ('나중에', () {
        log('dismiss');
        _turnNudgeOff(key);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('＋를 누르면 언제든 계약서를 보낼 수 있어요.')));
      }),
      action: ('계약서 보내기', () {
        log('tap');
        showSendContractSheet(context, pick.target!, onDone: ctrl.fetchWorkConfirmations);
      }),
    );
  }

  // 제안 권유: 알바생 마지막 말이 '가능해요'로 들리고 아직 제안 전
  Widget? _proposeNudge(ChatRoomController ctrl, String? workerName) {
    if (!_beforeProposal(ctrl) || !ctrl.inputEnabled) return null;
    final last = _lastTalk(ctrl);
    if (last?['sender'] != 'worker' || !looksLikeYes('${last!['message'] ?? ''}')) return null;
    if (_isNudgeOff('propose_nudge_off_${ctrl.chatRoomId}')) return null;
    void log(String a) => ScreenAnalyticsService.instance.logEvent('chat_propose_nudge', params: {'room_id': ctrl.chatRoomId, 'action': a});
    if (!_nudgeShownLogged) {
      _nudgeShownLogged = true;
      log('show');
    }
    final name = (workerName ?? '').trim().isEmpty ? '지원자' : workerName!.trim();
    return _helperRow(
      '$name 님이 가능하다고 했어요',
      sub: '이 조건으로 제안할까요?',
      later: ('나중에', () {
        log('dismiss');
        _turnNudgeOff('propose_nudge_off_${ctrl.chatRoomId}');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('이 방에서는 다시 묻지 않아요. 위 [근무 제안]으로 언제든 보낼 수 있어요.')));
      }),
      action: ('제안하기', () {
        log('tap');
        _quickHire(ctrl, workerName);
      }),
    );
  }

  /// 입력창 위 연파랑 한 줄. 좁은 폭·큰 글씨면 버튼을 글 아래로 내린다
  Widget _helperRow(String title, {String? sub, (String, VoidCallback)? action, (String, VoidCallback)? later}) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        if (sub != null)
          Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
      ],
    );
    final buttons = [
      if (later != null)
        TextButton(
          onPressed: later.$2,
          style: TextButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 8)),
          child: Text(later.$1, style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary)),
        ),
      if (action != null)
        Material(
          color: AppColors.primaryDark,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: InkWell(
            onTap: action.$2,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Center(
                  widthFactor: 1,
                  child: Text(action.$1, maxLines: 1,
                      style: AppTextStyles.body2.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: LayoutBuilder(builder: (context, c) {
        final narrow = buttons.isNotEmpty && c.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 330;
        final head = Row(children: [
          const Iljui(size: 22),
          const SizedBox(width: 8),
          Expanded(child: text),
          if (!narrow) ...buttons,
        ]);
        if (!narrow) return head;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head,
          Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
        ]);
      }),
    );
  }

  /// [이분으로 할게요](12-14): 공고 조건 그대로 작은 확인 시트 → [보내기] 한 번(서버가 빈 칸을 공고에서 채운다).
  /// 확정은 예전처럼 알바생 [할게요] 뒤(묶음 2a). 날짜가 없거나 지났거나 요일·장기 공고면 예전 조건 시트로.
  bool _proposing = false;

  Future<void> _quickHire(ChatRoomController ctrl, String? workerName, {bool direct = false}) async {
    if (_proposing) return; // 보내는 중 또 누르면 제안이 두 번 나간다
    final j = ctrl.jobSource;
    ScreenAnalyticsService.instance.logEvent('chat_confirm_tap', params: {'room_id': ctrl.chatRoomId, if (direct) 'via': 'ari_coach'});
    final jobId = int.tryParse('${j['id'] ?? j['job_id'] ?? ''}');
    final workerId = ctrl.roomWorkerId;
    final date = DateTime.tryParse('${j['start_date'] ?? ''}'.trim());
    final time = formatTimeRange(j['start_time'], j['end_time']);
    final weekdays = '${j['weekdays'] ?? ''}'.trim();
    final longJob = j['job_type'] == 'long' || (weekdays.isNotEmpty && weekdays != 'null');
    if (j['posting_dates'] != null || jobId == null || workerId == null || date == null || time.isEmpty || longJob ||
        DateUtils.dateOnly(date).isBefore(DateUtils.dateOnly(DateTime.now()))) {
      return _showProposeSheet(ctrl, via: 'sheet_fallback');
    }
    final pay = formatJobPay('${j['pay'] ?? ''}', '${j['pay_type'] ?? ''}', includeType: true);
    final title = '${j['title'] ?? ''}'.trim();
    // 아리 카드의 [이대로 제안 보내기]는 카드에 조건을 이미 보여 줬다 — 확인 시트 없이 바로
    final ok = direct ? true : await showAppChoiceSheet(
      context,
      title: '${(workerName ?? '').trim().isEmpty ? '이 지원자' : '${workerName!.trim()}님'}으로 할까요?',
      message: '알바생이 [할게요]를 누르면 채용이 확정돼요.',
      child: Text(
        [
          if (title.isNotEmpty) title,
          [DateFormat('M월 d일(E)', 'ko_KR').format(date), time, if (pay.isNotEmpty) pay].join(' · '),
        ].join('\n'),
        style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
      ),
      confirmLabel: '보내기',
      cancelLabel: '조건 바꾸기',
    );
    if (ok == null || !mounted) return; // 바깥을 눌러 닫음
    if (!ok) return _showProposeSheet(ctrl, via: 'sheet_edit');
    _proposing = true;
    try {
      await WorkConfirmationService.propose(chatRoomId: ctrl.chatRoomId, jobId: jobId, workerId: workerId);
    } on WorkConfirmationException catch (e) {
      // 공고에 급여가 없는 등(서버 MISSING_FIELDS) — 칸을 채우는 조건 시트로
      if (e.code == 'MISSING_FIELDS') return _showProposeSheet(ctrl, via: 'sheet_fallback');
      ctrl.onShowSnackbar?.call(e.message);
      return;
    } catch (_) {
      ctrl.onShowSnackbar?.call('보내지 못했어요. 잠시 후 다시 해 주세요.');
      return;
    } finally {
      _proposing = false;
    }
    ScreenAnalyticsService.instance.logEvent('chat_confirm_done', params: {'room_id': ctrl.chatRoomId, 'via': direct ? 'ari_coach' : 'quick'});
    if (mounted) setState(() {});
    await ctrl.fetchWorkConfirmations();
    ctrl.onShowSnackbar?.call('보냈어요. 알바생이 [할게요]를 누르면 확정되고 알려 드려요.');
  }

  Future<void> _showProposeSheet(ChatRoomController ctrl, {String via = 'sheet'}) async {
    final jobSource = ctrl.jobSource;
    final jobId = int.tryParse(
      jobSource['id']?.toString() ?? jobSource['job_id']?.toString() ?? '',
    );
    final workerId = ctrl.roomWorkerId;
    if (jobId == null || workerId == null) {
      ctrl.onShowSnackbar?.call('채팅방 정보를 불러오는 중이에요.');
      return;
    }
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => ProposeWorkConfirmationSheet(
            chatRoomId: ctrl.chatRoomId,
            jobId: jobId,
            workerId: workerId,
            jobLocation: jobSource['location']?.toString(),
            // 급여는 그대로 넘기고 시트가 시급으로 바꾼다(일급 ÷ 근무시간). 예전엔 일급이 '시급' 칸에 그대로 들어갔다
            defaultWage: int.tryParse(
              (jobSource['pay'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), ''),
            ),
            payType: jobSource['pay_type']?.toString(),
            defaultDate: jobSource['start_date']?.toString(),
            defaultEndDate: jobSource['end_date']?.toString(),
            postingDays: PostingDays.fromJson(jobSource),
            workerName: widget.jobInfo['user_name']?.toString(),
            takenDates: {
              for (final c in ctrl.workConfirmations)
                if (c.progressStep >= 1) c.workDate.split('T').first: c.status == 'proposed' ? '답변 대기' : '확정',
            },
            defaultStartTime: jobSource['start_time']?.toString(),
            defaultEndTime: jobSource['end_time']?.toString(),
            weekdays: jobSource['weekdays']?.toString(),
        jobType: jobSource['job_type']?.toString(),
        onPropose: (_) {
              ScreenAnalyticsService.instance.logEvent('chat_confirm_done', params: {'room_id': ctrl.chatRoomId, 'via': via});
              if (mounted) setState(() {});
              ctrl.fetchWorkConfirmations();
              ctrl.onShowSnackbar?.call('보냈어요. 알바생이 [할게요]를 누르면 알려 드려요.');
            },
          ),
    );
  }

  Future<void> _showEndSchedule(ChatRoomController ctrl) async {
    final schedule = ctrl.workSchedule;
    if (schedule == null) return;
    final ended = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ScheduleEndSheet(
        schedule: schedule,
        onEnd: (lastDate, reason) =>
            AriService.endSchedule(schedule.id, lastDate, reason: reason),
      ),
    );
    if (ended == true && mounted) {
      await ctrl.fetchWorkConfirmations();
      ctrl.onShowSnackbar?.call('마지막 근무일까지 일해요.');
    }
  }

  Future<void> _showQuitSchedule(ChatRoomController ctrl) async {
    final schedule = ctrl.workSchedule;
    if (schedule == null) return;
    final sent = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => ScheduleQuitSheet(schedule: schedule,
        onSend: (date, reason) async { await AriService.requestQuit(schedule.id, date, reason); }),
    );
    if (sent == true && mounted) await ctrl.fetchWorkConfirmations();
  }

  Future<void> _updateQuit(ChatRoomController ctrl, Future<void> Function() action) async {
    try {
      await action();
      if (mounted) await ctrl.fetchWorkConfirmations();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _sendMessage(ChatRoomController ctrl) async {
    final content = _messageController.text.trim();
    if (content.isEmpty) return;
    if (ctrl.isClient) ctrl.aiActive = false; // 사장님이 직접 답하면 서버도 AI를 멈춘다
    if (ctrl.isClient) setState(() => _ownerTyped = true); // 서버가 발신 직전 취소(owner_wrote)

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    if (userId == null) return;

    _messageController.clear();
    _saveDraft();
    ctrl.sendMessage(content, userId);
  }

  // ─────────────────────────────────────────────
  // 공고 상세 이동
  // ─────────────────────────────────────────────

  bool _navigatingToDetail = false;

  void _openJobDetail(ChatRoomController ctrl) async {
    if (_navigatingToDetail) return;
    // 공고 상세 fetch(loadJobInfo)가 아직 안 끝났으면 기다린다 — 설명 없이 열리는 것 방지
    if (ctrl.jobSource['description'] == null) {
      await ctrl.loadJobInfo();
      if (!mounted) return;
    }
    final map = ctrl.jobSource;

    try {
      final normalized = _normalizeJobMap(map);
      final job = Job.fromJson(normalized);
      _navigatingToDetail = true;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)));
    } catch (e) {
      final rawId = map['id']?.toString();
      if (rawId != null && rawId.isNotEmpty && mounted) {
        _navigatingToDetail = true;
        await Navigator.pushNamed(context, '/job-detail', arguments: rawId);
      } else {
        ctrl.onShowSnackbar?.call('공고를 열 수 없어요.');
      }
    } finally {
      _navigatingToDetail = false;
    }
  }

  Map<String, dynamic> _normalizeJobMap(Map<String, dynamic> m) {
    dynamic pick(List keys) {
      for (final k in keys) {
        if (m[k] != null) return m[k];
      }
      return null;
    }

    String? str(dynamic v) => v?.toString();
    int? integer(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString().trim());
    }

    double? dbl(dynamic v) {
      if (v == null) return null;
      if (v is double) return v;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString().trim());
    }

    final idStr = str(pick(['id', 'job_id', 'jobId']));
    final clientId = integer(pick(['client_id', 'clientId']));
    final lat = dbl(pick(['lat', 'latitude']));
    final lng = dbl(pick(['lng', 'longitude', 'lon']));
    final startDate = parseDateLoose(pick(['start_date', 'startDate']));
    final endDate = parseDateLoose(pick(['end_date', 'endDate']));
    final startTime = str(pick(['start_time', 'startTime']));
    final endTime = str(pick(['end_time', 'endTime']));

    return {
      // 원본 필드 보존 — 아래 정규화 키만 덮어쓴다.
      // (예전엔 화이트리스트라 description·pay_type·category·이미지 등이 통째로 유실됐다)
      ...m,
      'id': idStr,
      'clientId': clientId,
      'client_id': clientId,
      'title': str(pick(['title'])),
      'company': str(pick(['client_company_name', 'company'])),
      'status': str(pick(['status'])),
      'pay': integer(pick(['pay', 'salary', 'wage'])) ?? 0,
      'location': str(pick(['location', 'address', 'addr'])),
      'location_city': str(pick(['location_city', 'locationCity', 'city'])),
      'locationCity': str(pick(['location_city', 'locationCity', 'city'])),
      'lat': lat,
      'lng': lng,
      'startDate': startDate,
      'endDate': endDate,
      'start_date': startDate,
      'end_date': endDate,
      'startTime': startTime,
      'endTime': endTime,
      'start_time': startTime,
      'end_time': endTime,
      'weekdays': str(pick(['weekdays'])),
      'thumbnailUrl': str(pick(['thumbnail_url', 'thumbnailUrl'])),
    };
  }

  // ─────────────────────────────────────────────
  // 캘린더 이동
  // ─────────────────────────────────────────────

  void _openWorkerCalendar(ChatRoomController ctrl) {
    final src = ctrl.jobSource;
    final jobId = int.tryParse(
      (src['id'] ?? src['job_id'] ?? src['jobId'])?.toString() ?? '',
    );
    final jobTitle = (src['title'] ?? src['job_title'] ?? '').toString().trim();
    Navigator.pushNamed(
      context,
      '/worker-calendar',
      arguments: {
        'focusJobId': jobId,
        'focusTitle': jobTitle,
        'fromChatRoom': true,
      },
    );
  }

  // ─────────────────────────────────────────────
  // 리뷰 이동
  // ─────────────────────────────────────────────

  void _goReview(ChatRoomController ctrl) {
    final src = ctrl.jobSource;
    final jobId = int.tryParse(
      (src['id'] ?? src['job_id'] ?? src['jobId'])?.toString() ?? '',
    );
    final clientId = int.tryParse(
      (src['client_id'] ?? src['clientId'])?.toString() ?? '',
    );
    final jobTitle = (src['title'] ?? src['job_title'] ?? '').toString().trim();
    final companyName =
        (src['client_company_name'] ?? src['company'] ?? '기업')
            .toString()
            .trim();

    if (jobId == null || clientId == null || jobTitle.isEmpty) {
      ctrl.onShowSnackbar?.call('리뷰에 필요한 공고 정보가 부족합니다.');
      return;
    }
    Navigator.pushNamed(
      context,
      '/review',
      arguments: {
        'jobId': jobId,
        'clientId': clientId,
        'jobTitle': jobTitle,
        'companyName': companyName,
      },
    );
  }

  // ─────────────────────────────────────────────
  // 캘린더 추가 다이얼로그
  // ─────────────────────────────────────────────

  /// 출근 확정 = 이 앱에서 가장 좋은 순간. 작은 팝업 대신 완료 화면 (2026-10)
  /// [days]: 여러 날 [모두 할게요]로 수락한 날들 — 날짜 칸에 모두 보인다
  Future<void> _showAddToCalendarDialog(
    WorkConfirmation conf, [
    List<WorkConfirmation>? days,
  ]) async {
    if (!mounted) return;
    String dayText(WorkConfirmation c) {
      final d = DateTime.tryParse(c.workDate.split('T').first);
      return d == null ? c.workDate.split('T').first : DateFormat('M월 d일 (E)', 'ko_KR').format(d);
    }
    final many = days != null && days.length > 1;
    final r = await showAppSuccess(
      context,
      // 윙크 일주이 손 흔들기 (12-07 알바생 순간들)
      title: many ? '${days.length}일 같이 일하게 됐어요!' : '같이 일하게 됐어요!',
      mood: IljuiMood.wink,
      motion: IljuiMotion.wave,
      message: acceptedReminderText(conf.workDate),
      facts: [
        if (conf.companyName != null) ('근무지', conf.companyName!),
        ('날짜', many ? days.map(dayText).join('\n') : dayText(conf)),
        (
          '시간',
          '${conf.startTime.substring(0, 5)} ~ ${conf.endTime.substring(0, 5)}',
        ),
        acceptedPayFact(many ? days : [conf]),
      ],
      primaryLabel: '캘린더에서 보기',
      secondaryLabel: '채팅으로 돌아가기',
    );
    if (r == 'primary') {
      _addToCalendar(conf);
    } else {
      maybeRequestStoreReview(); // 같이 일하게 된 순간(#685) — 캘린더로 가면 그 화면을 가리지 않게 묻지 않는다
    }
  }

  void _addToCalendar(WorkConfirmation conf) {
    // 앱 내 캘린더로 이동 — work_confirmations는 이미 DB에 저장되어 있음
    final datePart = conf.workDate.split('T').first;
    final focusDay = DateTime.tryParse(datePart);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkerCalendarScreen(initialFocusDay: focusDay),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // 캘박 차단 다이얼로그
  // ─────────────────────────────────────────────

  Future<void> _showCancelBlockedByCalendarDialog(
    ChatRoomController ctrl,
  ) async {
    final go = await showAppSheet(
      context,
      title: '확정된 근무라 바로 취소할 수 없어요',
      message: ctrl.canCancel ? '확정된 근무를 먼저 취소해 주세요.' : '취소할 수 있는 시간도 지났어요.',
      confirmLabel: '캘린더로 이동',
      cancelLabel: '닫기',
    );

    if (go == true) {
      Future.microtask(() => _openWorkerCalendar(ctrl));
    }
  }

  // ─────────────────────────────────────────────
  // 지원 취소 확인 다이얼로그
  // ─────────────────────────────────────────────

  /// 알바생 출근 확인 응답. [못 가요]만 확인을 받는다(파괴적 작업이라 다이얼로그 예외)
  Future<void> _workerStatus(
    BuildContext context,
    ChatRoomController ctrl,
    WorkConfirmation confirm,
    String status,
  ) async {
    if (status == 'checked_in') {
      await runChatCheckin(context, ctrl, confirm);
      return;
    }
    if (status == 'cancelled') {
      // 걱정 일주이(12-07) — 혼내지 않고 같이 걱정한다
      final ok = await showAppSheet(
        context,
        title: '이 근무에 못 가시나요?',
        message: '사장님에게 바로 알려요.\n수락 뒤 취소하면 매너 점수 3점, 활동 점수 15점이 깎여요.', // 서버와 같은 값(12-16)
        confirmLabel: '못 가요',
        cancelLabel: '닫기',
        destructive: true,
        child: const Center(child: Iljui(size: 40, mood: IljuiMood.worried, motion: IljuiMotion.shake)),
      );
      if (!ok) return;
    }
    await ctrl.respondToWorkConfirmation(confirm, status);
    // 전날 [갈게요] — 화이팅 일주이로 받아 준다(12-07 알바생 순간들). 실패면 상태가 안 바뀌어 그냥 지나간다
    if (status == 'day_before_confirmed' &&
        context.mounted &&
        ctrl.workConfirmations.any((c) => c.id == confirm.id && c.status == status)) {
      showIljuiSnack(context, IljuiMood.fight, '좋아요! 내일 만나요.\n사장님께 알렸어요.');
    }
  }

  Future<void> _confirmNoShow(
    BuildContext context,
    ChatRoomController ctrl,
    WorkConfirmation confirm,
  ) async {
    final confirmed = await showAppSheet(
      context,
      title: '노쇼 신고',
      message: '해당 알바생이 출근하지 않았나요?\n노쇼 처리 시 알바생 신뢰도 점수가 크게 감소합니다.',
      cancelLabel: '취소',
      confirmLabel: '노쇼 확정',
      destructive: true,
    );
    if (confirmed) {
      await ctrl.respondToWorkConfirmation(confirm, 'no_show');
      if (!context.mounted) return;
      _showReplaceWorkerSheet(context, confirm);
    }
  }

  // 노쇼 처리 뒤 대체 알바생 찾기 — 공용 확인 시트(#719). 환급은 서버가 노쇼 처리 때 이미 한다(여기선 안내만)
  Future<void> _showReplaceWorkerSheet(
    BuildContext context, WorkConfirmation confirm,
  ) async {
    final jobTitle =
        widget.jobInfo['title']?.toString() ??
        widget.jobInfo['job_title']?.toString() ??
        '공고';
    final go = await showAppSheet(
      context,
      title: '노쇼 처리됐어요',
      message: '바로 공개 이용권 1개가 자동 환급됩니다.',
      cancelLabel: '나중에 하기',
      confirmLabel: '대체 알바생 찾기',
    );
    if (!go || !context.mounted) return;
    Navigator.pushNamed(
      context,
      '/nearby-workers',
      arguments: {
        'jobId': confirm.jobId,
        'clientId': confirm.clientId,
        'jobTitle': jobTitle,
      },
    );
  }

  // ─────────────────────────────────────────────
  // 긴급호출 수락/거절 (알바생 전용)
  // ─────────────────────────────────────────────

  Future<void> _respondToUrgentCall(String status) async {
    final logId = widget.jobInfo['direct_message_log_id'];
    if (logId == null || _urgentCallBusy) return;
    setState(() => _urgentCallBusy = true);
    try {
      final resp = await AuthenticatedHttpClient.patchJson(
        Uri.parse('$baseUrl/api/direct-message/$logId/respond'),
        body: {'status': status},
      );
      if (resp.statusCode == 200) {
        setState(() => _urgentCallStatus = status);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                status == 'accepted' ? '긴급호출을 수락했어요!' : '긴급호출을 거절했어요.',
              ),
              backgroundColor:
                  status == 'accepted'
                      ? AppColors.gradeB
                      : AppColors.textSecondary,
            ),
          );
      }
    } catch (_) {}
    if (mounted) setState(() => _urgentCallBusy = false);
  }

  // 상대가 알림을 못 받는 상태 안내. 회색 톤으로 조용히 — 경고가 아니라 정보.
  /// 상태 안내 한 줄 (2026-10). 테두리 상자 두 개가 쌓여 대화가 아래로 밀렸다 → 화면 폭 얇은 띠
  Widget _statusStrip(IconData icon, String text, Color color) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: const BoxDecoration(
        color: AppColors.bgMuted,
        border: Border(bottom: BorderSide(color: AppColors.borderSub)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.caption.copyWith(
                fontSize: AppFontSize.meta,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeerUnreachableBanner() => _statusStrip(
    Icons.notifications_off_outlined,
    '사장님이 알림을 꺼둬서 확인이 늦을 수 있어요',
    AppColors.textSecondary,
  );

  Widget _buildUrgentCallBanner(ChatRoomController ctrl) {
    final isUrgent =
        widget.jobInfo['is_urgent_call'] == 1 ||
        widget.jobInfo['is_urgent_call'] == true;
    if (!isUrgent || ctrl.userType != 'worker') return const SizedBox.shrink();
    if (_urgentCallStatus == 'accepted') {
      // '수락 완료'만 쓰면 출근까지 확정된 걸로 읽혔다 — 다음에 무엇을 기다리는지 말한다.
      // 근무 카드가 이미 있으면 카드·공고 줄이 상태를 말한다(같은 말 두 번이던 '제안이 왔어요' 띠는 뺐다)
      if (ctrl.workConfirmations.isNotEmpty) return const SizedBox.shrink();
      return _statusStrip(
        Icons.hourglass_empty_rounded,
        '긴급호출에 응답했어요 · 사장님의 근무 제안을 기다리는 중',
        AppColors.textSecondary,
      );
    }
    if (_urgentCallStatus == 'rejected') {
      return _statusStrip(
        Icons.block_rounded,
        '긴급호출을 거절했어요',
        AppColors.textSecondary,
      );
    }
    if (_urgentCallStatus != 'sent') return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.urgentCall,
        borderRadius: BorderRadius.circular(AppRadius.md),
        
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.bolt_rounded, size: 17, color: Colors.white),
              SizedBox(width: 6),
              Text(
                '긴급 호출이 왔어요!',
                style: TextStyle(
                  fontSize: AppFontSize.button,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '사장님이 지금 바로 일할 분을 찾고 있어요.\n수락하면 바로 연결됩니다.',
            style: TextStyle(
              fontSize: AppFontSize.meta, color: Colors.white70, height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed:
                      _urgentCallBusy
                          ? null
                          : () => _respondToUrgentCall('rejected'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  child: const Text('거절'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed:
                      _urgentCallBusy
                          ? null
                          : () => _respondToUrgentCall('accepted'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.urgentCall,
                  ),
                  child:
                      _urgentCallBusy
                          ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.urgentCall,
                            ),
                          )
                          : const Text('수락하기'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmCancelApplication(ChatRoomController ctrl) async {
    if (ctrl.userType != 'worker') {
      ctrl.onShowSnackbar?.call('지원 취소는 구직자만 가능합니다.');
      return;
    }
    if (ctrl.hasWorkSession) {
      _showCancelBlockedByCalendarDialog(ctrl);
      return;
    }
    final confirmed = await showApplyCancelConfirm(context);
    if (!confirmed) return;
    await ctrl.cancelApplication();
  }

  // ─────────────────────────────────────────────
  // 빈 채팅 안내
  // ─────────────────────────────────────────────

  Widget _buildEmptyChatNotice(bool isClient) {
    // TIP 알약·테두리 카드·근거 없는 '알바일주 데이터 기준'·파란 알약 버튼 → 글 두 줄 + 글자 버튼 하나.
    // 사장님 화면에 알바생용 문구('사장님께 자기소개와 장점')가 뜨던 것도 역할별로 나눴다.
    final greeting =
        isClient
            ? '안녕하세요, 지원해 주셔서 감사해요. 근무 가능하신지 여쭤봐도 될까요?'
            : '안녕하세요, 지원한 알바생입니다. 근무 가능해서 연락드려요.';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isClient ? '먼저 인사를 건네 보세요' : '사장님께 먼저 인사해 보세요',
              textAlign: TextAlign.center,
              style: AppTextStyles.body1.copyWith(
                fontWeight: FontWeight.w700, color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isClient
                  ? '근무 가능 여부를 물어보면 답장이 빨라요'
                  : '출근 가능한 날과 비슷한 경험을 적으면 답장이 빨라요',
              textAlign: TextAlign.center,
              style: AppTextStyles.body2,
            ),
            const SizedBox(height: 8),
            AppTextLink(
              '인사말 넣기',
              onPressed: () {
                if (_messageController.text.trim().isEmpty) _messageController.text = greeting;
                _scrollToBottom(force: true);
                _inputFocusNode.requestFocus();
              },
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // build
  // ─────────────────────────────────────────────

  Widget _typingSummary(ChatRoomController ctrl) {
    final job = ctrl.jobSource;
    final shifts =
        ctrl.workConfirmations
            .where(
              (c) =>
                  _liveWork.contains(c.status) && (c.status == 'checked_in' || !isWorkDatePast(c.workDate)),
            )
            .toList()
          ..sort(
            (a, b) => '${a.workDate} ${a.startTime}'.compareTo(
              '${b.workDate} ${b.startTime}',
            ),
          );
    final shift = shifts.where((c) => c.status == 'checked_in').firstOrNull ?? shifts.firstOrNull;
    final name =
        [
          shift?.companyName,
          job['client_company_name'],
          job['company'],
          job['title'],
          job['job_title'],
        ].whereType<String>().where((v) => v.trim().isNotEmpty).firstOrNull ??
        '공고';
    final date = DateTime.tryParse(shift?.workDate ?? '');
    final day = isWorkDateToday(shift?.workDate)
        ? '오늘'
        : date == null
        ? ''
        : '${date.month}월 ${date.day}일';
    final time = RegExp(
      r'^(\d{1,2}):(\d{2})',
    ).firstMatch(shift?.startTime ?? '');
    final hour = time == null ? '' : "${int.parse(time[1]!)}시${time[2] == '00' ? '' : ' ${time[2]}분'}";
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Flexible(
            child: Text(
              name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2,
            ),
          ),
          if (shift != null)
            Text(
              ' · ${[day, hour, '근무'].where((s) => s.isNotEmpty).join(' ')}', style: AppTextStyles.body2,
            ),
        ],
      ),
    );
  }

  // 12-14 신고: 차단했는데 방이 그대로 — 프로필에서 차단하고 돌아오면 이 방도 닫는다(서버가 목록에서 뺐다)
  Future<void> _openProfile(String route, int id) async {
    final r = await Navigator.pushNamed(context, route, arguments: id);
    if (r == 'blocked' && mounted) Navigator.pop(context, 'updated');
  }

  // 12-14 신고: 나가기가 목록 길게 누르기·밀기에만 있어 못 찾았다 — 방 안 ⋮에도 둔다
  Future<void> _confirmLeave(ChatRoomController ctrl) async {
    final ok = await showAppSheet(
      context,
      title: '채팅방 나가기',
      message: ctrl.isClient
          ? '내 채팅 목록에서 사라지고, 구직자에게 채팅이 종료됐다는 안내가 가요.'
          : '채팅 목록에서 사라지고, 확정되지 않은 지원은 취소돼요.\n사장님에게 나갔다는 안내가 가요.',
      confirmLabel: '나가기',
      cancelLabel: '취소',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      final res = await AuthenticatedHttpClient.delete(
        Uri.parse('$baseUrl/api/chat/leave/${ctrl.chatRoomId}'),
      );
      if (!mounted) return;
      if (res.statusCode == 200 || res.statusCode == 404) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('채팅방을 나갔어요.')));
        Navigator.pop(context, 'updated');
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(Msg.chatLeaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<ChatRoomController>();

    // 상대방 정보
    String? targetName;
    String? targetThumbnailUrl;
    VoidCallback? onProfileTap;

    if (ctrl.userType == 'client') {
      targetName = widget.jobInfo['user_name']?.toString();
      targetThumbnailUrl = widget.jobInfo['user_thumbnail_url']?.toString();
      final wId = int.tryParse(widget.jobInfo['worker_id']?.toString() ?? '') ?? ctrl.roomWorkerId;
      if (wId != null) {
        if (!_summaryAsked) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _loadWorkerSummary(wId),
          );
        }
        onProfileTap = () => _openProfile('/worker-profile', wId);
      }
      if (widget.jobInfo['_ariPropose'] == true && !_ariProposalChecked && !ctrl.isLoadingJobInfo && !ctrl.isLoading) {
        _ariProposalChecked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _reviewAriProposal(ctrl));
      }
      final closingJobId = int.tryParse('${ctrl.jobSource['id'] ?? ctrl.jobSource['job_id'] ?? ''}');
      if (!_closingAsked && closingJobId != null && (ctrl.isConfirmed || ctrl.hasAcceptedWork)) {
        _closingAsked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadClosing(closingJobId));
      }
    } else {
      targetName = widget.jobInfo['client_company_name']?.toString() ?? '기업';
      targetThumbnailUrl = widget.jobInfo['client_thumbnail_url']?.toString();
      final cId = int.tryParse(widget.jobInfo['client_id']?.toString() ?? '');
      if (cId != null) {
        onProfileTap = () => _openProfile('/client-profile', cId);
      }
    }

    final src = ctrl.jobSource;
    final jobTitle = (src['title'] ?? src['job_title'] ?? '').toString().trim();

    // 목록 위젯을 먼저 만든다 — 사장님 공고 줄을 누르면 이 목록의 근무 시트를 연다
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    // 사장님 공고 줄([근무 제안])은 쓰는 중에도 둔다 — 키보드를 열면 제안 버튼이 사라졌다(12-16 사용성 검사).
    // 근무가 끝난 방은 평가 칸까지 붙어 키보드 위가 좁아지니 한 줄 요약으로
    // 작은 화면은 키보드 위에 대화가 남게 한 줄 요약으로(12-25)
    final keepJobBar = ctrl.isClient && !ctrl.isCompleted &&
        MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom >= 340;
    final phonePin = _phonePin(ctrl, targetName);
    final showPhonePin = phonePin != null &&
        (!typing || (ctrl.isClient && (_piStatus == 'queued' || _pi?['reason'] == 'owner_cancel')));
    final offerInBand = showPhonePin && ctrl.isClient && _piStatus == 'done';
    final messageList = ChatMessageList(
                                    hideWorkCard: typing,
                                    messages: ctrl.messages,
                                    // 근무 끝난 방은 마지막 아리 안내도 접기(패널 '근무가 끝났어요'와 같은 기준, main c4f2492)
                                    foldAllBots: ctrl.isCompleted ||
                                        ctrl.status != 'active' ||
                                        isWorkDatePast(
            '${ctrl.jobSource['end_date'] ?? ctrl.jobSource['start_date'] ?? ''}',
          ),
                                    scrollController: _scrollController,
                                    userType: ctrl.userType,
                                    onProfileTap: onProfileTap,
                                    targetThumbnailUrl: targetThumbnailUrl,
                                    targetName: targetName,
                                    workConfirmations: ctrl.workConfirmations,
                                    onAcceptWorkConfirmation:
                                        (confirm) async {
                                          final others = ctrl.workConfirmations.any((c) =>
                                              c.id != confirm.id && c.groupId != null && c.groupId == confirm.groupId && c.status == 'proposed' && !c.isExpiredProposal);
                                          if (!await confirmAcceptProposal(context, [confirm], othersOpen: others) || !context.mounted) return;
                                          // 사장님이 서명한 근로계약서가 있으면 [수락하기] → 본인인증 → 수락과 함께 알바생 서명
                                          if (confirm.contractStatus == 'client_signed') {
                                            final impUid = await verifyIdentityForSigning(context);
                                            if (impUid == null) {
                                              ctrl.onShowSnackbar?.call('본인인증을 마쳐야 수락과 서명이 돼요.');
                                              return;
                                            }
                                            await ctrl.respondToWorkConfirmation(
            confirm, 'accepted',
                                                signContract: true, identityImpUid: impUid,
          );
                                            return;
                                          }
                                          await ctrl.respondToWorkConfirmation(confirm, 'accepted');
                                        },
                                    onAcceptAllWorkConfirmations: (open) async {
                                      if (await confirmAcceptProposal(context, open)) await ctrl.acceptAllWorkConfirmations(open);
                                    },
                                    checkedIn: ctrl.userType == 'worker' && ctrl.checkedIn,
                                    onRejectWorkConfirmation: (confirm) async {
                                      // [어려워요]는 한 번 확인(감점 없음)
                                      if (await confirmDeclineProposal(context)) {
                                        await ctrl.respondToWorkConfirmation(confirm, 'cancelled');
                                      }
                                    },
                                    loadWork: ctrl.loadRoomWork,
                                    onRetryCheckin: (work) => runChatCheckin(context, ctrl, work, retry: true),
                                    onWorkConfirmationsChanged: ctrl.fetchWorkConfirmations,
                                    onNoShowWorkConfirmation:
                                        (confirm) => _confirmNoShow(context,
                                          ctrl,
                                          confirm),
                                    onWorkerStatusWorkConfirmation:
                                        (confirm, status) =>
                                            _workerStatus(context,
                                              ctrl,
                                              confirm,
                                              status),
                                    onRetryMessage: ctrl.retryMessage,
                                    onDeleteMessage: ctrl.discardFailed,
                                    // 입력창 실제 높이(빠른 답장·여러 줄 포함) — 112 고정이면 마지막 메시지를 가렸다(교차 검토 #10)
                                    inputOverlayHeight: _inputOverlayH,
                                  );
    // 시범 가게(아리 배정) 근무 번호 — 사장님 [확인]은 최신 것
    final ariId = ctrl.workConfirmations
        .where((c) => c.ariAssignmentId != null)
        .firstOrNull
        ?.ariAssignmentId; // 최신 순
    // 알바생 [퇴근했어요] 대상: 아직 퇴근 안 한 살아 있는 근무 중 출근한 것, 없으면 지금 시간 창(시작 2시간 전~끝)인 것(§7-15)
    final outable = ctrl.workConfirmations.where(
      (c) => c.ariAssignmentId != null && c.ariOutAt == null && _liveWork.contains(c.status),
    );
    final outConf =
        outable.where((c) => c.status == 'checked_in').firstOrNull ??
        outable
            .where(
              (c) => inShiftWindow(
                c.workDate, startTime: c.startTime, endTime: c.endTime,
              ),
            )
            .firstOrNull;
    // 출근은 GPS든 카드든 — 어느 쪽이든 출근했으면 [퇴근했어요]
    final checkinChoices = ctrl.workConfirmations
        .where(
          (c) =>
        c.progressStep == 2 && inShiftWindow(
                c.workDate, startTime: c.startTime, endTime: c.endTime,
              ),
        )
        .toList();
    final checkinWork = checkinChoices.singleOrNull;
    final outId = (ctrl.checkedIn || outConf?.status == 'checked_in') && !_clockedOut ? outConf?.ariAssignmentId : null;

    // PopScope: 결과 전달하면서 iOS 엣지 스와이프 뒤로가기 유지
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.pop(context, 'updated');
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          resizeToAvoidBottomInset: true,
          // 회색 바탕 위 회색 말풍선은 구분이 약했다 — 흰 바탕 (당근·토스 채팅)
          backgroundColor: AppColors.bgCard,

          // ── 앱바
          appBar: AlbailjuAppBar(
            leading: IconButton(
              tooltip: '뒤로',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.pop(context, 'updated'),
            ),
            // 문제가 생기는 자리는 채팅방인데 신고·차단은 상대 프로필에만 있었다.
            // 구현을 옮기지는 않고(프로필 화면이 이미 갖고 있다) 진입점만 연다.
            actions: [
                      // 좁은 폭(320)에서는 상대 이름이 먼저 — 전화는 ＋ 안에도 있다
                      if ((MediaQuery.sizeOf(context).width >= 360 || !ctrl.inputEnabled) && !ctrl.isLoadingJobInfo && (int.tryParse('${ctrl.jobSource['id'] ?? ctrl.jobSource['job_id'] ?? ''}') ?? 0) > 0)
                        IconButton(
                          tooltip: '전화와 연락처',
                          icon: const Icon(Icons.phone_outlined),
                          onPressed: () => _showPhoneSheet(ctrl),
                        ),
                      ChatRoomMoreMenu(
                      isClient: ctrl.isClient,
                      schedule: ctrl.workSchedule,
                      onProfile: onProfileTap,
                      onEndSchedule: ctrl.isClient && ctrl.workSchedule != null
                          ? () => _showEndSchedule(ctrl)
                          : null,
                      onQuit: !ctrl.isClient && ctrl.workSchedule?.quit == null
                          ? () => _showQuitSchedule(ctrl) : null,
                      onLeave: () => _confirmLeave(ctrl),
                      ),
                    ],
            titleWidget: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: onProfileTap ?? () {},
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: AppColors.bgMuted,
                    backgroundImage:
                        (targetThumbnailUrl != null &&
                                targetThumbnailUrl.isNotEmpty)
                            ? NetworkImage(targetThumbnailUrl)
                            : null,
                    child:
                        (targetThumbnailUrl == null ||
                                targetThumbnailUrl.isEmpty)
                            ? const Icon(
                              Icons.person_rounded,
                              color: AppColors.textDisabled,
                            )
                            : null,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onProfileTap,
                    child: AlbailjuChatAppBarTitle(
                      name: targetName ?? '상대방',
                      userType: ctrl.userType,
                      status: ctrl.status,
                      jobTitle: jobTitle,
                      summary: ctrl.isClient ? _workerSummary : onProfileTap == null ? null : '업체 정보 보기',
                      stage: _ownerStage(ctrl),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── 바디
          body: Column(
            children: [
              if (ctrl.workSchedule?.quit?['status'] == 'notice')
                ScheduleQuitCard(
                  schedule: ctrl.workSchedule!, isClient: ctrl.isClient,
                  workerName: targetName ?? '알바생',
                  onCancel: () => _updateQuit(ctrl, () async {
                    await AriService.cancelQuit(ctrl.workSchedule!.id);
                  }),
                  onAnswer: (answer) => _updateQuit(ctrl, () async {
                    await AriService.answerQuit(ctrl.workSchedule!.id, answer);
                  }),
                ),
              if (typing && !keepJobBar) _typingSummary(ctrl),
              // 공고 요약 패널
              if (!ctrl.isLoadingJobInfo && (!typing || keepJobBar)) ...[
                // 접기 줄 없이 공고 카드 한 장 (2026-10 2차) — 카드가 작아 접을 이유가 없어졌다
                ChatRoomJobPanel(
                    jobSource: ctrl.jobSource,
                    userType: ctrl.userType,
                    isConfirmed: ctrl.isConfirmed || ctrl.hasAcceptedWork,
                    isCompleted: ctrl.isCompleted,
                    hasPendingWorkConfirmation: ctrl.hasPendingWorkConfirmation,
                    workConfirmationStatus: ctrl.openWorkConfirmation?.status,
                    openWork: ctrl.openWorkConfirmation,
                    workConfirmations: ctrl.workConfirmations,
                    schedule: ctrl.workSchedule,
                    status: ctrl.status,
                    onOpenWork: ctrl.isClient && messageList.hasWork ? () => messageList.openWorkSheet(context) : null,
                    onProposeWorkConfirmation: offerInBand ? null : () => _quickHire(ctrl, targetName),
                    onCloseNotice: ctrl.isClient ? _closeNoticeAction(ctrl) : null,
                    // '완료 처리'가 뭘 하는지 몰랐다(12-06 대표) — 누르기 전에 한 번 알려 준다
                    onMarkCompleted: () async {
                      final ok = await showAppSheet(
                        context,
                        title: '근무가 끝났나요?',
                        message: '출근 기록 1번이 남고, 서로 후기를 남길 수 있어요.',
                        cancelLabel: '취소',
                        confirmLabel: '끝났어요',
                      );
                      if (ok) await ctrl.markJobAsCompleted();
                    },
                    workDone: ctrl.openWorkConfirmation == null && ctrl.workConfirmations.any(
                          (c) => c.status == 'completed',
                        ),
                    // 근무 칸이 있는 근무는 출퇴근 확인·완료를 근무 칸 출퇴근에서(12-07 대표 "채팅에서는 제안과 수락 이것만")
                    onConfirmRecord: ariId != null && ctrl.userType == 'client'
                        ? () => Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil(
                            '/client_main', (_) => false,
                            arguments: {'initialTabIndex': 1, 'workSubtab': 2},
                          )
                        : null,
                    onEvaluate:
                        ctrl.userType == 'client' && !ctrl.evaluatedByMe
                            ? (good) => ctrl
                              .submitEvaluation(isGood: good)
                              .catchError((_) {})
                            : null,
                    workLoading: ctrl.workLoading,
                    hasWorkSession: ctrl.hasWorkSession,
                    canCancel: ctrl.canCancel,
                    checkedIn: ctrl.checkedIn || ctrl.workConfirmations.any(
                          (c) =>
                        c.status == 'checked_in' && inShiftWindow(
                                c.workDate, startTime: c.startTime, endTime: c.endTime,
                              ),
                        ),
                    checkinBlock: ctrl.checkinBlock,
                    checkinLoading: ctrl.checkinLoading,
                    hasReviewed: ctrl.hasReviewed,
                    workerWorkConfirmed: ctrl.workerWorkConfirmed,
                    onClockOut: switch (outId) {
                      final id? when !ctrl.isClient => () async {
                        if (!await showAriClockOut(context, id) || !mounted) return;
                        setState(() => _clockedOut = true);
                        await ctrl.fetchChatRoomDetail();
                        await ctrl.fetchWorkConfirmations();
                        await ctrl.fetchWorkState();
                      },
                      _ => null,
                    },
                    onOpenCalendar: () => _openWorkerCalendar(ctrl),
                    onGoMyWork: !ctrl.isClient && (outConf?.ariAssignmentId != null || checkinWork?.ariAssignmentId != null)
                        ? () => Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                            // 알바생 탭 0 = 내 근무(1은 지원) — 지원 탭으로 갔다(12-16 바텀시트 검사)
                            MaterialPageRoute<void>(builder: (_) => const HomeScreen(initialTabIndex: 0)),
                            (_) => false,
                          )
                        : null,
                    clockedOut: _clockedOut || ctrl.workConfirmations.any(
                          (c) => c.ariOutAt != null && c.status == 'checked_in',
                        ),
                    onCancelWorkSession: ctrl.cancelWorkSession,
                    checkinRequest: checkinWork?.checkinRequest,
                    onCheckin: checkinChoices.length > 1
                        ? () => messageList.openWorkSheet(context)
                        : () => runChatCheckin(
                            context, ctrl, checkinWork, retry: checkinWork?.checkinRequest?.state == 'rejected',
                          ),
                    onCancelApplication: () => _confirmCancelApplication(ctrl),
                    onGoReview: () => _goReview(ctrl),
                    onOpenJobDetail: () => _openJobDetail(ctrl),
                  ),
              ],

              if (!typing) ...[
              // 배너들
              ChatRoomConsentBanner(
                show: ctrl.workerSeeConsentButtons,
                busy: ctrl.consentBusy,
                onAccept: () => ctrl.sendConsent(true),
                onReject: () => ctrl.sendConsent(false),
              ),
              ChatRoomCancelledBanner(
                show:
                    ctrl.userType == 'client' &&
                    (ctrl.status == 'cancelled' || ctrl.status == 'canceled'),
                onPostJob: () => Navigator.pushNamed(context, '/post_job'),
              ),

              // 사장님이 알림을 꺼 둔 방이면 알바생에게만 안내 — 사장님에겐 띠를 하나라도 줄인다(12-06 대표 "난잡해")
              if (!ctrl.isClient && ctrl.peerReachable == false && !ctrl.isCompleted && !ctrl.aiAsking)
                _buildPeerUnreachableBanner(),

              // 사장님: 아리가 묻는 중·정리 끝, 채용 전까지만(제안·확정·출근·완료 뒤엔 없음). 알바생: 아리가 묻는 중일 때만
              if (ctrl.isClient
                  ? !showPhonePin && ctrl.aiActive && ctrl.openWorkConfirmation == null && !ctrl.isConfirmed && !ctrl.isCompleted
                  : ctrl.aiAsking)
                AriChatBand(isClient: ctrl.isClient),

              // 긴급호출 수락/거절 배너 (알바생 전용)
              _buildUrgentCallBanner(ctrl),

              ],
              // 예약 중 입력 경고·직접 답장으로 전환한 결과는 키보드 위에도 남긴다.
              if (showPhonePin) phonePin,

              // 메시지 영역
              Expanded(
                child: Stack(
                  children: [
                    // 메시지 목록
                    Positioned.fill(
                      child:
                          ctrl.isLoading
                              ? const AppSkeletonList(rows: 8, bubbles: true)
                              : ctrl.messages.isEmpty &&
                                  ctrl.workConfirmations.isEmpty
                              ? _buildEmptyChatNotice(ctrl.isClient)
                              : NotificationListener<ScrollUpdateNotification>(
                                onNotification: _onScrollUpdate,
                                child: NotificationListener<ScrollStartNotification>(
                                  onNotification: (_) {
                                    FocusScope.of(context).unfocus();
                                    return false;
                                  },
                                  child: messageList,
                                ),
                              ),
                    ),

                    // 위로 올려 읽는 중에 새 메시지가 오면 알려 준다.
                    // (자동 스크롤을 막아 놨으므로 이게 없으면 온 줄을 모른다)
                    if (_hasNewBelow)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: _inputOverlayH + 12,
                        child: Center(
                          child: Material(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(999),
                            elevation: 1,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _scrollToBottom(force: true),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '새 메시지',
                                      style: TextStyle(
                                        fontSize: AppFontSize.body2,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 입력창 (하단 오버레이)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _ReportHeight(
                        onHeight: (h) {
                          final v = h - MediaQuery.of(
                                context,
                              ).padding.bottom; // 목록이 안전 영역을 따로 더한다
                          if (mounted && (v - _inputOverlayH).abs() > 1) setState(() => _inputOverlayH = v);
                        },
                        child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.92),
                              border: const Border(
                                top: BorderSide(
                                  color: AppColors.border,
                                  width: 0.5,
                                ),
                              ),
                            ),
                              padding: EdgeInsets.only(
                                left: 8,
                                right: 8,
                                top: 6,
                                bottom:
                                    MediaQuery.of(context).padding.bottom + 6,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (!ctrl.isClient || !showPhonePin) _composerHelper(ctrl, targetName),
                                  Row(
                                    children: [
                                      IconButton(
                                        tooltip: '첨부하기',
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        icon: AnimatedRotation(turns: _plusOpen ? 0.125 : 0, duration: const Duration(milliseconds: 180), child: const Icon(Icons.add_rounded)),
                                        color: ctrl.inputEnabled
                                            ? AppColors.textSecondary
                                            : AppColors.textDisabled,
                                        onPressed: ctrl.inputEnabled
                                            ? () async {
                                                _inputFocusNode.unfocus();
                                                // 12-16 대표 '바텀시트 별로': 입력칸 아래 판(카톡처럼)
                                                setState(() => _plusOpen = !_plusOpen);
                                              }
                                            : null,
                                      ),
                                      // 좁은 폭(320)에서는 글 쓸 자리가 먼저 — 사진은 ＋ 안에도 있다
                                      if (MediaQuery.sizeOf(context).width >= 360)
                                        IconButton(
                                          tooltip: '사진 보내기',
                                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                          icon: const Icon(Icons.image_outlined),
                                          color: ctrl.inputEnabled ? AppColors.textSecondary : AppColors.textDisabled,
                                          onPressed: ctrl.inputEnabled ? () => _pickAndSendImage(ctrl) : null,
                                        )
                                      else
                                        const SizedBox(width: 4),
                                      Expanded(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: AppColors.bgMuted,
                                            borderRadius: BorderRadius.circular(
                                              24,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                          child: TextField(
                                            controller: _messageController,
                                            focusNode: _inputFocusNode,
                                            enabled: ctrl.inputEnabled,
                                            minLines: 1,
                                            maxLines: 5,
                                            keyboardType:
                                                TextInputType.multiline,
                                            textInputAction:
                                                TextInputAction.newline,
                                            onTapOutside: (_) => FocusScope.of(
                                              context,
                                            ).unfocus(),
                                            decoration: InputDecoration(
                                              filled: false,
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              disabledBorder: InputBorder.none,
                                              // 왜 못 보내는지는 공고 줄·취소 띠가 말한다 — 여기서 또 하지 않는다
                                              hintText: ctrl.inputEnabled
                                                  ? '메시지 입력'
                                                  // 사장님 대화 수락 대기 — 예전엔 공고 줄 문장이 말했다(12-16 줄인 공고 줄)
                                                  : ctrl.isClient && ctrl.status == 'pending'
                                                  ? '알바생이 수락하면 보낼 수 있어요'
                                                  : '지금은 메시지를 보낼 수 없어요',
                                              hintStyle: const TextStyle(
                                                fontSize: AppFontSize.button,
                                                color: AppColors.textTertiary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Material(
                                        color: ctrl.inputEnabled
                                            ? AppColors.primaryDark
                                            : AppColors.textDisabled,
                                        shape: const CircleBorder(),
                                        child: InkWell(
                                          customBorder: const CircleBorder(),
                                          onTap: ctrl.inputEnabled
                                              ? () => _sendMessage(ctrl)
                                              : null,
                                          child: const SizedBox(
                                            width: 44,
                                            height: 44,
                                            child: Icon(
                                              Icons.arrow_upward_rounded,
                                              size: 22,
                                              color: Colors.white,
                                              semanticLabel: '보내기',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_plusOpen && ctrl.inputEnabled) _plusPanel(ctrl, targetName, onProfileTap),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 자식의 높이가 바뀌면 알려 준다(채팅 입력창 → 목록 아래 여백)
class _ReportHeight extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeight;
  const _ReportHeight({required this.onHeight, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderReportHeight(onHeight);
  @override
  void updateRenderObject(
    BuildContext context, _RenderReportHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.onHeight);
  ValueChanged<double> onHeight;
  double? _last;
  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h != _last) {
      _last = h;
      WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(h));
    }
  }
}
