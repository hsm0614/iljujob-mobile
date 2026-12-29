// lib/presentation/screens/applicant_management_screen.dart
import 'client_home_screen.dart';
import 'package:iljujob/utils/work_days.dart';
import 'package:iljujob/data/services/ai_api.dart';
import 'dart:convert';
import 'dart:math' show max;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:iljujob/utils/applicant_contact.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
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
import '../../ari/ari_guide.dart';
import '../../phone_interview/phone_interview.dart';
import '../../widgets/albailju_common.dart';
import '../../../config/app_theme.dart';
import '../../../config/messages.dart';
import '../../../utils/pay_display.dart';
import '../../../utils/store_review.dart';
import '../../../data/services/work_confirmation_service.dart';
import '../worker_screen/job_insight_sheet.dart';
import '../../../data/models/job.dart';
import '../../../data/services/job_service.dart';
import 'instant_pass_flow.dart';

import '../../../data/services/ai_consent.dart';
import '../../../data/services/billing_service.dart';
import '../../../utils/publish_timing.dart';
import 'dart:io' show Platform;
import '../plan_checkout.dart';

part 'applicant_turns.dart';
part 'applicant_interview.dart';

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

  /// 날짜별 상태. null이면 서버가 주지 않았다(짐작하지 않는다)
  final List<WorkDay>? workDays;

  /// 'phone' = 공고의 [전화로 지원]으로 들어온 지원(#270)
  final String? applyChannel;
  // AI 응대(유료 공고) — asking·complete·handed_off·capped·failed·declined_minor
  final String? aiStatus;
  final String? aiSummary;
  final Map<String, dynamic>? facts;
  final DateTime? proposedAt;
  /// AI 전화 면접 칸(call_*) — PhoneInterviewLine 이 그대로 읽는다
  final Map<String, dynamic>? call;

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
    this.workDays,
    this.applyChannel,
    this.aiStatus,
    this.aiSummary,
    this.facts,
    this.proposedAt,
    this.call,
  });

  factory ApplicantModel.fromJson(Map<String, dynamic> j) {
    return ApplicantModel(
      applicationId: j['application_id'] ?? 0,
      appliedAt:
          DateTime.tryParse(j['applied_at'] ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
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
      lastSentAt:
          j['last_sent_at'] != null
              ? DateTime.tryParse('${j['last_sent_at']}')
              : null,
      lastSenderType: j['last_sender_type']?.toString(),
      workStatus: j['work_status']?.toString(),
      workDays: parseWorkDays(j['work_days']),
      applyChannel: j['apply_channel']?.toString(),
      aiStatus: j['ai_status']?.toString(),
      aiSummary: j['ai_summary']?.toString(),
      facts: j['facts'] is Map<String, dynamic> ? j['facts'] : null,
      proposedAt: DateTime.tryParse('${j['proposed_at'] ?? ''}'),
      call: switch (j['interview']) {
        final Map i => {
            'call_reason': i['reason'], 'call_attempts': i['attempts'],
            'call_id': i['id'], 'call_status': i['status'], 'call_summary': i['line'],
            'call_match_n': (i['match'] as List?)?.firstOrNull, 'call_match_total': (i['match'] as List?)?.lastOrNull,
            'call_answers': i['answers'], 'worker_name': j['worker_name'],
            'call_scheduled_at': i['scheduledAt'], 'call_chat_at': i['chatAt'],
          },
        _ => null,
      },
    );
  }

  static const _confirmedWork = {
    'accepted',
    'scheduled',
    'day_before_confirmed',
    'day_of_confirmed',
    'checked_in',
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

  /// 여러 날을 제안해 일부만 수락한 상태 — 확정된 날과 답을 기다리는 날이 같이 있다
  bool get partlyConfirmed {
    if (workDays?.isNotEmpty != true) return stage == 'confirmed' && workStatus == 'proposed';
    final s = splitWorkDays(workDays);
    return s.hired.isNotEmpty && s.open.isNotEmpty;
  }

  /// 그날 확정도 제안도 없는 지원 — 그날 되는지는 아직 모른다(제안으로 묻는다)
  bool canOfferOn(String day) =>
      !isCanceled && workDays != null && !workDays!.any((d) => d.date == day && (d.status == 'proposed' || hiredDayStatus.contains(d.status)));

  /// 사장님이 답할 차례 — 안 읽은 게 있거나 마지막 말이 알바생
  bool get needsReply =>
      !isCanceled && (unreadCount > 0 || lastSenderType == 'worker');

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
    return switch (stage) {
      'pending' => 1,
      'proposed' => 2,
      'confirmed' => 3,
      _ => 4,
    };
  }
}

