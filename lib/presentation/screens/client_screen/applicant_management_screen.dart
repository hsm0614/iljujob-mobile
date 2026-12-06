// lib/presentation/screens/applicant_management_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/presentation/screens/worker_screen/worker_profile_screen.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/constants.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../data/services/screen_analytics_service.dart';
import '../../../data/services/client_tracking_service.dart';
import '../../chat/chat_room_screen.dart'; // 경로 맞게 수정
import '../../chat/work_confirmation_card.dart';
import '../../../data/services/ari_service.dart';
import '../../ari/ari_hiring_screens.dart';
import '../../widgets/albailju_common.dart';
import '../../../config/app_theme.dart';
import '../../../config/messages.dart';
import '../../../utils/pay_display.dart';
import '../../../utils/store_review.dart';

// ─── 모델 ────────────────────────────────────────────────────────

class ApplicantModel {
  final int applicationId;
  final DateTime appliedAt;
  final bool isConfirmed;
  final bool isCompleted;
  final int workerId;
  final String workerName;
  final String workerPhoneMasked;
  final String? profileImageUrl;
  final int? birthYear;
  final String? gender;
  final int? activityScore;

  /// 구직자가 지원을 취소한 건. 목록에서 지우지 않고 회색으로 남긴다 —
  /// 조용히 사라지면 사장님은 지원자가 왔다 간 사실 자체를 모른다.
  final bool isCanceled;
  final DateTime? canceledAt;

  // 대화 상태 (2026-10-30) — 누구에게 답해야 하는지 목록에서 보이게
  final int? chatRoomId;
  final int unreadCount;
  final String? lastMessage;
  final DateTime? lastSentAt;
  final String? lastSenderType;
  /// 최신 근무 약속 상태 (proposed/accepted/…/completed/no_show)
  final String? workStatus;
  /// 'phone' = 공고의 [전화로 지원]으로 들어온 지원(#270)
  final String? applyChannel;
  // AI 응대(유료 공고) — asking·complete·handed_off·capped·failed·declined_minor
  final String? aiStatus;
  final String? aiSummary;

  ApplicantModel({
    required this.applicationId,
    required this.appliedAt,
    required this.isConfirmed,
    required this.isCompleted,
    required this.workerId,
    required this.workerName,
    required this.workerPhoneMasked,
    this.profileImageUrl,
    this.birthYear,
    this.gender,
    this.activityScore,
    this.isCanceled = false,
    this.canceledAt,
    this.chatRoomId,
    this.unreadCount = 0,
    this.lastMessage,
    this.lastSentAt,
    this.lastSenderType,
    this.workStatus,
    this.applyChannel,
    this.aiStatus,
    this.aiSummary,
  });

  factory ApplicantModel.fromJson(Map<String, dynamic> j) {
    return ApplicantModel(
      applicationId: j['application_id'] ?? 0,
      appliedAt: DateTime.tryParse(j['applied_at'] ?? '') ?? DateTime.now(),
      isConfirmed: j['is_confirmed'] == true || j['is_confirmed'] == 1,
      isCompleted: j['is_completed'] == true || j['is_completed'] == 1,
      workerId: j['worker_id'] ?? 0,
      workerName: j['worker_name'] ?? '이름 없음',
      workerPhoneMasked: j['worker_phone_masked']?.toString() ?? '',
      profileImageUrl: j['profile_image_url'],
      birthYear:
          j['birth_year'] != null ? int.tryParse('${j['birth_year']}') : null,
      gender: j['gender'],
      activityScore:
          j['activity_score'] != null
              ? int.tryParse('${j['activity_score']}') ?? 0
              : 0,
      isCanceled: j['is_canceled'] == true || j['is_canceled'] == 1,
      canceledAt:
          j['canceled_at'] != null
              ? DateTime.tryParse('${j['canceled_at']}')
              : null,
      chatRoomId: int.tryParse('${j['chat_room_id'] ?? ''}'),
      unreadCount: int.tryParse('${j['unread_count'] ?? 0}') ?? 0,
      lastMessage: j['last_message']?.toString(),
      lastSentAt: j['last_sent_at'] != null ? DateTime.tryParse('${j['last_sent_at']}') : null,
      lastSenderType: j['last_sender_type']?.toString(),
      workStatus: j['work_status']?.toString(),
      applyChannel: j['apply_channel']?.toString(),
      aiStatus: j['ai_status']?.toString(),
      aiSummary: j['ai_summary']?.toString(),
    );
  }

  static const _confirmedWork = {
    'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in',
  };

  /// 단계 하나로 — 'pending'(채용 전) · 'proposed'(제안 보냄) · 'confirmed' · 'completed' · 'no_show' · 'canceled'
  String get stage {
    if (isCanceled) return 'canceled';
    if (workStatus == 'no_show') return 'no_show';
    if (isCompleted || workStatus == 'completed') return 'completed';
    if (isConfirmed || _confirmedWork.contains(workStatus)) return 'confirmed';
    if (workStatus == 'proposed') return 'proposed';
    return 'pending';
  }

  /// 사장님이 답할 차례 — 안 읽은 게 있거나 마지막 말이 알바생
  bool get needsReply => !isCanceled && (unreadCount > 0 || lastSenderType == 'worker');

  int get safeActivityScore => activityScore ?? 0;

  String get activityGrade {
    final score = safeActivityScore;
    if (score >= 100) return 'S';
    if (score >= 70) return 'A';
    if (score >= 40) return 'B';
    if (score >= 20) return 'C';
    return 'NEW';
  }

  bool get isNew => !isConfirmed && !isCanceled;
  int get age => birthYear != null ? DateTime.now().year - birthYear! : 0;
  String get genderLabel =>
      gender == 'male'
          ? '남'
          : gender == 'female'
          ? '여'
          : '';

  String get statusLabel {
    if (isCanceled) return '지원 취소';
    if (isCompleted) return '근무 완료';
    if (isConfirmed) return '출근 확정';
    return '처리 필요';
  }

  String get actionLabel {
    if (isCompleted) return '완료 확인';
    if (isConfirmed) return '확정 확인';
    return '채팅하기';
  }

  int get sortWeight {
    if (isCanceled) return 5; // 취소는 항상 맨 아래
    if (needsReply) return 0; // 답할 차례가 맨 위
    return switch (stage) { 'pending' => 1, 'proposed' => 2, 'confirmed' => 3, _ => 4, };
  }
}

class JobApplicantGroup {
  final int jobId;
  final String jobTitle;
  final String? locationCity;
  final String? startDate;
  final String jobStatus;
  final List<ApplicantModel> applicants;
  // 출근 확정 제안 시트 기본값
  final String? location;
  final String? startTime;
  final String? endTime;
  final String? payType;
  final int? pay;
  final String? weekdays;
  final String? jobType;

  JobApplicantGroup({
    required this.jobId,
    required this.jobTitle,
    this.locationCity,
    this.startDate,
    required this.jobStatus,
    required this.applicants,
    this.location,
    this.startTime,
    this.endTime,
    this.payType,
    this.pay,
    this.weekdays,
    this.jobType,
  });

  factory JobApplicantGroup.fromJson(Map<String, dynamic> j) {
    final list =
        (j['applicants'] as List? ?? [])
            .map((a) => ApplicantModel.fromJson(a))
            .toList();
    list.sort((a, b) {
      final byStatus = a.sortWeight.compareTo(b.sortWeight);
      if (byStatus != 0) return byStatus;
      return b.appliedAt.compareTo(a.appliedAt);
    });
    return JobApplicantGroup(
      jobId: j['job_id'] ?? 0,
      jobTitle: j['job_title'] ?? '공고 없음',
      locationCity: j['location_city'],
      startDate: j['start_date'],
      jobStatus: j['job_status'] ?? '',
      applicants: list,
      location: j['location']?.toString(),
      startTime: j['start_time']?.toString(),
      endTime: j['end_time']?.toString(),
      payType: j['pay_type']?.toString(),
      pay: int.tryParse('${j['pay'] ?? ''}'.split('.').first),
      weekdays: j['weekdays']?.toString(),
      jobType: j['job_type']?.toString(),
    );
  }

  /// 취소를 뺀 지원자. 모든 숫자는 이걸 기준으로 센다 —
  /// '3명'에 취소가 섞이면 사장님이 채용 가능 인원을 잘못 읽는다.
  List<ApplicantModel> get activeApplicants =>
      applicants.where((a) => !a.isCanceled).toList();

  int get newCount => activeApplicants.where((a) => a.isNew).length;
  int get pendingCount =>
      activeApplicants.where((a) => !a.isConfirmed && !a.isCompleted).length;
  int get confirmedCount =>
      activeApplicants.where((a) => a.isConfirmed && !a.isCompleted).length;
  int get canceledCount => applicants.length - activeApplicants.length;
}

// ─── 상수 ────────────────────────────────────────────────────────
const int _jobsPerPage = 5;
const int _applicantsPreview = 3;

// ─── 화면 ────────────────────────────────────────────────────────

/// 홈 아리 한 줄 [보기](지원자 정리됨) → 지원자 탭으로 넘기며 이 공고의 지원자 카드를 바로 연다(12-06 시험: 탭에 '할 일 0'만 보여 엇갈렸다)
final ariOpenApplicantsJob = ValueNotifier<int?>(null);

class ApplicantManagementScreen extends StatefulWidget {
  final VoidCallback? onGoHome; // 빈 화면 [내 공고 보기] → 홈 탭
  const ApplicantManagementScreen({super.key, this.onGoHome});

  @override
  State<ApplicantManagementScreen> createState() =>
      _ApplicantManagementScreenState();
}