class JobApplicantGroup {
  final PostingDays? postingDays;
  final int jobId;
  final String jobTitle;
  final String? locationCity;
  final String? startDate;
  final String? endDate;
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
  /// 서버에서 판단한 자동 면접 설정 및 현재 공고의 이용 가능 여부.
  final bool phoneInterviewOn;
  final bool phoneInterviewAvailable;

  JobApplicantGroup({
    this.postingDays,
    required this.jobId,
    required this.jobTitle,
    this.locationCity,
    this.startDate,
    this.endDate,
    required this.jobStatus,
    required this.applicants,
    this.location,
    this.startTime,
    this.endTime,
    this.payType,
    this.pay,
    this.weekdays,
    this.jobType,
    this.phoneInterviewOn = false,
    this.phoneInterviewAvailable = false,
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
      postingDays: PostingDays.fromJson(j),
      jobId: j['job_id'] ?? 0,
      jobTitle: j['job_title'] ?? '공고 없음',
      locationCity: j['location_city'],
      startDate: j['start_date']?.toString(),
      endDate: j['end_date']?.toString(),
      jobStatus: j['job_status'] ?? '',
      applicants: list,
      location: j['location']?.toString(),
      startTime: j['start_time']?.toString(),
      endTime: j['end_time']?.toString(),
      payType: j['pay_type']?.toString(),
      pay: int.tryParse('${j['pay'] ?? ''}'.split('.').first),
      weekdays: j['weekdays']?.toString(),
      jobType: j['job_type']?.toString(),
      phoneInterviewOn: j['phone_interview_on'] == true || j['phone_interview_on'] == 1,
      phoneInterviewAvailable: j['phone_interview_available'] == true || j['phone_interview_available'] == 1,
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

/// 지원자 카드 이름 아래 사실 알약. 순서: 가능 요일 · 경력 · 일할 기간 · 보건증 · 우리 앱 근무. 없으면 아무것도 안 그린다(자리도 없음).
List<({String label, bool green})> applicantFactPills(Map<String, dynamic>? facts, {int max = 4}) {
  if (facts == null) return const [];
  String v(String k) {
    final f = facts[k];
    return f is Map ? '${f['value'] ?? ''}'.trim() : '';
  }

  final att = facts['attendance'];
  final attended = att is Map ? (att['attended'] as num?)?.toInt() ?? 0 : 0;
  final out = <({String label, bool green})>[
    for (final k in ['available', 'experience', 'period'])
      if (v(k).isNotEmpty) (label: v(k), green: false),
    if (v('health_cert').isNotEmpty) (label: v('health_cert'), green: true),
    if (attended > 0) (label: '우리 앱 $attended번 근무', green: false),
  ];
  return out.take(max).toList();
}

class ApplicantFactsLine extends StatelessWidget {
  final Map<String, dynamic>? facts;
  const ApplicantFactsLine(this.facts, {super.key});

  @override
  Widget build(BuildContext context) {
    final pills = applicantFactPills(facts);
    if (pills.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final p in pills) JobSignalBadge(label: p.label, signal: p.green ? JobSignal.trust : JobSignal.plain),
        ],
      ),
    );
  }
}
const int _applicantsPreview = 3;

// ─── 화면 ────────────────────────────────────────────────────────

/// 홈 아리 한 줄 [보기](지원자 정리됨) → 지원자 탭으로 넘기며 이 공고의 지원자 카드를 바로 연다(12-06 시험: 탭에 '할 일 0'만 보여 엇갈렸다)
final ariOpenApplicantsJob = ValueNotifier<int?>(null);

/// 홈 공고 카드 [지원자] → 이 탭을 그 공고만 골라 연다(12-14 리팩: 옛 ApplicantListScreen과 두 벌이던 것 하나로)
final openApplicantsForJob = ValueNotifier<int?>(null);

/// 홈의 '답장할 사람 보기'·'새 지원' → 이 탭을 그 보기로 연다
final openApplicantsFilter = ValueNotifier<ApplicantFilter?>(null);

/// 부족한 날('yyyy-MM-dd') → 그 공고에서 그날 제안하지 않은 지원자만
final openApplicantsForDay = ValueNotifier<String?>(null);

class ApplicantManagementScreen extends StatefulWidget {
  final VoidCallback? onGoWork;
  final ValueChanged<int>? onTurnCount;
  const ApplicantManagementScreen({super.key, this.onGoWork, this.onTurnCount});

  /// 홈과 하단 배지도 같은 목록·같은 셈법을 쓴다
  static Future<List<JobApplicantGroup>> loadGroups() => _loadApplicants();
  static Future<int> loadTurnCount() async => newApplicationCount(await _loadApplicants());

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
  bool _jobsView = false;
  int? _jobId;
  ApplicantFilter? _filter;
  ApplicantFilter? _jobFilter;
  Set<String> _folded = {}; // 접어 둔 답장(SharedPreferences applicant_folded_v1)