class _ApplicantManagementScreenState extends State<ApplicantManagementScreen> {
  bool _loading = true;
  bool _bulkSending = false;
  String? _error;
  List<JobApplicantGroup> _groups = [];
  int _currentPage = 1;
  final Map<int, bool> _expanded = {};
  final Map<int, Set<int>> _selectedByJob = {};
  /// 여러 명에게 메시지 — 선택 중인 공고(한 번에 하나)
  int? _selectingJob;
  /// 상태 필터: all · reply(답장할 차례) · pending · confirmed · completed
  String _filter = 'all';
  // 지원자 탭은 '사람' 중심 (시안 3번, 2026-11 — 공고 숫자는 홈이 맡는다). 'jobs'는 예전 공고별 보기(여러 명 메시지)
  String _view = 'people';
  String _peopleTab = 'todo'; // todo · scheduled · done
  bool _sortByScore = false;
  final Map<int, String> _visiblePhones = {};
  final Set<int> _phoneLoading = {};

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView(
      'client_applicant_management',
    );
    _fetch();
    ariOpenApplicantsJob.addListener(_openAriFromHome);
    // 아리 시범 가게면 공고별 지원자 카드 길을 연다(아니면 서버가 꺼짐 → 안 보임)
    AriService.today().then((t) {
      if (!mounted || t['enabled'] != true) return;
      setState(() => _ariPilot = true);
      _ariIntro();
    }, onError: (_) {});
  }

  bool _promiseNudgeLogged = false;
  bool _ariPilot = false;
  bool _ariIntroTried = false;

  // 시범 가게 사장님이 지원자 화면을 처음 열 때 AI 응대 안내 한 번(본 적 있음은 기기에)
  void _ariIntro() {
    final g = _groups.where((g) => g.jobStatus == 'active').firstOrNull;
    if (!_ariPilot || _ariIntroTried || g == null) return;
    _ariIntroTried = true;
    maybeShowAriAiIntro(context, g.jobId);
  }

  @override
  void dispose() {
    ariOpenApplicantsJob.removeListener(_openAriFromHome);
    super.dispose();
  }

  // 목록이 아직 안 왔으면 기다렸다가(_fetch 끝에서 다시 부름) 연다. 목록에 없는 공고면 잊는다
  void _openAriFromHome({bool loaded = false}) {
    final id = ariOpenApplicantsJob.value;
    if (id == null || !mounted) return;
    final g = _groups.where((g) => g.jobId == id).firstOrNull;
    if (g == null && !loaded && _loading) return;
    ariOpenApplicantsJob.value = null;
    if (g != null) _openAriCards(g);
  }

  void _openAriCards(JobApplicantGroup g) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => AriApplicantsScreen(group: g)),
  ).then((_) => _fetch());

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId') ?? 0;
      if (clientId == 0) throw Exception('로그인이 필요합니다.');

      final res = await AuthenticatedHttpClient.get(
        // 취소 지원자는 명시적으로 요청할 때만 내려온다. 구버전 앱은 이 값을
        // 안 보내서 취소 건을 아예 못 받는다 — is_canceled를 모르는 구버전이
        // 취소자를 정상 지원자로 표시하는 걸 막기 위한 장치다.
        Uri.parse(
          '$baseUrl/api/applicants/by-client/$clientId?includeCanceled=1',
        ),
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) throw Exception(
          '서버 오류 (${res.statusCode})',
        ); // 노출 금지 — catch 에서 Msg 로 치환

      final data = jsonDecode(res.body);
      final groups =
          (data['jobs'] as List? ?? [])
              .map((j) => JobApplicantGroup.fromJson(j))
              .toList();

      if (!mounted) return;
      setState(() {
        _groups = groups;
        _loading = false;
        _currentPage = 1;
        _selectedByJob.clear();
        _selectingJob = null;
      });
      _openAriFromHome(loaded: true);
      if (groups.any((g) => g.applicants.any((a) => !a.isCanceled))) {
        Future.delayed(const Duration(seconds: 2), maybeRequestStoreReview);
      }
      _ariIntro();
      // #259 노출: 화면 한 번에 1회 — 근무 약속 보내기 줄이 붙은 지원자 수
      final promisable = groups
          .where((g) => g.jobStatus == 'active')
          .expand((g) => g.applicants)
          .where((a) => a.stage == 'pending')
          .length;
      if (promisable > 0 && !_promiseNudgeLogged) {
        _promiseNudgeLogged = true;
        ClientTrackingService.instance.track(
          'work_promise_nudge_view',
          properties: {'surface': 'applicant_row', 'count': promisable},
        );
      }
    } on AuthSessionExpiredException {
      _redirectToOnboarding();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '잠시 후 다시 시도해 주세요.'; // 'Exception: 서버 오류 (500)'가 그대로 보이던 것. 제목이 이미 '불러오지 못했어요'
        _loading = false;
      });
    }
  }

  bool _matches(ApplicantModel a) => switch (_filter) {
    'reply' => a.needsReply,
    'pending' => a.stage == 'pending' || a.stage == 'proposed',
    'confirmed' => a.stage == 'confirmed',
    'completed' => a.stage == 'completed' || a.stage == 'no_show',
    _ => true,
  };

  List<ApplicantModel> _visibleApplicants(JobApplicantGroup g) {
    final list = g.applicants.where(_matches).toList();
    if (_sortByScore) {
      list.sort((a, b) {
        if (a.isCanceled != b.isCanceled) return a.isCanceled ? 1 : -1;
        return b.safeActivityScore.compareTo(a.safeActivityScore);
      });
    }
    return list;
  }

  // 필터를 걸면 해당 지원자가 없는 공고는 숨긴다 (전체일 땐 지원자 0명 공고도 보인다)
  List<JobApplicantGroup> get _visibleGroups =>
      _filter == 'all' ? _groups : _groups.where((g) => g.applicants.any(_matches)).toList();

  int get _totalPages => (_visibleGroups.length / _jobsPerPage).ceil().clamp(1, 9999);

  List<JobApplicantGroup> get _pagedGroups {
    final groups = _visibleGroups;
    final start = (_currentPage - 1) * _jobsPerPage;
    final end = (start + _jobsPerPage).clamp(0, groups.length);
    return start >= groups.length ? const [] : groups.sublist(start, end);
  }

  // 행에서 바로 [채용 제안] → 조건 확인 카드. 채팅방이 없으면 서버가 만든다(방 단위로 약속을 묶는다)
  Future<void> _proposeFromRow(
    ApplicantModel applicant, JobApplicantGroup group,
  ) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(
              '근무 제안을 보내요. 알바생이 수락하면 확정돼요.', style: AppTextStyles.body2,
            ),
          ),
          Flexible(
            child: ProposeWorkConfirmationSheet(
              chatRoomId: applicant.chatRoomId, // 없으면 서버가 공고·알바생 방을 찾거나 만든다
              jobId: group.jobId,
              workerId: applicant.workerId,
              jobLocation: group.location,
              defaultWage: group.pay, // 시트가 시급으로 바꾼다(일급 ÷ 근무시간)
              payType: group.payType,
              defaultDate: group.startDate,
              defaultStartTime: group.startTime,
              defaultEndTime: group.endTime,
              weekdays: group.weekdays,
              jobType: group.jobType,
              onPropose: (_) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('근무 제안을 보냈어요. 알바생이 수락하면 확정돼요.')),
                );
                _fetch();
              },
            ),
          ),
        ],
      ),
    );
  }

  // 채팅(=채용) 전에 지원자 프로필·신뢰도 확인
  void _goToWorkerProfile(ApplicantModel applicant, JobApplicantGroup group) {
    if (applicant.workerId <= 0) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (ctx) => WorkerProfileScreen(
              workerId: applicant.workerId,
              onChat: () {
                Navigator.pop(ctx);
                _goToChat(applicant, group);
              },
            ),
      ),
    );
  }

  Future<void> _goToChat(
    ApplicantModel applicant,
    JobApplicantGroup group, {
    bool retried = false,
  }) async {
    try {
      // 서버가 /api/chat/get-room에 참여자 검증을 건다 — 맨몸 http.get이면 401이다
      final res = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/chat/get-room?jobId=${group.jobId}&workerId=${applicant.workerId}',
        ),
      );
      if (!mounted) return;

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final roomId = data['chatRoomId'];
        if (roomId == null) throw Exception('채팅방 ID 없음');

        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (_) => ChatRoomScreen(
                  chatRoomId:
                      roomId is int ? roomId : int.parse(roomId.toString()),
                  jobInfo: {
                    'id': group.jobId,
                    'job_id': group.jobId,
                    'title': group.jobTitle,
                    'location_city': group.locationCity,
                    'worker_id': applicant.workerId,
                    'user_name': applicant.workerName,
                    'user_thumbnail_url': applicant.profileImageUrl,
                    'client_thumbnail_url': null,
                    'client_company_name': null,
                  },
                ),
          ),
        ).then((_) => _fetch());
      } else if (res.statusCode == 404 && !retried) {
        // 지원은 했는데 방이 없는 건(구버전 지원 경로, 90일 598건 중 5건) — 예전엔 '아직 채팅방이 없어요'에서 막혔다
        final created = await AuthenticatedHttpClient.postJson(
          Uri.parse('$baseUrl/api/chat/start'),
          body: {'workerId': applicant.workerId, 'jobId': group.jobId},
        );
        if (!mounted) return;
        if (created.statusCode != 200 && created.statusCode != 201) throw Exception('채팅방 생성 실패');
        await _goToChat(applicant, group, retried: true);
      } else {
        throw Exception('채팅방 조회 실패');
      }
    } catch (e) {
      if (!mounted) return;
      debugPrint('지원자 관리 오류: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(Msg.server)));
    }
  }

  Set<int> _selectedSet(int jobId) =>
      _selectedByJob.putIfAbsent(jobId, () => <int>{});

  bool _isSelected(JobApplicantGroup group, ApplicantModel applicant) =>
      _selectedSet(group.jobId).contains(applicant.workerId);

  void _toggleApplicant(JobApplicantGroup group, ApplicantModel applicant) {
    setState(() {
      final selected = _selectedSet(group.jobId);
      if (selected.contains(applicant.workerId)) {
        selected.remove(applicant.workerId);
      } else {
        selected.add(applicant.workerId);
      }
    });
  }

  void _redirectToOnboarding() {
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/onboarding', (_) => false);
  }

  String _formatPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11) {
      return '${digits.substring(0, 3)}-${digits.substring(3, 7)}-${digits.substring(7)}';
    }
    if (digits.length == 10) {
      return '${digits.substring(0, 3)}-${digits.substring(3, 6)}-${digits.substring(6)}';
    }
    return raw;
  }

  Future<void> _showApplicantPhone(ApplicantModel applicant) async {
    if (applicant.applicationId <= 0 ||
        _phoneLoading.contains(applicant.applicationId)) {
      return;
    }

    final agreed = await showAppSheet(
      context,
      title: '지원자 연락처 보기',
      message: '채용 연락, 일정 조율, 출근확정, 분쟁 및 노쇼 확인 목적에 한해 이용해 주세요.',
      cancelLabel: '취소',
      confirmLabel: '확인하고 보기',
    );
    if (agreed != true) return;

    setState(() => _phoneLoading.add(applicant.applicationId));
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/applicants/contact/${applicant.applicationId}'),
      ).timeout(const Duration(seconds: 10));
      if (!mounted) return;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        throw Exception(body['message']?.toString() ?? '연락처 조회 실패');
      }
      final phone = body['worker_phone']?.toString() ?? '';
      if (phone.isEmpty) throw Exception('등록된 연락처가 없습니다.');
      setState(() {
        _visiblePhones[applicant.applicationId] = _formatPhone(phone);
      });
    } on AuthSessionExpiredException {
      _redirectToOnboarding();
    } catch (e) {
      if (!mounted) return;
      debugPrint('연락처 조회 실패: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(Msg.loadFailed)));
    } finally {
      if (mounted) {
        setState(() => _phoneLoading.remove(applicant.applicationId));
      }
    }
  }

  Future<void> _copyApplicantPhone(String phone) async {
    final text = phone.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('연락처를 복사했어요.')));
  }

  Future<void> _showBulkMessageSheet(JobApplicantGroup group) async {
    final selected = _selectedSet(group.jobId).toList();
    if (selected.isEmpty || _bulkSending) return;

    final controller = TextEditingController(
      text: '안녕하세요. ${group.jobTitle} 공고 담당자입니다.\n지원해주셔서 감사합니다. 채팅 확인 부탁드려요.',
    );
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return AppSheetFrame(
          title: '선택 지원자 ${selected.length}명에게 메시지',
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.jobTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body2,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 4,
                maxLines: 7,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: '지원자에게 보낼 메시지를 입력하세요.',
                ),
              ),
            ],
          ),
          bottom: AppPrimaryButton(
            label: '메시지 발송',
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
          ),
        );
      },
    );
    controller.dispose();
    if (message == null || message.trim().isEmpty) return;
    await _sendBulkMessage(group, selected, message.trim());
  }

  Future<void> _sendBulkMessage(
    JobApplicantGroup group,
    List<int> workerIds,
    String message,
  ) async {
    if (_bulkSending) return;
    setState(() => _bulkSending = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId') ?? 0;
      final res = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/applicants/bulk-message'),
        body: {
          'jobId': group.jobId,
          'clientId': clientId,
          'workerIds': workerIds,
          'message': message,
        },
      ).timeout(const Duration(seconds: 12));
      if (!mounted) return;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 409) {
        // 고른 사람 모두 대화가 끝났거나 막힌 방 — 서버 문구를 그대로
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(body['message']?.toString() ?? Msg.messageSendFailed),
          ),
        );
        return;
      }
      if (res.statusCode != 200) {
        throw Exception(body['message']?.toString() ?? '발송 실패');
      }
      setState(() {
        _selectedSet(group.jobId).clear();
        _selectingJob = null;
      });
      final skipped = (body['skipped'] as num?)?.toInt() ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${body['sent'] ?? workerIds.length}명에게 메시지를 보냈어요.'
            '${skipped > 0 ? ' 대화가 끝난 $skipped명은 빠졌어요.' : ''}',
          ),
        ),
      );
      await _fetch();
    } on AuthSessionExpiredException {
      _redirectToOnboarding();
    } catch (e) {
      if (!mounted) return;
      debugPrint('메시지 발송 실패: $e');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(Msg.messageSendFailed)));
    } finally {
      if (mounted) setState(() => _bulkSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _selectingJob != null;
    final selectedCount = selecting ? _selectedSet(_selectingJob!).length : 0;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AlbailjuAppBar(
        title: '지원자',
        brand: true,
        actions: [
          AlbailjuPostJobCta(
            label: '공고',
            onPressed: () => Navigator.pushNamed(context, '/post_job'),
          ),
          IconButton(
            tooltip: '새로고침',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetch,
          ),
        ],
      ),
      body:
          _loading
              ? const AppSkeletonList(avatar: true)
              : _error != null
              ? _buildError()
              : _groups.isEmpty
              ? _buildEmpty()
              : _view == 'people'
              ? RefreshIndicator(onRefresh: _fetch, child: _buildPeopleView())
              : RefreshIndicator(
                onRefresh: _fetch,
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: [
                          TextButton.icon(
                            onPressed: () => setState(() {
                              _view = 'people';
                              _selectingJob = null;
                            }),
                            icon: const Icon(Icons.arrow_back_rounded, size: 18),
                            label: const Text('사람별로 보기'),
                            style: TextButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                          ),
                          ),
                          _buildSummaryRow(),
                          const SizedBox(height: 12),
                          ..._pagedGroups.map(_buildJobCard),
                        ],
                      ),
                    ),
                    if (_totalPages > 1 && !selecting) _buildPagination(),
                  ],
                ),
              ),
      // 여러 명 선택 중일 때만 — 평소엔 행마다 체크박스·'메시지' 칩이 떠 있던 것(늘 비활성이라 버튼처럼 안 보였다)
      bottomNavigationBar:
          selecting
              ? AppBottomBar(
                child: AppPrimaryButton(
                  label: selectedCount > 0 ? '$selectedCount명에게 메시지 보내기' : '메시지 보낼 사람을 골라 주세요',
                  loading: _bulkSending,
                  onPressed:
                      selectedCount > 0
                          ? () => _showBulkMessageSheet(
                        _groups.firstWhere((g) => g.jobId == _selectingJob),
                      )
                          : null,
                ),
              )
              : null,
    );
  }

  // ─── 사람별 보기 (기본) ─────────────────────────────────────────
  // 홈 = 공고(공개·노출·숫자), 지원자 탭 = 사람(답장 → 확정 → 출근). 모든 공고의 지원자를 한 줄로, 할 일 순서로
  List<(ApplicantModel, JobApplicantGroup)> get _people => [
    for (final g in _groups)
      for (final a in g.applicants)
        if (!a.isCanceled) (a, g),
  ];

  static DateTime? _ymd(String? s) {
    final d = DateTime.tryParse((s ?? '').trim());
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  Widget _buildPeopleView() {
    final all = _people;
    final today = DateTime(
      DateTime.now().year, DateTime.now().month, DateTime.now().day,
    );
    final reply = all.where((p) => p.$1.needsReply).toList()
      ..sort((x, y) => y.$1.appliedAt.compareTo(x.$1.appliedAt));
    final toConfirm = all
        .where(
              (p) => !p.$1.needsReply && p.$1.stage == 'pending' && p.$2.jobStatus == 'active',
            )
        .toList()
      ..sort(
            (x, y) => y.$1.safeActivityScore.compareTo(x.$1.safeActivityScore),
          );
    // 제안 보낸 사람은 알바생 차례 — '쓸지 정해 주세요'(사장님 할 일)에서 빼고 따로(12-07 대표 지원자 탭 확인)
    final waiting = all
        .where((p) => !p.$1.needsReply && p.$1.stage == 'proposed' && p.$2.jobStatus == 'active')
        .toList();
    final scheduled = all.where((p) => p.$1.stage == 'confirmed').toList();
    final done = all
        .where((p) => p.$1.stage == 'completed' || p.$1.stage == 'no_show')
        .toList();
    // 오늘·내일 출근 — 확정된 사람 중 공고 근무일이 오늘이나 내일
    final soon = scheduled.where((p) {
      final d = _ymd(p.$2.startDate);
      return d != null && !d.isBefore(today) && d.difference(today).inDays <= 1;
    }).toList();

    Widget chip(String key, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _peopleTab == key,
        showCheckmark: false,
        onSelected: (_) => setState(() => _peopleTab = key),
        labelStyle: AppTextStyles.body2.copyWith(
          fontSize: AppFontSize.button,
          fontWeight: FontWeight.w600,
          color: _peopleTab == key ? Colors.white : AppColors.textPrimary,
        ),
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.bgCard,
        side: BorderSide(
          color: _peopleTab == key ? AppColors.primary : AppColors.border,
        ),
        shape: const StadiumBorder(),
      ),
    );

    Widget section(
      String title, List<(ApplicantModel, JobApplicantGroup)> list, {
      bool accent = false,
    }) {
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Text.rich(
              TextSpan(
                children: [
                TextSpan(text: '$title '),
                TextSpan(
                    text: '${list.length}', style: const TextStyle(color: AppColors.primary),
                  ),
                ],
              ),
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bgCard, borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (a, g)) in list.indexed) ...[
                  // 어느 공고 지원자인지 — 사람 줄 위 작은 꼬리표
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.xs),
                        ),
                        child: Text(
                          g.jobTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body2.copyWith(
                            fontSize: AppFontSize.meta,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _buildApplicantRow(a, g, isLast: i == list.length - 1),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final body = switch (_peopleTab) {
      'scheduled' => [section('확정', scheduled)],
      'done' => [section('함께 일한 사람', done)],
      _ => [section('답장해 주세요', reply), section('쓸지 정해 주세요', toConfirm), section('알바생 답 기다리는 중', waiting)],
    };
    final empty = switch (_peopleTab) {
      'scheduled' => scheduled.isEmpty,
      'done' => done.isEmpty,
      _ => reply.isEmpty && toConfirm.isEmpty && waiting.isEmpty,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Clip.none — 옆으로 밀린 칩이 여백(16) 선에서 파란 조각으로 잘리지 않고 화면 끝까지 흐른다(12-06 갤럭시)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              chip('todo', '할 일 ${reply.length + toConfirm.length}'),
              chip('scheduled', '확정 ${scheduled.length}'),
              chip('done', '함께 일한 사람'),
              ActionChip(
                label: const Text('공고별로'),
                onPressed: () => setState(() => _view = 'jobs'),
                labelStyle: AppTextStyles.body2.copyWith(
                  fontSize: AppFontSize.button, color: AppColors.textSecondary,
                ),
                backgroundColor: AppColors.bgCard,
                side: const BorderSide(color: AppColors.border),
                shape: const StadiumBorder(),
              ),
            ],
          ),
        ),
        // 아리 시범 가게: 공고별 지원자 카드(지원 순서·확인된 사실만)
        if (_ariPilot && _peopleTab == 'todo') ..._ariCardLinks(),
        // 확정된 사람이 없으면 숨긴다 (사장님들이 출근 확정을 잘 안 눌러 대부분 비어 있다)
        if (_peopleTab == 'todo' && soon.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            decoration: BoxDecoration(
              color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '오늘·내일 근무', style: AppTextStyles.body2.copyWith(
                    fontWeight: FontWeight.w700, color: AppColors.primaryDark,
                  ),
                ),
                for (final (a, g) in soon)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${a.workerName} · ${g.jobTitle}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body1.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      [
                        _ymd(g.startDate) == today ? '오늘' : '내일',
                        if ((g.startTime ?? '').isNotEmpty) g.startTime!,
                        if (a.workStatus == 'checked_in') '· 출근함',
                      ].join(' '),
                      style: AppTextStyles.body2,
                    ),
                    trailing: TextButton(
                      onPressed: () => _goToChat(a, g), child: const Text('채팅'),
                    ),
                  ),
              ],
            ),
          ),
        // 아리 지원자 줄은 '할 일'(답장·쓸지 정하기)에 든 사람만 세서 '할 일 0'과 엇갈리지 않는다(12-06 대표)
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              switch (_peopleTab) {
                'scheduled' => '출근 확정한 사람이 아직 없어요',
                'done' => '함께 일한 사람이 아직 없어요',
                _ => '지금 할 일이 없어요. 새 지원이 오면 알려 드릴게요',
              },
              textAlign: TextAlign.center,
              style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button),
            ),
          )
        else
          ...body,
        const SizedBox(height: 20),
        // '홈에서 봐요'라고만 하고 갈 길이 없었다 → 바로가기(12-05 디자인 점수)
        if (widget.onGoHome != null)
          // 맨 아래 다른 화면 길 — 파랑은 지원자에게 할 행동 몫이라 회색 글자
          Center(
            child: TextButton(
              onPressed: widget.onGoHome,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              child: const Text('공고별 지원·조회 숫자 보기 ›'),
            ),
          )
        else
          Text(
            '공고별 지원·조회 숫자는 홈에서 봐요', textAlign: TextAlign.center, style: AppTextStyles.body2,
          ),
      ],
    );
  }

  List<Widget> _ariCardLinks() {
    // 아직 정할 사람만(확정·끝난 사람 빼고, 진행 중 공고) — 위 '할 일 N'의 '쓸지 정해 주세요'와 같은 기준
    int undecided(JobApplicantGroup g) =>
        g.jobStatus != 'active' ? 0 : g.activeApplicants
              .where((a) => a.stage == 'pending' || a.stage == 'proposed')
              .length;
    final groups = _groups.where((g) => undecided(g) > 0).toList();
    if (groups.isEmpty) return const [];
    return [
      Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        decoration: BoxDecoration(
          color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '아리가 정리한 지원자', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final g in groups)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  g.jobTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1,
                ),
                subtitle: Text(
                  '지원자 ${undecided(g)}명', style: AppTextStyles.body2,
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded, color: AppColors.textTertiary,
                ),
                onTap: () => _openAriCards(g),
              ),
          ],
        ),
      ),
    ];
  }

  // ─── 필터·정렬 ─────────────────────────────────────────────────
  // 요약 숫자 한 줄이던 것 → 누를 수 있는 상태 칩. '답장할 차례'가 사장님이 제일 먼저 볼 것
  Widget _buildSummaryRow() {
    final all = [
      for (final g in _groups) ...g.applicants.where((a) => !a.isCanceled),
    ];
    int count(bool Function(ApplicantModel) f) => all.where(f).length;
    final chips = <(String, String, int)>[
      ('all', '전체', all.length),
      ('reply', '답장할 차례', count((a) => a.needsReply)),
      (
        'pending', '채용 전', count((a) => a.stage == 'pending' || a.stage == 'proposed'),
      ),
      ('confirmed', '출근 확정', count((a) => a.stage == 'confirmed')),
      (
        'completed', '끝남', count((a) => a.stage == 'completed' || a.stage == 'no_show'),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (key, label, n) in chips)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('$label $n'),
                    selected: _filter == key,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _filter = key;
                      _currentPage = 1;
                    }),
                    labelStyle: AppTextStyles.body2.copyWith(
                      fontWeight: FontWeight.w600,
                      color: _filter == key ? Colors.white : AppColors.textPrimary,
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.bgCard,
                    side: BorderSide(
                      color: _filter == key ? AppColors.primary : AppColors.border,
                    ),
                    shape: const StadiumBorder(),
                  ),
                ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() => _sortByScore = !_sortByScore),
            icon: const Icon(Icons.swap_vert_rounded, size: 18),
            label: Text(_sortByScore ? '신뢰도 높은 순' : '답장할 차례 먼저'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  // ─── 공고 카드 ───────────────────────────────────────────────────

  Widget _buildJobCard(JobApplicantGroup group) {
    final isExpanded = _expanded[group.jobId] ?? false;
    final visible = _visibleApplicants(group);
    final hasMore = visible.length > _applicantsPreview;
    final showList = isExpanded ? visible : visible.take(_applicantsPreview).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildJobCardHeader(group),
          if (group.applicants.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('아직 지원자가 없어요', style: AppTextStyles.body2),
                  ),
                  // 일주 매니저: 전에 함께 일한 알바생을 이 공고로 다시 부른다
                  TextButton(
                    onPressed: () => Navigator.pushNamed(
                      context, '/regulars', arguments: group.jobId,
                    ),
                    child: const Text('단골 다시 부르기'),
                  ),
                ],
              ),
            )
          else ...[
            for (final (i, a) in showList.indexed)
              _buildApplicantRow(
                a, group, isLast: i == showList.length - 1 && !hasMore,
              ),
            if (hasMore)
              InkWell(
                onTap: () => setState(() => _expanded[group.jobId] = !isExpanded),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadius.lg),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: Text(
                      isExpanded ? '접기' : '${visible.length - _applicantsPreview}명 더보기',
                      style: AppTextStyles.body2.copyWith(
                        color: AppColors.textPrimary, fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildJobCardHeader(JobApplicantGroup group) {
    final closed = group.jobStatus != 'active';
    final selectingThis = _selectingJob == group.jobId;
    final start = group.startDate != null && group.startDate!.length >= 10
        ? DateTime.tryParse(group.startDate!.substring(0, 10))
        : null;
    final meta = [
      if (group.locationCity?.isNotEmpty ?? false) group.locationCity!,
      if (formatWorkDays(start, null, null) case final d?) d,
      '${group.activeApplicants.length}명 지원',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (closed) ...[
                      const JobSignalBadge(label: '마감'), const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        group.jobTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body1.copyWith(
                          fontWeight: FontWeight.w700,
                          color: closed ? AppColors.textSecondary : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(meta, style: AppTextStyles.body2),
              ],
            ),
          ),
          // 2명 이상일 때만 — 한 명이면 그냥 채팅하면 된다
          if (group.activeApplicants.length >= 2)
            TextButton(
              onPressed: () => setState(() {
                if (selectingThis) {
                  _selectingJob = null;
                  _selectedByJob.clear();
                } else {
                  _selectedByJob.clear();
                  _selectingJob = group.jobId;
                }
              }),
              child: Text(selectingThis ? '선택 취소' : '여러 명에게 메시지'),
            ),
        ],
      ),
    );
  }

  // ─── 지원자 행 ───────────────────────────────────────────────────

  /// 취소한 지원자. 목록에서 지우지 않고 회색으로 남긴다 — 조용히 사라지면
  /// 사장님은 지원자가 왔다 간 사실 자체를 모른다(채팅방만 남아 더 헷갈린다).
  /// 선택·연락처·채팅 액션은 전부 뺀다. 더 이상 진행할 게 없는 상대다.
  Widget _buildCanceledApplicantRow(ApplicantModel applicant) {
    final when = applicant.canceledAt;
    final subtitle = [
      if (applicant.age > 0) '${applicant.age}세',
      if (applicant.genderLabel.isNotEmpty) applicant.genderLabel,
      when != null ? '${_timeAgo(when)} 취소' : '지원 취소',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Opacity(opacity: 0.45, child: _buildAvatar(applicant)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  applicant.workerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body1.copyWith(
                    fontWeight: FontWeight.w600, color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTextStyles.body2),
              ],
            ),
          ),
          const JobSignalBadge(label: '지원 취소'),
        ],
      ),
    );
  }

  Widget _buildApplicantRow(
    ApplicantModel applicant,
    JobApplicantGroup group, {
    required bool isLast,
  }) {
    if (applicant.isCanceled) return _buildCanceledApplicantRow(applicant);
    final selecting = _selectingJob == group.jobId;
    final selected = _isSelected(group, applicant);
    final visiblePhone = _visiblePhones[applicant.applicationId];
    final phoneLoading = _phoneLoading.contains(applicant.applicationId);
    final meta = [
      if (applicant.age > 0) '${applicant.age}세',
      if (applicant.genderLabel.isNotEmpty) applicant.genderLabel,
      '${_timeAgo(applicant.appliedAt)} 지원',
      if (applicant.applyChannel == 'phone') '전화로 지원',
    ].join(' · ');
    // 상태 배지는 진행된 단계만. '처리 필요'는 거의 모든 행에 붙어 정보가 없었다(Everyone-Has-It)
    final status = switch (applicant.stage) {
      'completed' => const JobSignalBadge(
        label: '근무 완료', signal: JobSignal.trust,
      ),
      'confirmed' => const JobSignalBadge(
        label: '출근 확정', signal: JobSignal.trust,
      ),
      'proposed' => const JobSignalBadge(label: '제안 보냄'),
      'no_show' => const JobSignalBadge(label: '노쇼'),
      _ => null,
    };
    final canPropose = group.jobStatus == 'active' && applicant.stage == 'pending';
    // AI 응대 요약 한 줄 — 나이 확인 문구는 서버 요약 앞에 이미 붙어 온다. 뱃지 색은 늘리지 않는다(Two-Signal)
    final aiSummary = (applicant.aiSummary ?? '').trim();
    final aiLine = switch (applicant.aiStatus) {
      'complete' => ('AI 확인 끝', aiSummary),
      'asking' => ('AI 확인 중', aiSummary),
      'declined_minor' => ('AI가 미성년 안내함', ''),
      null => null,
      _ => aiSummary.isEmpty ? null : ('AI 요약', aiSummary),
    };

    return InkWell(
      // 선택 중이면 행 전체가 체크, 아니면 프로필(채팅 전 지원자 확인)
      onTap: selecting ? () => _toggleApplicant(group, applicant) : () => _goToWorkerProfile(applicant, group),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  size: 24,
                  color: selected ? AppColors.primary : AppColors.textDisabled,
                ),
              ),
              const SizedBox(width: 10),
            ],
            _buildAvatar(applicant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          applicant.workerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body1.copyWith(
                            fontWeight: FontWeight.w700, color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (status != null) ...[const SizedBox(width: 4), status],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(meta, style: AppTextStyles.body2),
                  if (!selecting) ...[
                    ApplicantActions(
                      onPropose: canPropose ? () {
                        ClientTrackingService.instance.track(
                                'work_promise_nudge_tap', properties: {'surface': 'applicant_row'},
                              );
                        _proposeFromRow(applicant, group);
                      } : null,
                      chatLabel: applicant.unreadCount > 0 ? '답장 ${applicant.unreadCount}' : '채팅',
                      onChat: () => _goToChat(applicant, group),
                    ),
                    ExpansionTile(
                      key: PageStorageKey(applicant.applicationId),
                      title: const Text('지원자 정보', style: AppTextStyles.body2),
                      tilePadding: EdgeInsets.zero, dense: true,
                      expandedAlignment: Alignment.centerLeft,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppGradeBadge(score: applicant.safeActivityScore),
                        if (aiLine != null) ...[
                          const SizedBox(height: 6),
                          Text.rich(
                            TextSpan(
                              style: AppTextStyles.body2,
                              children: [
                                TextSpan(
                                  text: aiLine.$1, style: const TextStyle(
                                    color: AppColors.textPrimary, fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (aiLine.$2.isNotEmpty) TextSpan(text: ' · ${aiLine.$2}'),
                              ],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (applicant.workerPhoneMasked.isNotEmpty || visiblePhone != null)
                          // 번호는 글자 한 줄 + 오른쪽 글자 링크. 회색 상자에 테두리까지 있던 것을 걷어냈다
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap:
                                phoneLoading
                                    ? null
                                    : visiblePhone != null
                                    ? () => _copyApplicantPhone(visiblePhone)
                                    : () => _showApplicantPhone(applicant),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text.rich(
                                TextSpan(
                                  style: AppTextStyles.body2,
                                  children: [
                                    TextSpan(
                                      text: visiblePhone ?? applicant.workerPhoneMasked,
                                    ),
                                    const TextSpan(text: '  '),
                                    TextSpan(
                                      text: phoneLoading ? '확인 중' : visiblePhone != null ? '복사' : '번호 보기',
                                      style: const TextStyle(
                                        color: AppColors.primary, fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── 페이지네이션 ────────────────────────────────────────────────

  Widget _buildPagination() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _pageArrowBtn(
            icon: Icons.chevron_left_rounded,
            onTap:
                _currentPage > 1 ? () => setState(() => _currentPage--) : null,
          ),
          const SizedBox(width: 8),
          ...List.generate(_totalPages, (i) {
            final page = i + 1;
            final isSelected = page == _currentPage;
            return GestureDetector(
              onTap: () => setState(() => _currentPage = page),
              child: Container(
                width: 36,
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.textDisabled,
                  ),
                ),
                child: Center(
                  child: Text(
                    '$page',
                    style: TextStyle(
                      fontSize: AppFontSize.button,
                      fontWeight: FontWeight.w600,
                      color:
                          isSelected ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(width: 8),
          _pageArrowBtn(
            icon: Icons.chevron_right_rounded,
            onTap:
                _currentPage < _totalPages
                    ? () => setState(() => _currentPage++)
                    : null,
          ),
        ],
      ),
    );
  }

  Widget _pageArrowBtn({required IconData icon, VoidCallback? onTap}) {
    final active = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: AppColors.textDisabled),
        ),
        child: Icon(
          icon,
          size: 20,
          color: active ? AppColors.textSecondary : AppColors.textDisabled,
        ),
      ),
    );
  }

  // ─── 헬퍼 ────────────────────────────────────────────────────────

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return '방금 전';
    if (diff.inMinutes < 60) return '${diff.inMinutes}분 전';
    if (diff.inHours < 24) return '${diff.inHours}시간 전';
    if (diff.inDays < 7) return '${diff.inDays}일 전';
    return '${dt.month}/${dt.day}';
  }

  Widget _buildAvatar(ApplicantModel applicant) {
    // 사진 없는 아바타: 사람마다 다른 파스텔 4색(라벤더 포함) → 중립 한 색 (2026-10)
    final colors = [
      [AppColors.bgMuted, AppColors.textSecondary],
    ];
    final c = colors[applicant.workerId % colors.length];

    if (applicant.profileImageUrl != null &&
        applicant.profileImageUrl!.isNotEmpty) {
      return CircleAvatar(
        radius: 20,
        backgroundImage: NetworkImage(applicant.profileImageUrl!),
        onBackgroundImageError: (_, __) {},
      );
    }
    return CircleAvatar(
      radius: 20,
      backgroundColor: c[0],
      child: Text(
        applicant.workerName.isNotEmpty ? applicant.workerName[0] : '?',
        style: TextStyle(
          fontSize: AppFontSize.button,
          fontWeight: FontWeight.w600,
          color: c[1],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return AppEmptyState(
      icon: Icons.people_alt_outlined,
      title: '아직 지원자가 없어요',
      message: '공고를 올리면 알바생들이 지원할 거예요.',
      actionLabel: '새로고침',
      onAction: _fetch,
      secondaryAction: true,
    );
  }

  Widget _buildError() {
    return AppEmptyState(
      icon: Icons.error_outline_rounded,
      title: '불러오지 못했어요',
      message: _error ?? '알 수 없는 오류',
      actionLabel: '다시 시도',
      onAction: _fetch,
    );
  }
}

class ApplicantActions extends StatelessWidget {
  final VoidCallback? onPropose;
  final VoidCallback onChat;
  final String chatLabel;
  const ApplicantActions({
    super.key, this.onPropose, required this.onChat, required this.chatLabel,
  });

  @override
  // 카드 안 버튼은 높이 40 — 주 행동은 파랑 채움, 채팅은 회색 채움. 파란 글자 버튼이 흩어져 있던 것(12-06 갤럭시)
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (onPropose != null)
          FilledButton(
            style: appSmallButton, onPressed: onPropose, child: const Text('채용 제안하기'),
          ),
        OutlinedButton(
          style: appSmallButton, onPressed: onChat, child: Text(chatLabel),
        ),
      ],
    ),
  );
}