  Future<void> _loadFolded() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getStringList('applicant_folded_v1') ?? const [];
    if (mounted && v.isNotEmpty) setState(() => _folded = v.toSet());
  }

  Future<void> _setFolded(_Entry e, bool fold) async {
    final k = _foldKey(e);
    setState(() => fold ? _folded.add(k) : _folded.remove(k));
    final list = _folded.toList();
    final p = await SharedPreferences.getInstance();
    await p.setStringList('applicant_folded_v1', list.length > 300 ? list.sublist(list.length - 300) : list);
  }
  String? _day; // 부족한 날 하나만 보는 중
  final _proposalTimes = <int, Future<DateTime?>>{};
  int _fetchGeneration = 0;
  final Map<int, String> _visiblePhones = {};
  final Set<int> _phoneLoading = {};

  @override
  void initState() {
    super.initState();
    _loadFolded();
    ScreenAnalyticsService.instance.logScreenView(
      'client_applicant_management',
    );
    _fetch();
    ariOpenApplicantsJob.addListener(_openAriFromHome);
    openApplicantsForJob.addListener(_focusJob);
    // 홈에서 넘어올 때 이 화면은 새로 만들어진다 — 한 번 쓰고 비운다
    _filter = openApplicantsFilter.value;
    if (openApplicantsForJob.value != null) _jobFilter = _filter; // 공고를 골라 온 길이면 목록이 온 뒤에도 지킨다
    openApplicantsFilter.value = null;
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
    openApplicantsForJob.removeListener(_focusJob);
    super.dispose();
  }

  // 목록이 아직이면 _fetch 끝에서 다시 부른다. 목록에 없는 공고(지원 0명 등)면 전체로 둔다
  void _focusJob({bool loaded = false}) {
    final id = openApplicantsForJob.value;
    if (id == null || !mounted) return;
    if (!loaded && _loading) return;
    // 지원자가 없는 공고도 전체 공고 목록에 있으면 그 공고를 고른 채로 둔다
    final known = _groups.where((g) => g.jobId == id).firstOrNull ??
        _ownerJobs?.where((g) => g.jobId == id).firstOrNull;
    // 전체 공고 목록을 아직 읽는 중이면 요청을 남겨 두고, 목록이 오면 다시 부른다
    if (known == null && _ownerJobs == null && !_jobsFailed) return;
    openApplicantsForJob.value = null;
    final filter = openApplicantsFilter.value ?? _jobFilter;
    final day = openApplicantsForDay.value;
    openApplicantsForDay.value = null;
    openApplicantsFilter.value = null;
    _jobFilter = null;
    setState(() {
      _jobsView = false;
      if (known != null && !_groups.any((g) => g.jobId == id)) _groups.add(known);
      _jobId = known?.jobId;
      _day = known == null ? null : day;
      _filter = filter;
      _currentPage = 1;
    });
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
    if (!mounted) return;
    final generation = ++_fetchGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groups = await _loadApplicants();
      if (generation != _fetchGeneration) return;
      if (!mounted) return;
      setState(() {
        final selected = _selectedJob;
        if (selected != null && !groups.any((g) => g.jobId == selected.jobId)) {
          groups.add(
            JobApplicantGroup(
              jobId: selected.jobId,
              jobTitle: selected.jobTitle,
              jobStatus: selected.jobStatus,
              applicants: [],
            ),
          );
        }
        _groups = groups;
        _proposalTimes.clear();
        // 고른 공고는 지원자가 없어도 위에서 다시 넣었다 — 없을 때만(바로 위 selected가 없던 경우) 푼다
        if (!groups.any((g) => g.jobId == _jobId)) _jobId = null;
        _loading = false;
        _currentPage = 1;
        _selectedByJob.clear();
        _selectingJob = null;
      });
      _emptyJobAsked = null; // 새로고침마다 대상 공고를 다시 읽는다(실패 후 재시도 포함)
      _ownerJobs = null;
      _jobsFailed = false;
      _jobChoices().then((all) {
        if (mounted) setState(() => _ownerJobs = _jobsFailed ? null : all);
        if (mounted) _focusJob(loaded: true);
      });
      _reportCount();
      _openAriFromHome(loaded: true);
      _focusJob(loaded: true);
      if (groups.any((g) => g.applicants.any((a) => !a.isCanceled))) {
        Future.delayed(const Duration(seconds: 2), () {
          // 아리가 안내하는 중·다른 시트가 떠 있을 땐 별점 창을 안 띄운다(12-14: AI 응대 안내 시트 위에 겹쳐 뜸)
          if (mounted && !AriGuide.active && (ModalRoute.of(context)?.isCurrent ?? false)) maybeRequestStoreReview();
        });
      }
      _ariIntro();
      // #259 노출: 화면 한 번에 1회 — 근무 약속 보내기 줄이 붙은 지원자 수
      final promisable =
          groups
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
      if (!mounted || generation != _fetchGeneration) return;
      setState(() {
        _error =
            '잠시 후 다시 시도해 주세요.'; // 'Exception: 서버 오류 (500)'가 그대로 보이던 것. 제목이 이미 '불러오지 못했어요'
        _loading = false;
      });
    }
  }

  List<JobApplicantGroup> get _visibleGroups => _groups;

  int get _totalPages =>
      (_visibleGroups.length / _jobsPerPage).ceil().clamp(1, 9999);

  List<JobApplicantGroup> get _pagedGroups {
    final groups = _visibleGroups;
    final start = (_currentPage - 1) * _jobsPerPage;
    final end = (start + _jobsPerPage).clamp(0, groups.length);
    return start >= groups.length ? const [] : groups.sublist(start, end);
  }

  // 행에서 바로 [채용 제안] → 조건 확인 카드. 채팅방이 없으면 서버가 만든다(방 단위로 약속을 묶는다)
  Future<void> _proposeFromRow(
    ApplicantModel applicant,
    JobApplicantGroup group, {
    String? day,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(
                  '근무 제안을 보내요. 알바생이 수락하면 확정돼요.',
                  style: AppTextStyles.body2,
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
                  defaultDate: day ?? group.startDate,
                  defaultEndDate: day ?? group.endDate,
                  postingDays: group.postingDays,
                  takenDates: {
                    for (final d in applicant.workDays ?? const <WorkDay>[])
                      if (d.status == 'proposed') d.date: '답변 대기' else if (hiredDayStatus.contains(d.status)) d.date: '확정',
                  },
                  workerName: applicant.workerName,
                  defaultStartTime: group.startTime,
                  defaultEndTime: group.endTime,
                  weekdays: group.weekdays,
                  jobType: group.jobType,
                  onPropose: (_) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('근무 제안을 보냈어요. 알바생이 수락하면 확정돼요.'),
                      ),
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
        if (created.statusCode != 200 && created.statusCode != 201) {
          throw Exception('채팅방 생성 실패');
        }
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

  Future<void> _showApplicantPhone(ApplicantModel applicant) async {
    if (applicant.applicationId <= 0 ||
        _phoneLoading.contains(applicant.applicationId)) {
      return;
    }

    final agreed = await confirmApplicantPhone(context, applicant.workerName);
    if (!agreed || !mounted) return;

    setState(() => _phoneLoading.add(applicant.applicationId));
    try {
      final phone = await fetchApplicantPhone(applicant.applicationId);
      if (!mounted) return;
      setState(() => _visiblePhones[applicant.applicationId] = phone);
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

  Future<void> _showBulkMessageSheet(
    JobApplicantGroup group, {
    Set<int>? recipients,
  }) async {
    final selected = (recipients ?? _selectedSet(group.jobId)).toList();
    if (selected.isEmpty || _bulkSending) return;

    final initial =
        '안녕하세요. ${group.jobTitle} 공고 담당자입니다.\n지원해주셔서 감사합니다. 채팅 확인 부탁드려요.';
    var draft = initial;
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
              TextFormField(
                initialValue: initial,
                onChanged: (value) => draft = value,
                minLines: 4,
                maxLines: 7,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: '지원자에게 보낼 메시지를 입력해 주세요.',
                ),
              ),
            ],
          ),
          bottom: AppPrimaryButton(
            label: '메시지 발송',
            onPressed: () {
              final text = draft.trim();
              if (text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
          ),
        );
      },
    );
    if (!mounted || message == null || message.trim().isEmpty) return;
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
      backgroundColor: _jobsView ? AppColors.bgPage : AppColors.bgCard,
      appBar: AlbailjuAppBar(
        title: '지원자', // 채팅·마이와 같은 탭 제목(12-07 대표)
        brand: true,
        actions: [
          if (!_jobsView)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppTextLink(
                '내 공고',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (ctx) => ClientHomeScreen(api: AiApi(baseUrl), listOnly: true, onOpenApplicants: () => Navigator.pop(ctx)),
                  ),
                ).then((_) => _fetch()),
              ),
            ),
        ],
      ),
      body:
          // 다시 불러올 때(채팅 갔다 옴·제안 보냄) 목록을 비우지 않는다 — 스크롤 자리를 잃었다
          _loading && _groups.isEmpty
              ? const AppSkeletonList(avatar: true)
              : _error != null
              ? _buildError()
              : !_jobsView
              ? _peopleView()
              : RefreshIndicator(
                onRefresh: _fetch,
                child: Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: [
                          AppTextLink(
                            '지원자 모아 보기',
                            onPressed:
                                () => setState(() {
                                  _jobsView = false;
                                  _selectingJob = null;
                                }),
                            icon: Icons.arrow_back_rounded,
                            gray: true,
                          ),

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
                  label:
                      selectedCount > 0
                          ? '$selectedCount명에게 메시지 보내기'
                          : '메시지 보낼 사람을 골라 주세요',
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

  JobApplicantGroup? get _selectedJob =>
      _groups.where((g) => g.jobId == _jobId).firstOrNull;

  void _reportCount() =>
      widget.onTurnCount?.call(newApplicationCount(_groups));

  Future<List<JobApplicantGroup>> _jobChoices() async {
    final byId = {for (final g in _groups) g.jobId: g};
    var page = 1;
    _jobsFailed = false;
    try {
      while (true) {
        final response = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl/api/job/my-jobs?page=$page&limit=100'),
        ).timeout(const Duration(seconds: 10));
        if (response.statusCode != 200) throw Exception();
        final data = jsonDecode(response.body);
        for (final job in data['jobs'] as List) {
          final id = job['id'] as int;
          byId.putIfAbsent(
            id,
            () => JobApplicantGroup(
              jobId: id,
              jobTitle: job['title'] ?? '',
              jobStatus: job['status'] ?? '',
              applicants: [],
            ),
          );
        }
        if (page >= (data['pagination']?['totalPages'] ?? 1)) break;
        page++;
      }
    } catch (_) {
      _jobsFailed = true;
      if (mounted) _toast('공고 목록 일부를 불러오지 못했어요.');
    }
    return byId.values.toList();
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<T?> _sheet<T>(
    String title,
    List<Widget> Function(BuildContext) rows, {
    String? subtitle,
  }) => showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    builder:
        (ctx) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHandle(),
                AppSheetHeader(title, subtitle: subtitle),
                ...rows(ctx),
              ],
            ),
          ),
        ),
  );

  String _countText(List<JobApplicantGroup> groups) =>
      '지원 ${groups.fold<int>(0, (n, g) => n + g.activeApplicants.length)}건';

  Future<void> _pickJob() async {
    final jobs = await _jobChoices();
    if (!mounted) return;
    final selected = _selectedJob;
    final choice = await _sheet<Object>('공고 고르기', (ctx) {
      Widget item(
        String label,
        Object value, {
        String? count,
        bool checked = false,
      }) => ListTile(
        title: Text(label),
        subtitle: count == null ? null : Text(count),
        trailing:
            checked ? const Icon(Icons.check, color: AppColors.primary) : null,
        onTap: () => Navigator.pop(ctx, value),
      );
      return [
        item(
          '전체 공고',
          'all',
          count: _countText(_groups),
          checked: _jobId == null,
        ),
        for (final g in jobs)
          item(
            g.jobTitle,
            g,
            count: _countText([g]),
            checked: _jobId == g.jobId,
          ),
        if (selected != null) ...[
          if (selected.activeApplicants.isNotEmpty)
            item('이 공고 지원자에게 한 번에 메시지', 'bulk'),
          item('이 공고 조회·지원 숫자', 'insight'),
          if (_ariPilot) item('아리 정리 보기', 'ari'),
        ],
        item('공고별 보기', 'jobs'),
      ];
    }, subtitle: '고른 공고 지원자만 보여요');
    if (!mounted || choice == null) return;
    if (choice is JobApplicantGroup || choice == 'all') {
      setState(() {
        if (choice is JobApplicantGroup &&
            !_groups.any((g) => g.jobId == choice.jobId)) {
          _groups.add(choice);
        }
        _jobId = choice is JobApplicantGroup ? choice.jobId : null;
        _day = null;
        _filter = null;
      });
    } else if (choice == 'jobs') {
      setState(() => _jobsView = true);
    } else if (selected != null) {
      if (choice == 'bulk') {
        await _showBulkMessageSheet(
          selected,
          recipients: selected.activeApplicants.map((a) => a.workerId).toSet(),
        );
      } else if (choice == 'insight') {
        JobInsightSheet.show(
          context,
          jobId: selected.jobId,
          jobTitle: selected.jobTitle,
        );
      } else if (choice == 'ari') {
        _openAriCards(selected);
      }
    }
  }

  Future<void> _regulars() async {
    var job = _selectedJob;
    if (job == null) {
      final jobs = await _jobChoices();
      if (!mounted) return;
      if (jobs.isEmpty) {
        _toast('먼저 공고를 올려 주세요.');
        Navigator.pushNamed(context, '/post_job');
        return;
      }
      job =
          jobs.length == 1
              ? jobs.first
              : await _sheet<JobApplicantGroup>(
                '다시 부를 공고 고르기',
                (ctx) => [
                  for (final g in jobs)
                    ListTile(
                      title: Text(g.jobTitle),
                      onTap: () => Navigator.pop(ctx, g),
                    ),
                ],
              );
    }
    if (mounted && job != null) {
      Navigator.pushNamed(context, '/regulars', arguments: job.jobId);
    }
  }

  Future<void> _open(_Entry e) async {
    final (a, g) = e;
    final go = await _showApplication(context, e, canOffer: a.stage == 'pending' && g.jobStatus == 'active');
    if (!mounted) return;
    switch (go) {
      case 'offer':
        ClientTrackingService.instance.track('work_promise_nudge_tap', properties: {'surface': 'applicant_row'});
        await _proposeFromRow(a, g);
      case 'chat':
        await _goToChat(a, g);
      case 'profile':
        _goToWorkerProfile(a, g);
      case 'menu':
        await _menu(e);
    }
  }

  /// 열람 동의 → 번호 → 걸기·복사. 내 번호를 알바생에게 남기는 일과는 다르다
  Future<void> _phone(_Entry e) async {
    final a = e.$1;
    if (!_visiblePhones.containsKey(a.applicationId)) {
      await _showApplicantPhone(a);
    }
    final number = _visiblePhones[a.applicationId];
    if (!mounted || number == null) return;
    await _sheet<void>(
      '${a.workerName}님 전화번호',
      (ctx) => [
        // '전화 걸기'인데 복사만 됐다(12-15 검토) — 바로 걸기를 위에, 복사는 아래
        ListTile(
          leading: const Icon(Icons.call_rounded),
          title: Text('$number 전화 걸기'),
          onTap: () {
            Navigator.pop(ctx);
            launchUrl(Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'[^0-9+]'), '')));
          },
        ),
        ListTile(
          leading: const Icon(Icons.copy),
          title: const Text('번호 복사'),
          onTap: () {
            Navigator.pop(ctx);
            _copyApplicantPhone(number);
          },
        ),
      ],
    );
  }

  Future<void> _menu(_Entry e) async {
    final a = e.$1;
    final action = await _sheet<String>(
      a.workerName,
      (ctx) => [
        for (final label in [if (a.workerPhoneMasked.isNotEmpty) '전화번호 보기', if (_ariPilot) '대기로 두기', '이 공고 지원자만 보기'])
          ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, label)),
      ],
    );
    if (!mounted) return;
    if (action == '이 공고 지원자만 보기') setState(() {
        _jobId = e.$2.jobId;
        _day = null;
      });
    if (action == '전화번호 보기') await _phone(e);
    if (action == '대기로 두기') {
      try {
        await AriService.hold(e.$2.jobId, a.workerId, true);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('대기로 뒀어요. 마감 안내에서 빠져요.'),
            action: SnackBarAction(
              label: '되돌리기',
              onPressed: () async {
                try {
                  await AriService.hold(e.$2.jobId, a.workerId, false);
                } catch (_) {
                  if (mounted) _toast(Msg.server);
                }
              },
            ),
          ),
        );
      } catch (_) {
        if (mounted) _toast(Msg.server);
      }
    }
  }

  Future<DateTime?> _proposalTime(ApplicantModel a) async {
    if (a.proposedAt != null || a.chatRoomId == null) return a.proposedAt;
    return _proposalTimes.putIfAbsent(a.chatRoomId!, () async {
      final room = await WorkConfirmationService.getByRoom(a.chatRoomId!);
      final times =
          room.confirmations
              .where((w) => w.status == 'proposed')
              .map((w) => w.proposedAt)
              .nonNulls
              .toList()
            ..sort();
      return times.lastOrNull;
    });
  }

  // 빈 화면 버튼: 대상 공고를 한 번 읽어 와 pickInstantAction으로 말을 정한다
  Job? _emptyJob;
  int? _emptyJobAsked;

  List<JobApplicantGroup>? _ownerJobs; // null = 아직 모름(읽는 중·실패)
  bool _jobsFailed = false; // 내 공고 전체(지원자 0명 공고 포함)

  int? _emptyRank; // 대상 공고의 근처 순위(홈과 같은 노출 API). 모르면 null → 맨 위로 올리기 버튼 없음

  Job? _emptyTarget() {
    // 고른 공고가 있으면 전체 공고 목록(_ownerJobs)에서 찾는다 — 없거나 목록을 아직 모르면 대상 없음(다른 공고로 바꾸지 않는다)
    final id = _jobId != null && _ownerJobs == null ? null : pickEmptyJobId(_ownerJobs ?? _groups, _jobId);
    if (id == null) return null;
    if (_emptyJobAsked != id) {
      _emptyJobAsked = id;
      _emptyJob = null;
      _emptyRank = null;
      JobService.fetchJobById('$id').then((j) async {
        final rank = await fetchJobRank(id);
        if (mounted && _emptyJobAsked == id) {
          setState(() {
            _emptyJob = j;
            _emptyRank = rank;
          });
        }
      }).catchError((_) {});
    }
    return _emptyJob?.id == '$id' ? _emptyJob : null;
  }

  InstantAction? _emptyPick() {
    final job = _emptyTarget();
    return job == null ? null : pickInstantAction(job, rank: _emptyRank);
  }

  bool? get _noJobs =>
      _groups.isNotEmpty ? false : _ownerJobs?.isEmpty;

  Future<void> _emptyAction() async {
    final job = _emptyTarget();
    if (job == null) {
      Navigator.pushNamed(context, '/post_job');
      return;
    }
    final done = await runInstantPass(context, job, source: 'applicants_empty', rank: _emptyRank);
    if (done && mounted) {
      _emptyJobAsked = null;
      _fetch();
    }
  }

  Widget _peopleView() => _ApplicationBoard(
    data: _Applications(
      _selectedJob == null ? _groups : [_selectedJob!],
      folded: _folded,
      single: _selectedJob != null,
    ),
    picked: _filter,
    day: _selectedJob == null ? null : _day,
    onDay: () => setState(() => _day = null),
    onOffer: (e) => _proposeFromRow(e.$1, e.$2, day: _day),
    onPick: (f) => setState(() => _filter = f),
    jobLabel: _selectedJob?.jobTitle ?? '전체 공고',
    onPickJob: _pickJob,
    onRefresh: _fetch,
    // 근무 칸은 시범 가게만 — 아닌데 누르면 안내만 뜨고 막혔다
    onWork: AriService.attendanceTab.value ? widget.onGoWork : null,
    onRegulars: _regulars,
    publishLabel: emptyButtonLabel(noJobs: _noJobs, action: _emptyPick()),
    emptyText: emptyBody(noJobs: _noJobs, action: _emptyPick()),
    onPublish: _emptyAction,
    showRegulars: _noJobs == false,
    onChat: (e) => _goToChat(e.$1, e.$2),
    onPhone: _phone,
    onOpen: _open,
    phoneLoading: (a) => _phoneLoading.contains(a.applicationId),
    proposalTime: _proposalTime,
    onFold: _setFolded,
  );

  // ─── 공고 카드 ───────────────────────────────────────────────────

  Widget _buildJobCard(JobApplicantGroup group) {
    final isExpanded = _expanded[group.jobId] ?? false;
    final visible = group.applicants;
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
          if (_selectingJob == null && _showInterview(group))
            ApplicantInterviewPanel(key: ValueKey(group), group: group, onRefresh: _fetch, onChat: (a) => _goToChat(a, group)),
          if (group.applicants.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('아직 지원자가 없어요', style: AppTextStyles.body2),
                  ),
                  // 일주 매니저: 전에 함께 일한 알바생을 이 공고로 다시 부른다
                  AppTextLink(
                    '단골 다시 부르기',
                    onPressed: () => Navigator.pushNamed(
                      context, '/regulars', arguments: group.jobId,
                    ),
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
      if (group.postingDays?.shortLabel ?? formatWorkDays(start, null, null) case final d?) d,
      '${group.activeApplicants.length}명 지원',
    ].join(' · ');

    final header = Padding(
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
            AppHeadPill(
              selectingThis ? '선택 취소' : '여러 명에게 메시지',
              filled: false,
              onPressed: () => setState(() {
                if (selectingThis) {
                  _selectingJob = null;
                  _selectedByJob.clear();
                } else {
                  _selectedByJob.clear();
                  _selectingJob = group.jobId;
                }
              }),
            ),
        ],
      ),
    );
    return header;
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
                  ApplicantFactsLine(applicant.facts),
                  if (PhoneInterviewLine.has(applicant.call)) PhoneInterviewLine(applicant.call!, onChanged: _fetch),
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
                                      // 확인 중엔 못 누른다 — 그동안은 회색(CTA Blue)
                                      style: TextStyle(
                                        color: phoneLoading ? AppColors.textTertiary : AppColors.primary,
                                        fontWeight: FontWeight.w600,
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
    child: Row(
      children: [
        if (onPropose != null) ...[
          Expanded(
            flex: 2,
            child: AppPrimaryButton(label: '채용 제안하기', onPressed: onPropose, height: 40),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(child: AppGrayButton(label: chatLabel, onPressed: onChat, height: 40)),
      ],
    ),
  );
}
