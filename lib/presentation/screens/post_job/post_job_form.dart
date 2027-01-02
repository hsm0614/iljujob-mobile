import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart' show InstantPassDeps, instantOfferLabel, kPassRefundLine, kPinScopeLine, runInstantPass;
import 'package:flutter/services.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/post_check_sheet.dart';
import 'package:iljujob/widget/job_share_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:kpostal/kpostal.dart';
import 'package:geocoding/geocoding.dart';
import 'package:intl/intl.dart';
import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/data/services/appsflyer_attribution_service.dart';
import 'package:iljujob/data/models/job.dart';
import 'dart:convert';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/presentation/screens/post_job/job_preview_detail_screen.dart';
import 'package:iljujob/presentation/screens/post_job/post_job_parts.dart';
import 'package:iljujob/presentation/screens/policy_detail_screen.dart';
import 'package:iljujob/presentation/screens/post_job/SelectPreviousJobScreen.dart';
import 'package:iljujob/core/suspension.dart';
import 'package:iljujob/core/suspension_guard.dart';
import '../../../data/services/ai_job_description_service.dart';
import '../../../data/services/authenticated_http_client.dart';
import 'package:iljujob/presentation/screens/client_screen/wage_report_screen.dart';
import 'package:iljujob/presentation/screens/plan_checkout.dart';
import 'package:iljujob/data/services/billing_service.dart';
import 'package:iljujob/widget/app_toss.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../../data/services/client_tracking_service.dart';
import 'post_job_controller.dart' show getCurrentLocation;
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/utils/date_ymd.dart';
import 'package:iljujob/widget/picker_sheets.dart';
import 'package:iljujob/utils/nationwide_hint.dart';
import 'package:iljujob/utils/publish_timing.dart';
import 'package:iljujob/widget/push_permission.dart' show isPushAllowed, requestPushPermission;
import 'package:iljujob/data/services/ad_request_service.dart';
import 'package:iljujob/config/job_categories.dart';
import '../../../config/messages.dart';
import 'package:uuid/uuid.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import 'package:iljujob/utils/condition_guard.dart' show minWageOn, wonText;
import '../../../widget/app_motion.dart';

const int _kMaxImages = 10;
const String _draftKey = 'post_job_draft_v1';

// 화면(#2406): 0 업종·제목 · 1 근무지 · 2 근무 일정 · 3 급여 · 4 상세 내용. 그다음이 번호 없는 '공고 확인'(공개 방법)
const int _lastStep = 4;
const _stepNames = ['공고 작성', '근무지', '근무 일정', '급여', '상세 내용', '공고 확인'];
const _heads = ['어떤 업종인가요?', '어디서 일하나요?', '언제 일하나요?', '얼마\n드리나요?', '조금 더\n알려 주세요'];
const _nextLabels = ['근무지 입력하기', '근무일 정하기', '급여 정하기', '상세 내용 입력하기', '공개 방법 선택하기'];

/// 고치기를 마치거나 그만두면 돌아갈 곳 — 상세 화면 · 공개 방법(그만두면 상세) · 공개 방법
enum _EditBack { detail, publish, sheet }

// 이벤트의 단계 이름·번호는 예전 여섯 단계 그대로 — 버전 사이 퍼널 집계가 갈라지지 않게 화면마다 옛 단계를 남긴다
const _qTitles = [
  '업종을 선택해주세요',
  '어떤 일인가요?',
  '근무지가 어디인가요?',
  '언제 일하나요?',
  '급여는 얼마인가요?',
  '공고 내용을 채워주세요',
];
const _eventSteps = [[0, 1], [2], [3], [4], [5]];
const _jobPostStepEvents = [
  'job_post_category_complete',
  'job_post_title_complete',
  'job_post_location_complete',
  'job_post_schedule_complete',
  'job_post_pay_complete',
  'job_post_description_complete',
];

// ════════════════════════════════════════════════════════
//  PostJobForm
// ════════════════════════════════════════════════════════
class PostJobForm extends StatefulWidget {
  final bool isRepost;
  final Job? existingJob;
  final Map<String, dynamic>? workSlot;
  final VoidCallback? onSubmitComplete;
  final void Function(Future<void> Function())? onDraftSaverReady;
  final InstantPassDeps instantPassDeps;
  const PostJobForm({
    super.key,
    required this.isRepost,
    required this.existingJob,
    this.workSlot,
    this.onSubmitComplete,
    this.onDraftSaverReady,
    this.instantPassDeps = const InstantPassDeps(),
  });
  @override
  State<PostJobForm> createState() => _PostJobFormState();
}

class _PostJobFormState extends State<PostJobForm>
    with TickerProviderStateMixin {
  // 예전 초안에서 고른 여러 일 — 업종을 바꾸기 전까지 공고 설명에 붙인다
  List<String> _tasks = [];
  String _placeName = ''; // 건물 이름, 없으면 동
  String get _major => _majorCat.isNotEmpty ? _majorCat : majorOfCategory(_category);
  int _q = 0;
  /// 다 쓴 뒤 한 항목을 고치는 동안, 고치기 전 내용(뒤로 가면 되돌린다)
  (Map<String, dynamic>, List<File>)? _beforeEdit;
  bool get _editing => _beforeEdit != null;
  _EditBack _editBack = _EditBack.detail;
  bool _submitted = false;
  final String _attemptId = const Uuid().v4();
  String get _flowType => widget.isRepost ? 'repost' : 'new';

  void _trackPost(String eventType, {Map<String, dynamic>? properties}) {
    ClientTrackingService.instance.track(
      eventType,
      properties: properties,
      attemptId: _attemptId,
      flowType: _flowType,
    );
  }

  String _title = '';
  String _category = '';
  String _majorCat = '';
  String _location = '', _locationCity = '';
  double _lat = 0, _lng = 0;
  // 12-14 제품 1508: 근무지 5km 안 30일 활동 알바생(GET /api/job/nearby-workers). few=10명 미만
  int? _nearby;
  bool _nearbyFew = false, _fewAsked = false;
  String _nearbyKey = '';

  // 추가 근무지. 한 공고를 여러 지역에 노출한다(예: 스타필드 고양·수원·제주).
  // 주 근무지(_location/_lat/_lng)는 여기 포함하지 않는다 — 서버도 같은 구분이다.
  final List<JobLocation> _extraLocations = [];
  static const _maxExtraLocations = 4; // 주 근무지 포함 5곳
  bool _gpsLoading = false;
  // 근무 일정(#2387). 떨어진 날과 끝나는 반복은 실제 날짜 목록(단기), '계속'과 요일 협의는 장기
  String _mode = 'dates'; // dates 날짜 선택 · repeat 매주 반복 · nego 요일 협의
  List<DateTime> _dates = [];
  DateTime? _repeatStart; // 안 고르면 오늘부터
  int? _repeatWeeks; // null 아직 안 정함 · 0 계속 · 1~12주. 기간은 대신 정하지 않는다
  bool _skipHolidays = false; // 반복 근무에서 공휴일은 쉰다
  String? _rule; // 여러 날 지원 조건: all 모든 날 · any 하루만도
  bool _startNow = true; // 장기: 바로 시작 · 시작일 협의
  bool _preparing = false; // 공개 방법을 열기 전 확인 중

  static DateTime get _today => dayOnly(kstNow());
  DateTime get _repeatFrom => _repeatStart != null && !_repeatStart!.isBefore(_today) ? _repeatStart! : _today;
  bool get _isShortTerm => _mode == 'dates' || (_mode == 'repeat' && _repeatWeeks != 0);
  String get _longTermMode => _mode == 'nego' ? '요일 협의' : '요일 지정';
  List<DateTime> get _workDates => switch (_mode) {
    'dates' => _dates,
    'repeat' => _skipHolidays ? [for (final d in _repeatDays) if (!isHoliday(d)) d] : _repeatDays,
    _ => const [],
  };
  /// 공휴일을 빼기 전 반복 날짜
  List<DateTime> get _repeatDays => repeatDates(_repeatFrom, _repeatWeeks ?? 0, _weekdays);
  DateTime? get _startDate => _workDates.firstOrNull;
  DateTime? get _endDate => _workDates.lastOrNull;
  /// 근무일 기준 최저시급. 해를 넘기면 늦은 날 값, 계속 일하는 공고는 한 달 안에 바뀌는 값까지 본다
  int get minWagePerHour => minWageOn(_isShortTerm ? _endDate : plusDays(_today, 31));
  List<String> _weekdays = [];
  String _negotiationText = '';
  TimeOfDay? _startTime, _endTime;
  // 근무시간 협의: 켜면 시각 없이 등록한다(요일 협의·급여 협의와 같은 방식).
  bool _timeNegotiable = false;
  String _payType = '시급';
  int _pay = 0;
  bool _isSameDayPay = false;
  // 전화로도 지원 받기(#270) — 알바생 [전화로 지원]은 지원 기록을 남긴 뒤 사장님 번호로 건다
  bool _allowPhoneApply = false;
  // 장기 공고 전용
  bool _isAlwaysOpen = false;
  // 전국 노출 — 숙식·셔틀 제공 공고에만 뜬다. 켜면 거리 필터를 넘어 노출된다.
  bool _isNationwide = false;
  final _requiredCertsCtrl = TextEditingController();
  final _welfareCtrl = TextEditingController();
  // 선택 항목 (2026-11, 급구 시안) — 서버 jobs.location_detail·headcount·break_minutes
  final _locDetailCtrl = TextEditingController();
  int _headcount = 1;
  /// 단기 여러 날 — 날마다 같은 인원을 뽑는다는 뜻이 분명한 새 공고(#2265)
  bool get _perDay => _workDates.length > 1;
  bool _photoDrafting = false; // 사진으로 채우는 중
  int? _breakMinutes; // null = 안 정함
  String _description = '';
  bool _externalApplyEnabled = false;
  // AI 지원자 응대 — 공고 정보가 충분할 때만(서버 lib/aiReply.js readiness와 같은 기준).
  // 외부 AI에 이미 동의한 사장님은 켜 둔 채로 연다(12-15 대표), 나머지는 꺼짐
  Map<String, dynamic> _aiReply = {'enabled': false, 'checks': ['date'], 'custom': '', 'adultOnly': false};
  bool? _aiChoice; // 사장님이 직접 켜거나 끈 값(임시 저장에도 남긴다). null이면 아직 안 고름 — 동의 조회가 잠깐 실패해도 이 값은 그대로
  /// 지금 고른 공개 방법으로 쓸 수 있는지 — 공개 방법 시트가 채운다. 아니면 켜짐으로 보이지도, 보내지도 않는다
  final _aiUsable = ValueNotifier(false);
  bool get _aiSending =>
      _aiReply['enabled'] == true && _aiMissing.isEmpty && !_externalApplyEnabled && _aiUsable.value && AiConsent.agreedNow;
  /// 전화면접 우선 — 사장님이 직접 켜거나 끈 값. null이면 이용량이 있을 때만 켠다
  final _callChoice = ValueNotifier<bool?>(null);
  /// 공개 방법 화면에 '전화면접 우선'으로 보이는 그대로 보낸다. 채팅 질문은 늘 같이 켜 둔다(전화를 원하지 않는 분)
  final _callOn = ValueNotifier(false);
  /// 급여 협의를 공개 방법 전에 확인한 값 — 급여를 바꾸면 다시 묻는다
  String? _payNumberAckFor;


  final List<File> _images = [];
  /// 지난 공고에 있던 사진 수 — 새 공고로는 넘어오지 않는다(서버는 올린 파일만 받는다). 전에는 그림만 보이고 빠진 채 올라갔다
  int _pastPhotos = 0;

  final _payCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _negoCtrl = TextEditingController();
  final _externalApplyUrlCtrl = TextEditingController();

  String companyName = '', managerName = '', managerPhone = '';
  int? _profileOwner;
  String? _postingCompany;
  DateTime? publishAt;
  bool _isAIGenerating = false, _isSubmitting = false;
  bool _suspLoaded = false;
  // AI 할당량: -1=무제한(pro), 0=소진, N=잔여
  String? _subscriptionPlan;
  int _aiQuotaRemaining = 0;
  bool _aiQuotaLoaded = false;
  // 1단계 '최근에 올린 공고' (서버 원본 — _fillFromJob이 원본 키를 읽는다). 다시 올리기·수정이 아닐 때만
  List<Map<String, dynamic>> _recentJobs = [];
  /// 지난번에 최근 공고가 있던 사람 — 불러오는 동안 자리를 잡아 둔다(누르려는 순간 아래로 밀리지 않게)
  bool _recentWait = false;
  static const _hadRecentKey = 'post_job_had_recent';
  /// '지난 공고'·'전단 사진' — 어디서 불러왔는지 그 자리에서 말한다
  String? _filledFrom;
  // 급여 단위 의심을 사장님이 '맞아요'로 확인한 값 ('일급:3000000'). 금액·단위가 바뀌면 다시 묻는다
  String? _payUnitAckFor;
  String? get _payUnitMsg => isNegotiablePayType(_payType) ? null : payUnitSuspect(_payType, _pay);
  bool get _payUnitOk => _payUnitMsg == null || _payUnitAckFor == '$_payType:$_pay'; // 조회 전엔 0이 '다 씀'이 아니라 '모름'
  String _aiQuotaResetText = '';
  String? _payWarning;
  SuspensionState? _suspension;
  Timer? _draftSaveTimer;

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fadeAnim;
  final ScrollController _contentScrollCtrl = ScrollController();

  /// 이 화면에서 아직 정하지 않은 것. null이면 다음으로 갈 수 있다. 버튼 위 한 줄로 그대로 보인다
  String? _reason(int step) {
    switch (step) {
      case 0:
        if (_category.isEmpty) return '업종을 골라 주세요';
        return _title.trim().isEmpty ? '공고 제목에 어떤 일인지 적어 주세요' : null;
      case 1:
        return _location.isEmpty ? '근무지를 선택해 주세요' : null;
      case 2:
        if (_mode == 'repeat' && _weekdays.isEmpty) return '요일을 골라 주세요';
        if (_mode == 'repeat' && _repeatWeeks == null) return '반복 기간을 직접 정해 주세요';
        if (_mode == 'repeat' && _isShortTerm && _workDates.isEmpty) return '근무일이 없어요. 요일이나 기간을 바꿔 주세요.';
        if (_isShortTerm && _workDates.isEmpty) return '일할 날짜를 골라 주세요';
        if (_perDay && _rule != 'any' && _rule != 'all') return '하루만 지원해도 되는지 선택해 주세요';
        if (!_timeNegotiable && _startTime != null && _startTime == _endTime) {
          return '출근과 퇴근 시간을 다르게 입력해 주세요';
        }
        if (!_timeNegotiable && (_startTime == null || _endTime == null)) {
          return '출근·퇴근을 모두 입력하거나 협의를 선택해 주세요';
        }
        return _alreadyOver ? '이미 지난 시간이 있어요. 날짜나 시간을 바꿔 주세요.' : null;
      case 3:
        if (isNegotiablePayType(_payType)) return null;
        if (_pay <= 0) return '금액을 입력해 주세요.';
        if (_payWarning != null) return _payWarning;
        return _payUnitOk ? null : '급여 단위를 확인해 주세요';
      case 4:
        // 결제한 뒤에 막히지 않게 여기서 확인한다
        return _externalApplyEnabled && _normalizedExternalApplyUrl() == null ? '지원 받을 페이지 주소를 적어 주세요' : null;
      default:
        return null;
    }
  }

  bool get _canNext => _reason(_q) == null;

  /// 공개 방법으로 가기 전에 아직 비어 있는 첫 화면
  int? get _firstIncomplete => [0, 1, 2, 3, 4].where((s) => _reason(s) != null).firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.onDraftSaverReady?.call(_saveDraft);
    AiConsent.status(); // 게시 시트에서 AI 응대를 미리 켜 둘지(동의한 사장님만) — 시트 앞에서 기다리지 않게 미리 읽는다
    _trackPost('job_post_start');
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: AppMotion.base,
    );
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: AppMotion.out);
    _fadeCtrl.forward();
    _loadInitialData();
    _loadSuspension();
    // 구독 상태와 AI 잔여 횟수는 모두 서버 원장을 기준으로 갱신한다.
    _checkProStatus().then((_) => _loadAiQuota(silent: true));
  }

  // 공고 퍼널의 실패는 전부 여기로 모은다.
  //
  // 왜 한 이벤트에 reason 으로 나누나: 예전엔 성공 이벤트(job_post_*_complete)만
  // 남겨서, 실패는 "이벤트가 없다"는 공백으로만 존재했다. 2026-09-12 주소 단계
  // 버그도 문의가 들어오고서야 알았고, 범위 파악은 단계별 개수 차이로 추정하는
  // 수밖에 없었다. 이름을 하나로 두면 "뭐가 깨지고 있나"를 한 쿼리로 본다:
  //   SELECT properties->>'$.reason', COUNT(*) FROM client_events
  //    WHERE event_type='job_post_failed' GROUP BY 1
  void _trackFail(String reason, [Map<String, dynamic> extra = const {}]) {
    // 예외 문자열이 스택까지 물고 오면 이벤트 테이블이 지저분해진다.
    final safe = extra.map(
      (k, v) => MapEntry(
        k,
        v is String && v.length > 300 ? '${v.substring(0, 300)}…' : v,
      ),
    );
    _trackPost(
      'job_post_failed',
      properties: {'reason': reason, 'step': _eventSteps[_q].first, ...safe},
    );
  }

  @override
  void dispose() {
    if (!_submitted) {
      // 어느 단계에서 나갔는지 남긴다. 이게 없어서 8월 이탈 91건의
      // 원인을 하나도 몰랐다 (properties 가 전부 NULL 이었다).
      // ⚠️ 컨트롤러 dispose 보다 먼저 읽어야 한다 — 아래에서 dispose 된다.
      _trackPost(
        'job_post_abandon',
        properties: {
          'step': _eventSteps[_q].first,
          'step_name': _qTitles[_eventSteps[_q].first],
          'screen': _stepNames[_q],
          'has_title': _titleCtrl.text.trim().isNotEmpty,
          'has_pay': _payCtrl.text.trim().isNotEmpty,
          'is_repost': widget.isRepost,
        },
      );
    }
    _draftSaveTimer?.cancel();
    if (!_submitted) _saveDraft();
    _fadeCtrl.dispose();
    _contentScrollCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _negoCtrl.dispose();
    _externalApplyUrlCtrl.dispose();
    _payCtrl.dispose();
    _requiredCertsCtrl.dispose();
    _welfareCtrl.dispose();
    _locDetailCtrl.dispose();
    super.dispose();
  }

  // 단계 이동 중 연타 방지 — 화면 전환(fade) 도중 '다음'을 또 누르면 단계를 건너뛰거나 시트가 두 겹으로 떴다
  bool _navBusy = false;
  bool _sheetOpen = false;

  Future<void> _nextQ() async {
    if (!_canNext || _navBusy) return;
    _navBusy = true;
    try {
      await _nextQInner();
    } finally {
      _navBusy = false;
    }
  }

  Future<void> _nextQInner() async {
    FocusManager.instance.primaryFocus?.unfocus();
    // 한 달 단위 급여는 끝나는 날이 정해진 공고에 쓸 수 없다 — 금액까지 다시 묻는다
    if (_q == 2 && _isShortTerm && _payType == '월급') {
      _payType = '시급';
      _pay = 0;
      _payCtrl.clear();
    }
    _validatePay();

    for (final s in _eventSteps[_q]) {
      FirebaseAnalytics.instance.logEvent(
        name: 'post_job_step_complete',
        parameters: {'step': s, 'step_name': _qTitles[s], 'pay_type': _payType, 'is_short_term': _isShortTerm ? 1 : 0},
      );
      _trackPost(
        _jobPostStepEvents[s],
        properties: {'step': s, 'step_name': _qTitles[s], 'pay_type': _payType, 'is_short_term': _isShortTerm},
      );
    }
    final hole = _firstIncomplete;
    if (_editing) {
      if (hole != null) return _moveTo(hole);
      _beforeEdit = null;
      await _moveTo(_lastStep);
      if (_editBack != _EditBack.detail && mounted) _onPreview();
    } else if (_q == _lastStep) {
      if (hole != null) return _moveTo(hole);
      _saveDraft();
      _onPreview();
    } else {
      await _moveTo(_q + 1);
    }
  }

  Future<void> _prevQ() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_navBusy) return;
    if (_q == 0 && !_editing) return _requestExit();
    _navBusy = true;
    try {
      if (_editing) {
        // 고치다 돌아가면 고치기 전 내용 그대로
        final (d, photos) = _beforeEdit!;
        _beforeEdit = null;
        setState(() {
          _applyDraft(d);
          _images
            ..clear()
            ..addAll(photos);
        });
        _validatePay();
        await _moveTo(_lastStep);
        if (_editBack == _EditBack.sheet && mounted) _onPreview();
      } else {
        await _moveTo(_q - 1);
      }
    } finally {
      _navBusy = false;
    }
  }

  /// 다 쓴 뒤 한 항목만 고치기 — 끝내면 [back]으로 돌아온다
  Future<void> _edit(int step, {_EditBack back = _EditBack.publish}) {
    if (!_editing) {
      _beforeEdit = (_draftMap(), [..._images]);
      _editBack = back;
    }
    return _moveTo(step);
  }

  Future<void> _moveTo(int step) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _fadeCtrl.reverse();
    if (!mounted) return;
    setState(() => _q = step);
    _scheduleDraftSave();
    _fadeCtrl.forward();
    if (_contentScrollCtrl.hasClients) _contentScrollCtrl.jumpTo(0);
  }

  void _requestExit() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop();
  }

  // ── 날짜 유틸 ──
  // 날짜를 "YYYY-MM-DD" 문자열로 변환 (로컬 날짜 기준) → utils/date_ymd.dart
  String _dateToYmd(DateTime d) => toYmd(d);

  Future<void> _loadSuspension() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getInt('userId');
      if (id == null) throw Exception();
      // /api/public/suspension 은 서버에 없다(404 → 늘 '정상') — 로그인 정보 API가 정지 상태를 같이 준다
      final res = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/user/me'));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (!mounted) return;
        setState(() {
          _suspension = SuspensionState(
            suspendedType:
                (data['suspended_type'] ?? data['suspendedType'])?.toString(),
            suspendedUntil:
                (data['suspended_until'] ?? data['suspendedUntil'])?.toString(),
            suspendedReason:
                (data['suspended_reason'] ?? data['suspendedReason'])
                    ?.toString(),
          );
          _suspLoaded = true;
        });
        return;
      }
    } catch (e) {
      // 조회에 실패하면 아래에서 '정지 아님'으로 통과시킨다 — 정지된 사장님이
      // 그대로 등록할 수 있으므로 실패 자체를 남겨야 한다.
      _trackFail('suspension_check_failed', {'message': e.toString()});
    }
    if (!mounted) return;
    setState(() {
      _suspension = const SuspensionState(
        suspendedType: null,
        suspendedUntil: null,
        suspendedReason: null,
      );
      _suspLoaded = true;
    });
  }

  Future<void> _checkProStatus() async {
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/subscription/status'),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        final plan = d['plan']?.toString();
        final isActive = d['active'] == true;
        if (!mounted) return;
        setState(() {
          _subscriptionPlan = isActive ? plan : null;
        });
      }
    } catch (e) {
      // 구독자인데도 플랜이 null 이 되어 혜택 없는 결제 화면을 보게 된다.
      _trackFail('subscription_check_failed', {'message': e.toString()});
      if (!mounted) return;
      setState(() => _subscriptionPlan = null);
    }
  }

  /// 이용권 잔여 조회. 실패하면 null을 돌려준다.
  /// 실패를 0개로 뭉개면 이용권 보유자에게 결제 화면을 띄우게 되므로 구분해야 한다.
  Future<({int instant, int instant7, int urgent})?> _fetchPassCounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId');
      if (clientId == null || clientId <= 0) return null;
      final res = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/pass/remain',
        ).replace(queryParameters: {'clientId': '$clientId'}),
        headers: {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      var subscriptionInstant = 0;
      try {
        final subResponse = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl/api/subscription/status'),
        ).timeout(const Duration(seconds: 6));
        if (subResponse.statusCode == 200) {
          final sub = jsonDecode(utf8.decode(subResponse.bodyBytes));
          if (sub['active'] == true && sub['entitlementVersion'] == 'v3') {
            subscriptionInstant =
                (sub['instantRemaining'] as num?)?.toInt() ?? 0;
          }
        }
      } catch (_) {}
      final purchasedInstant = int.tryParse('${d['instant'] ?? d['remaining'] ?? d['remain']}');
      // 무제한 구독은 잔여 조회에서 -1로 내려온다.
      if (d['ok'] == false || purchasedInstant == null || purchasedInstant < -1) return null;
      return (
        instant:
            purchasedInstant == -1 || subscriptionInstant == -1
                ? -1
                : purchasedInstant + subscriptionInstant,
        urgent: int.tryParse('${d['urgent'] ?? 0}') ?? 0,
        instant7: int.tryParse('${d['instant7'] ?? 0}') ?? 0,
      );
    } catch (e) {
      // 잔여를 못 읽으면 이용권이 있는데도 결제 화면이 뜬다.
      _trackFail('pass_balance_check_failed', {'message': e.toString()});
      return null;
    }
  }

  // 서버의 UTC 월별 사용 원장을 기준으로 표시한다. 기기 저장값으로 한도를 판단하지 않는다.
  /// [silent] — 화면에 들어올 때 미리 조회하는 경우. 실패해도 알리지 않는다(AI를 누르지도 않았는데 오류가 떴다)
  Future<bool> _loadAiQuota({bool silent = false}) async {
    try {
      final quota = await AIJobDescriptionService.fetchQuota();
      if (!mounted) return false;
      setState(() {
        _subscriptionPlan = quota.plan;
        _aiQuotaRemaining = quota.remaining;
        _aiQuotaLoaded = true;
        final parts = quota.yearMonth.split('-');
        final nextMonth = DateTime.utc(
          int.parse(parts[0]),
          int.parse(parts[1]) + 1,
        );
        _aiQuotaResetText = '${nextMonth.month}월 1일 09:00';
      });
      return true;
    } catch (_) {
      if (!mounted || silent) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('남은 횟수를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.')),
      );
      return false;
    }
  }

  Future<void> _loadRecentJobs(int clientId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && prefs.getBool(_hadRecentKey) == true) setState(() => _recentWait = true);
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/my-jobs?clientId=$clientId&page=1&limit=3'),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200 || !mounted) return;
      final list = (jsonDecode(res.body)['jobs'] as List? ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      setState(() => _recentJobs = list);
      await prefs.setBool(_hadRecentKey, list.isNotEmpty);
    } catch (_) {
      // 없으면 안 보일 뿐 — 작성은 그대로 된다
    } finally {
      if (mounted && _recentWait) setState(() => _recentWait = false);
    }
  }

  Future<void> _loadInitialData() async {
    final slot = widget.workSlot;
    if (slot != null) {
      final site = slot['site'] as Map?;
      _setDates([DateTime.tryParse(slot['date'] ?? '')].nonNulls);
      _startTime = _parseTime(slot['start']);
      _endTime = _parseTime(slot['end']);
      _location = site?['address'] ?? '';
      _locationCity = _extractCity(_location);
      _lat = (site?['lat'] as num?)?.toDouble() ?? 0;
      _lng = (site?['lng'] as num?)?.toDouble() ?? 0;
      _title = [site?['name'], slot['role'], '근무'].whereType<String>().join(' ');
      _titleCtrl.text = _title;
      if (slot['wage'] is num) {
        _payType = '시급';
        _pay = (slot['wage'] as num).toInt();
        _payCtrl.text = NumberFormat('#,###').format(_pay);
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId');
      if (clientId != null && !widget.isRepost) unawaited(_loadRecentJobs(clientId));
      if (clientId != null) await _fetchClientProfile(clientId);
    } catch (e) {
      // 프로필 조회가 실패해도 재등록 데이터와 임시저장 복구는 계속 진행한다.
      _trackFail('client_profile_load_failed', {'message': e.toString()});
    }
    if (!mounted) return;
    if (widget.isRepost && widget.existingJob != null) {
      final job = widget.existingJob!;
      setState(() {
        _title = job.title;
        _titleCtrl.text = job.title;
        _category = job.category;
        _majorCat = majorOfCategory(job.category);
        _location = job.location;
        _locationCity = job.locationCity;
        _lat = job.lat;
        _lng = job.lng;
        _extraLocations
          ..clear()
          ..addAll(job.locations);
        _pay = int.tryParse(job.pay) ?? 0;
        _payType = job.payType;
        _payCtrl.text = NumberFormat('#,###').format(_pay);
        _fillDescription(job.description ?? '');
        _isSameDayPay = job.isSameDayPay;
        _allowPhoneApply = job.allowPhoneApply;
        _locDetailCtrl.text = job.locationDetail ?? '';
        _headcount = job.headcount ?? 1;
        _breakMinutes = job.breakMinutes;
        _requiredCertsCtrl.text = job.requiredCerts ?? '';
        _welfareCtrl.text = job.welfare ?? '';
        _pastPhotos = job.imageUrls.length;
        _applyWeekdays(job.weekdays);
        // 재공고는 이전 근무일을 복사하지 않는다. 새 날짜를 직접 선택해야 게시할 수 있다.
        _dates = [];
        _startTime = _parseTime(job.startTime);
        _endTime = _parseTime(job.endTime);
        _timeNegotiable = job.isTimeNegotiable;
        // 비어 있는 것은 날짜뿐 — 지난 공고로 채우기와 같은 자리에서 시작한다(다시 올리기 33번 중 6번이 첫 단계에서 멈췄다)
        _filledFrom = '지난 공고';
        _q = 2;
      });
      _validatePay();
    }
    if (!mounted) return;
    if (slot == null) await _maybeOfferDraftRestore();
  }

  /// 지난 공고의 요일 칸 → 단기/장기. 비어 있으면 단기
  void _applyWeekdays(String? raw) {
    final text = raw?.trim() ?? '';
    final nego = text.startsWith('협의');
    _mode = text.isEmpty ? 'dates' : nego ? 'nego' : 'repeat';
    _repeatWeeks = text.isEmpty || nego ? null : 0;
    _negotiationText = nego ? text.replaceFirst(RegExp(r'^협의\s*:?\s*'), '') : '';
    _negoCtrl.text = _negotiationText;
    _weekdays = nego ? [] : text.split(',').map((d) => d.trim()).where((d) => d.isNotEmpty).toList();
  }

  Future<void> _fetchClientProfile(int clientId) async {
    final res = await AuthenticatedHttpClient.get(
      Uri.parse('$baseUrl/api/client/profile?id=$clientId'),
    );
    if (res.statusCode == 200) {
      final d = json.decode(res.body);
      if (!mounted) return;
      setState(() {
        companyName = d['company_name'] ?? '';
        if (d.containsKey('company_name')) _profileOwner = clientId;
        managerName = d['manager_name'] ?? '';
        managerPhone = d['manager_phone'] ?? d['phone'] ?? '';
      });
    }
  }

  // ── 유틸 ──
  TimeOfDay? _parseTime(String? s) {
    if (s == null || !s.contains(':')) return null;
    final p = s.trim().split(':');
    if (p.length != 2) return null;
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  String _fmt24(TimeOfDay? t) =>
      t == null
          ? ''
          : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  String _extractCity(String addr) {
    final parts = addr.split(' ');
    if (parts.isEmpty) return '';
    final first = parts[0];
    if (first.contains('광역시') || first.contains('특별시')) {
      return first.replaceAll(RegExp(r'(광역시|특별시)'), '');
    }
    if (first.contains('도') && parts.length > 1) return parts[1];
    return first;
  }

  int _toMin(TimeOfDay t) => t.hour * 60 + t.minute;
  int _workMins() {
    if (_timeNegotiable || _startTime == null || _endTime == null) return 0;
    int d = _toMin(_endTime!) - _toMin(_startTime!);
    if (d <= 0) d += 1440;
    return d;
  }

  /// 첫 근무가 이미 끝났는지
  bool get _alreadyOver {
    final d = _startDate;
    if (d == null) return false;
    return !kstNow().isBefore(shiftEndKst(
      startDay: d,
      endDay: d,
      startMinute: _startTime == null ? 0 : _toMin(_startTime!),
      endMinute: _endTime == null ? 0 : _toMin(_endTime!),
      negotiable: _timeNegotiable || _endTime == null,
    ));
  }

  String get _daysText => switch (_mode) {
    'nego' => _negotiationText.trim().isEmpty ? '요일 협의' : '요일 협의 · ${_negotiationText.trim()}',
    'repeat' => '매주 ${weekdaysText(_weekdays)} · ${_repeatWeeks == 0 ? '계속' : '$_repeatWeeks주'}',
    _ => shortDays(_dates),
  };

  /// 반복 근무의 첫날과 끝날, 쉬는 공휴일. 짧으면 실제 날짜를 모두 적는다
  List<String> get _repeatLines {
    final days = _workDates;
    final off = [if (_skipHolidays) for (final d in _repeatDays) if (isHoliday(d)) d];
    return [
      if (days.length <= 6) shortDays(days) else '${shortDay(days.first)} ~ ${shortDay(days.last)}',
      if (off.isNotEmpty) '공휴일 휴무 ${off.map((d) => '${d.month}/${d.day}').join(' · ')}',
    ];
  }

  String get _timeText {
    if (_timeNegotiable) return '시간 협의';
    if (_startTime == null || _endTime == null) return '';
    return '${koTime(_startTime!)} ~ ${_toMin(_endTime!) <= _toMin(_startTime!) ? '다음 날 ' : ''}${koTime(_endTime!)}';
  }

  String get _peopleText => '${_perDay ? '하루 ' : ''}$_headcount명';
  String? get _ruleText => !_perDay || _rule == null ? null : _rule == 'all' ? '모든 날 가능해야 해요' : '하루만도 지원할 수 있어요';
  String? get _breakText => _timeNegotiable || _breakMinutes == null ? null : _breakMinutes == 0 ? '휴게 없음' : '휴게 $_breakMinutes분';

  /// 확인·완료 화면이 같이 쓰는 일정 줄
  List<String> get _scheduleLines => [
    if (_mode == 'repeat' && _isShortTerm) ...['총 ${_workDates.length}일', ..._repeatLines],
    if (!_isShortTerm) _startNow ? '바로 시작' : '시작일 협의',
    [_timeText, _breakText, _peopleText].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
    if (_ruleText case final r?) r,
  ];

  /// 월급 최저 — 요일·시간을 골랐으면 그만큼(주 소정 + 주휴) × 365/7/12, 모르면 209시간(주 40시간).
  /// 서버 lib/laborContract.js unitHours와 같은 셈. 주 1일 4시간을 고른 사장님이 209시간 기준(215만 원)에 막혔다(12-21 퍼널 점검)
  int _minMonthlyPay() {
    final mins = _workMins();
    if (_isShortTerm || _longTermMode != '요일 지정' || _weekdays.isEmpty || mins == 0) {
      return minWagePerHour * 209;
    }
    final weekH = _weekdays.length * mins / 60.0;
    final monthH = ((weekH + (weekH >= 15 ? math.min(8.0, weekH / 5) : 0)) * 365 / 7 / 12).round();
    return minWagePerHour * monthH;
  }

  void _validatePay() {
    if (isNegotiablePayType(_payType)) {
      setState(() => _payWarning = null);
      return;
    }
    if (_pay <= 0) {
      setState(() => _payWarning = null);
      return;
    }

    // ── 시급: 직접 시급 검증
    if (_payType == '시급') {
      setState(
        () =>
            _payWarning =
                _pay >= minWagePerHour
                    ? null
                    : '최저시급보다 낮아요. 최소 ${NumberFormat('#,###').format(minWagePerHour)}원 이상',
      );
      return;
    }

    // ── 월급: 209시간 기준 최저 월급여 검증
    if (_payType == '월급') {
      final int minMonthly = _minMonthlyPay();
      setState(
        () =>
            _payWarning =
                _pay >= minMonthly
                    ? null
                    : '최저임금보다 낮아요. 최소 ${NumberFormat('#,###').format(minMonthly)}원 이상',
      );
      return;
    }

    final mins = _workMins();
    if (mins == 0) {
      setState(() => _payWarning = null);
      return;
    }
    final hours = mins / 60.0;

    // ── 일급
    if (_payType == '일급') {
      final req = (minWagePerHour * hours).ceil();
      setState(
        () =>
            _payWarning =
                _pay >= req
                    ? null
                    : '최저시급보다 낮아요. 최소 ${NumberFormat('#,###').format(req)}원 이상',
      );
      return;
    }

    // ── 주급
    if (_payType == '주급') {
      int dpw = 0;
      if (_isShortTerm) {
        dpw = busiestWeek(_workDates);
        if (dpw == 0) return;
      } else {
        if (_longTermMode == '요일 지정') {
          dpw = _weekdays.length;
          if (dpw <= 0) return;
        } else {
          setState(() => _payWarning = null);
          return;
        }
      }
      final req = (minWagePerHour * hours * dpw).ceil();
      setState(
        () =>
            _payWarning =
                _pay >= req
                    ? null
                    : '최저시급보다 낮아요. 최소 ${NumberFormat('#,###').format(req)}원 이상',
      );
      return;
    }

    setState(() => _payWarning = null);
  }

  Future<void> _pickImages() async {
    final picker = ImagePicker();
    final picked = await picker.pickMultiImage(
      imageQuality: 85,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    if (picked.isEmpty) return;
    final available = _kMaxImages - _images.length;
    if (available <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('사진은 최대 10장까지 등록할 수 있어요')));
      }
      return;
    }
    setState(
      () => _images.addAll(picked.take(available).map((x) => File(x.path))),
    );
  }

  /// 프로젝트 규칙: 사용자 확인 모달은 AlertDialog 대신 바텀시트.
  // 오류 안내 — 공고 수정 화면과 같은 공용 확인 시트(#719)
  void _showError(String msg) => showAppSheet(context, title: '확인해 주세요', message: msg);

  // 연타 방지 잠금. _isSubmitting 은 await 뒤에 켜져서 그 사이 두 번째 탭이 통과했다.
  bool _submitLock = false;

  Future<void> _submit({required bool isPaid, String? passType}) async {
    if (_isSubmitting || _submitLock) return;
    _submitLock = true;
    try {
      // 급여 단계에서 '맞아요'를 눌렀으면 서버가 같은 걸 또 묻지 않게 확인 표시를 같이 보낸다
      await _submitOnce(isPaid: isPaid, passType: passType, payUnitConfirmed: _payUnitAckFor == '$_payType:$_pay');
    } finally {
      _submitLock = false;
    }
  }

  Future<void> _submitOnce({
    required bool isPaid,
    String? passType,
    bool payUnitConfirmed = false,
    Map<String, String> confirms = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId');
    final userType = prefs.getString('userType') ?? '';
    if (clientId == null) {
      _trackFail('submit_blocked_not_logged_in');
      _showError(Msg.loginRequired);
      return;
    }

    // 단기 공고인데 날짜가 없으면 등록 막기
    if (_isShortTerm && _startDate == null) {
      _trackFail('submit_blocked_no_date');
      _showError('근무 날짜를 선택해주세요.');
      return;
    }
    final externalApplyUrl = _normalizedExternalApplyUrl();
    if (_externalApplyEnabled && externalApplyUrl == null) {
      _trackFail('submit_blocked_bad_external_url');
      _showError('외부 신청 페이지 주소를 확인해주세요.');
      return;
    }
    if (_externalApplyEnabled && !isPaid) {
      _trackFail('submit_blocked_external_requires_paid');
      _showError('외부 신청 연결은 바로 공개 공고에서만 사용할 수 있어요.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final isDays = !_isShortTerm && _longTermMode == '요일 지정';
      final isNeg = !_isShortTerm && _longTermMode == '요일 협의';
      final negotiationText = _negotiationText.trim();
      final wdPayload =
          isDays
              ? (_weekdays.isNotEmpty ? kWeekdays.where(_weekdays.contains).join(',') : null)
              : (isNeg
                  ? (negotiationText.isEmpty ? '협의' : '협의: $negotiationText')
                  : null);

      // 날짜를 로컬 기준 YYYY-MM-DD 문자열로 명시적 변환
      //         toIso8601String().split('T')[0] 는 UTC 변환 후 날짜를 잘라
      //         자정 근처에 KST와 UTC 날짜가 달라지는 버그 있음
      final startDateStr =
          _startDate != null
              ? _dateToYmd(_startDate!)
              : _dateToYmd(DateTime.now());
      final endDateStr =
          _endDate != null ? _dateToYmd(_endDate!) : startDateStr;

      // 예약 공개 시각 — 로컬 시간 기준으로 생성한 뒤 UTC로 변환
      //         DateTime()은 로컬 기준이므로 toUtc()로 명시 변환
      final publishAtUtcStr = publishAt?.toUtc().toIso8601String();

      final aiSending = _aiSending;
      final callSending = aiSending && _callOn.value;
      final result = await JobService.postJobWithImages(
        payUnitConfirmed: payUnitConfirmed,
        extraFields: {
          ...postCheckFields,
          if (clientId == _profileOwner && _postingCompany != null)
            'company_name': _postingCompany!,
          if (_payNumberAckFor == '$_payType:$_pay') 'pay_number_confirmed': '1',
          ...confirms,
        },
        title: _title.trim(),
        category: _category,
        categoryMajor: _major,
        categorySub: _category == _major ? null : _category, // 업종만 고른 공고엔 세부 직종이 없다
        location: _location,
        locationCity: _locationCity,
        startDate: startDateStr,
        endDate: endDateStr,
        startTime: _timeNegotiable ? '' : _fmt24(_startTime),
        endTime: _timeNegotiable ? '' : _fmt24(_endTime),
        isTimeNegotiable: _timeNegotiable,
        payType: _payType,
        pay: _pay,
        description: _descForPost,
        images: _images,
        clientId: clientId,
        weekdays: (wdPayload?.trim().isNotEmpty ?? false) ? wdPayload : null,
        lat: _lat,
        lng: _lng,
        isScheduled: publishAt != null,
        publishAt: publishAtUtcStr, // UTC ISO 문자열
        isSameDayPay: _isSameDayPay,
        allowPhoneApply: _allowPhoneApply,
        isPaid: isPaid,
        passType: passType,
        isAgency: clientId == 1,
        isNationwide: _isNationwide,
        locations: _extraLocations,
        // 장기 공고 전용
        jobType: _isShortTerm ? 'short' : 'long',
        isAlwaysOpen: !_isShortTerm && _isAlwaysOpen,
        // workDaysPerWeek: 입력 UI가 제거되어 항상 null이었음. 필드까지 정리함.
        requiredCerts: _requiredCertsCtrl.text.trim().isEmpty ? null : _requiredCertsCtrl.text.trim(),
        welfare: _welfareCtrl.text.trim().isEmpty ? null : _welfareCtrl.text.trim(),
        externalApplyEnabled: isPaid && _externalApplyEnabled,
        externalApplyUrl: externalApplyUrl,
        requestId: _attemptId,
        // 무료 공고도 보낸다 — 쓸 수 있는지는 서버 유료 범위(체험 중 전체, 뒤엔 이용권 공고·구독)
        // 직접 끈 것도 알린다 — 안 보내면 시범 가게는 서버 기본값으로 켜진다(서버가 받는 것은 Codex 몫)
        // 시범 가게는 값이 빠지면 기본 응대가 켜진다. 꺼짐일 때는 질문을 빼고 상태만 명시한다.
        aiReply: aiSending ? _aiReply : {'enabled': false},
        phoneInterview: callSending ? {'call': true} : null,
        locationDetail: _locDetailCtrl.text,
        headcount: _headcount,
        headcountPerDay: _perDay ? _headcount : null,
        // 떨어진 날도 고른 날 그대로 보낸다. 하루·장기는 예전 등록 그대로
        postingDates: _perDay ? _workDates.map(toYmd).toList() : null,
        attendanceRule: _perDay ? _rule : null,
        breakMinutes: _timeNegotiable ? null : _breakMinutes,
      );

      _submitted = true;
      final jobId = result['jobId'] as int?;
      final postType = passType ?? 'free';
      _trackPost(
        'job_post_complete',
        properties: {'type': postType, 'job_id': jobId, 'ai_question': aiSending, 'ai_call': callSending},
      );
      // 위 track()은 우리 DB에만 쌓여서 구글이 못 본다. 구글애즈 앱 캠페인이
      // '설치'가 아니라 '공고 등록'을 최적화하려면 Firebase로도 나가야 한다.
      // (이게 없어서 11개월간 인앱 액션 0 → 설치만 최적화 → 구직자를 샀다)
      FirebaseAnalytics.instance.logEvent(
        name: 'job_post_complete',
        parameters: {'type': postType, 'job_id': jobId ?? 0},
      );
      AppsFlyerAttributionService.logEvent(
        'job_post_complete',
        values: {'type': postType},
      );
      _draftSaveTimer?.cancel();
      await _clearDraft().catchError((_) {});
      if (!mounted) return;
      final isUrgent = passType == 'urgent';
      // 올리는 사이 이용량이 떨어지면 서버가 전화를 켜지 못한다 — 켜진 줄 알고 기다리지 않게 말한다
      final phone = result['phone_interview'];
      final callFailed = callSending && phone is Map && phone['call'] != true;
      // 같은 요청번호로 이미 등록된 공고가 돌아오면(duplicate) 그 공고의 유료 여부를 따른다.
      final serverPaid = result['is_paid'] == true || result['is_paid'] == 1;
      final isDelayed = !serverPaid && result['status'] == 'reserved';
      // 공개 시각은 올리기 화면과 같은 계산으로 — 'now+12시간'을 '오늘 HH:MM'으로 써서 저녁에 올리면 날짜가 틀렸다
      final nowKst = kstNow();
      // 공개 시각은 한 번만 — 서버가 정한 값(UTC→KST), 없으면 12시간 뒤. 시트 위 문구·줄·늦음 판정이 모두 이 값을 쓴다
      final srvPub = DateTime.tryParse('${result['publish_at'] ?? ''}');
      final freeAtKst = srvPub != null ? srvPub.toUtc().add(const Duration(hours: 9)) : freePublishAt(nowKst);
      // 12-14 리팩 행동 유도: 알림이 꺼져 있으면 '지원 오면 알려 드릴게요'가 거짓이 된다 — 켜기 버튼을 앞에
      final pushOffN = ValueNotifier(userType == 'client' && !await isPushAllowed());
      // 무료 예약 공고: 공개 시각·근무 시작을 키·값 줄로, 근무보다 늦으면 일정 고치기를 앞에(12-15 O3)
      final workStartKst =
          _startDate != null && !_timeNegotiable && _startTime != null
              ? DateTime.utc(_startDate!.year, _startDate!.month, _startDate!.day, _startTime!.hour, _startTime!.minute)
              : null;
      final busy = ValueNotifier<bool>(false);
      final failMsg = ValueNotifier<String?>(null);
      final publishLate = isDelayed && workStartKst != null && freeAtKst.isAfter(workStartKst);
      final canPublishNow = isDelayed && jobId != null && userType == 'client';
      var offer = canPublishNow ? instantOfferLabel() : null;
      if (!mounted) return;
      // 완료 화면 뒤에 등록 중 표시가 남지 않게 한다. 중복 전송 잠금은 화면을 닫을 때까지 유지한다.
      setState(() => _isSubmitting = false);
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          fullscreenDialog: true,
          builder:
              (sheetCtx) => ValueListenableBuilder<bool>(
                valueListenable: pushOffN,
                builder: (_, pushOff, __) => PopScope(
                  // 뒤로 가기로 닫히면 올린 뒤에도 폼이 남아 '작성 중' 확인이 뜬다 — 버튼으로만 나간다
                  canPop: false,
                  child: Scaffold(
                    backgroundColor: AppColors.bgCard,
                    body: SafeArea(
                      child: Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(20, MediaQuery.sizeOf(sheetCtx).height < 640 ? 16 : 32, 20, 20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // 낮은 화면(320 큰 글씨)에선 그림이 공개 시각·근무 줄을 밀어낸다 — 사실이 먼저
                                  if (MediaQuery.sizeOf(sheetCtx).height >= 640) ...[
                                    const Center(child: Iljui(size: 72, mood: IljuiMood.wink)),
                                    const SizedBox(height: 16),
                                  ],
                                  Text(
                                    isUrgent ? '긴급 공고를 올렸어요' : isDelayed ? '무료 공개를 예약했어요' : '공고가 공개됐어요',
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.h2,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    keepWords(isUrgent
                                        ? '지금 공개됐어요. 근처 알바생에게 바로 연락해 보세요.'
                                        : isDelayed
                                        ? '아직 알바생에게 보이지 않아요.\n공개 전까지 수정할 수 있어요.'
                                        : pushOff
                                        ? '근처 알바생에게 알림이 가요.\n지원 알림을 켜면 지원이 올 때 바로 알 수 있어요.'
                                        : '근처 알바생에게 알림이 가요.\n지원이 오면 바로 알려 드릴게요.'),
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.lg)),
                                    child: Column(children: [
                                      _doneKv('공고', _title.trim()),
                                      if (isDelayed) _doneKv('비용', '무료') else _doneKv('상태', '공개 중'),
                                      if (isDelayed) _doneKv('공개', kstWhenLabel(freeAtKst, nowKst), warn: publishLate),
                                      _doneKv('근무', [_daysText, ..._scheduleLines.where((l) => l != _ruleText)].join('\n')),
                                      if (_ruleText case final r?) _doneKv('지원', r),
                                      if (!isDelayed) _doneKv('비용', !(serverPaid || isPaid) ? '무료' : '이용권·구독 사용'),
                                    ]),
                                  ),
                                  if (callFailed)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        keepWords('아리 전화면접은 켜지 못했어요. 지원자에게 채팅으로 물어볼게요.'),
                                        textAlign: TextAlign.center,
                                        style: AppTextStyles.body2.copyWith(color: AppColors.warningText),
                                      ),
                                    ),
                                  if (publishLate)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text('무료 공개가 근무 시작보다 늦어요',
                                          textAlign: TextAlign.center, style: AppTextStyles.body2.copyWith(color: AppColors.warningText)),
                                    ),
                                  // 첫 지원까지 중앙값 약 22시간(12-14 Codex 퍼널) — 기다릴 시간을 미리 말해 '왜 안 와?' 이탈을 줄인다
                                  if (!isUrgent)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(
                                        keepWords(pushOff ? '첫 지원은 보통 공개 뒤 하루 안에 와요 · 지금은 알림이 꺼져 있어요' : '첫 지원은 보통 공개 뒤 하루 안에 와요'),
                                        textAlign: TextAlign.center,
                                        style: AppTextStyles.body2,
                                      ),
                                    ),
                                  if (canPublishNow)
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                      children: [
                                        AppTextLink('내용 고치기', onPressed: () {
                                          widget.onSubmitComplete?.call();
                                          Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
                                          Navigator.pushNamed(context, '/edit_job', arguments: {'id': jobId});
                                        }),
                                        AppTextLink('예약 취소', gray: true, onPressed: () => _cancelReserved(sheetCtx, jobId)),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                            child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () {
                        widget.onSubmitComplete?.call();
                        Navigator.pop(sheetCtx);
                        if (isUrgent && jobId != null) {
                          Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
                          Navigator.pushNamed(
                            context,
                            '/nearby-workers',
                            arguments: {'jobId': jobId, 'clientId': clientId, 'jobTitle': _title.trim()},
                          );
                        } else if (userType == 'client') {
                          Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
                          if (publishLate && canPublishNow) {
                            Navigator.pushNamed(context, '/edit_job', arguments: {'id': jobId, 'focus': 'schedule'});
                          }
                        } else {
                          Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isUrgent ? AppColors.urgentCall : AppColors.primaryDark,
                      ),
                      child: Text(isUrgent ? '긴급 호출 발송하기' : publishLate && canPublishNow ? '근무 일정 고치기' : '내 공고 보기'),
                    ),
                  ),
                  // 다음 할 일은 하나만 — 알림이 꺼져 있으면 알림, 예약이면 지금 공개, 공개됐으면 퍼뜨리기(12-26)
                  if (canPublishNow && !pushOff) ...[
                    const SizedBox(height: 8),
                    ValueListenableBuilder<bool>(
                      valueListenable: busy,
                      builder: (_, b, __) => FutureBuilder<String?>(
                        future: offer,
                        builder: (_, result) {
                          final label = result.connectionState == ConnectionState.done ? result.data : null;
                          return AppGrayButton(
                            label: label == null ? '지금 공개하기' : '지금 공개 · $label',
                            height: 52,
                            onPressed: b ? null : () async {
                              if (busy.value) return;
                              busy.value = true;
                              failMsg.value = null;
                              var applied = false;
                              try {
                                ClientTrackingService.instance.track('post_done_publish_now_tap', properties: {'job_id': jobId});
                                Job? job;
                                try {
                                  job = await JobService.fetchJobByIdWithToken(
                                    jobId,
                                    await AuthenticatedHttpClient.accessToken(),
                                  );
                                } catch (_) {}
                                if (!sheetCtx.mounted) return;
                                if (job == null) {
                                  failMsg.value = '공고를 불러오지 못했어요. 다시 눌러 주세요';
                                  return;
                                }
                                applied = await runInstantPass(sheetCtx, job, source: 'post_done', deps: widget.instantPassDeps);
                                if (applied && mounted && sheetCtx.mounted) {
                                  widget.onSubmitComplete?.call();
                                  Navigator.pop(sheetCtx);
                                  Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
                                }
                              } finally {
                                // 이용권 구매 뒤 공개만 실패해도 새 잔액을 다시 읽는다.
                                if (!applied && sheetCtx.mounted) offer = instantOfferLabel();
                                busy.value = false;
                              }
                            },
                          );
                        },
                      ),
                    ),
                    ValueListenableBuilder<String?>(
                      valueListenable: failMsg,
                      builder: (_, m, __) => m == null
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(m, textAlign: TextAlign.center, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
                            ),
                    ),
                    const SizedBox(height: 6),
                    Text(kPassRefundLine, textAlign: TextAlign.center, style: AppTextStyles.caption),
                  ],
                  if (pushOff) ...[
                    const SizedBox(height: 8),
                    AppGrayButton(
                      label: '지원 알림 켜기',
                      icon: Icons.notifications_active_outlined,
                      height: 52,
                      onPressed: () async {
                        if (await requestPushPermission(source: 'post_done')) pushOffN.value = false;
                      },
                    ),
                  ],
                  // 공고 퍼뜨리기(#462) — 공개된 공고만. 등록 완료 시트 위에 열고, 닫으면 이 시트로 돌아온다
                  if (!isDelayed && !isUrgent && !pushOff && jobId != null && userType == 'client') ...[
                    const SizedBox(height: 8),
                    AppGrayButton(
                      label: '단골·동네에 공고 퍼뜨리기',
                      icon: Icons.ios_share_rounded,
                      height: 52,
                      onPressed: () async {
                        final job = await JobService.fetchJobByIdWithToken(
                          jobId,
                          await AuthenticatedHttpClient.accessToken(),
                        );
                        if (job != null && sheetCtx.mounted) {
                          await showJobShareSheet(sheetCtx, job, from: 'post_done');
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ),
      );
    } catch (e) {
      // 원시 예외 문자열은 사장님에게 아무 의미가 없다. 로그로만 남긴다.
      // 단, 서버가 code 를 실어 보낸 사유(긴급호출 후보 부족·이용권 없음 등)는
      // 그대로 보여줘야 사장님이 일반/즉시 게시로 갈아탈 수 있다.
      debugPrint('❌ 공고 등록 실패: $e');
      // 등록 API 실패는 여기까지 와서 debugPrint 로 끝났다 — 프로덕션에선 흔적이
      // 남지 않아, publish_options_view(330) → complete(252) 의 78 격차가
      // 이탈인지 실패인지 구분할 수 없었다.
      _trackFail(
        e is JobPostException ? 'submit_${e.code}' : 'submit_unknown',
        {
          'is_paid': isPaid,
          'pass_type': passType,
          'message': e is JobPostException ? e.message : e.toString(),
        },
      );
      if (!mounted) return;
      // 무료 한도 소진은 "실패"가 아니라 결제 안내다. 앞단(_PublishSheet)에서
      // 이미 막지만, 다른 기기에서 동시에 올렸거나 조회가 실패한 경우가 남는다.
      if (e is JobPostException && e.code == 'FREE_LIMIT_REACHED') {
        // 무료 한도 안내는 따로 띄우지 않고 같은 게시 시트의 2a/2b로 다시 연다(가격 V4)
        _showPublishSheet(freeLimitHit: true);
      } else if (e is JobPostException && e.code == 'PAY_UNIT_SUSPECT') {
        // 급여 단위 오입력 되묻기. 막는 게 아니라 확인이다 — "맞아요"를 누르면
        // 그대로 등록된다. 2026-09-18: 월급 300만원이 일급으로 등록돼
        // "일당 3,000,000원" 푸시가 140명에게 나갔다.
        final confirmed = await _confirmPayUnit(e.message);
        if (confirmed == true && mounted) {
          await _submitOnce(
            isPaid: isPaid,
            passType: passType,
            payUnitConfirmed: true,
            confirms: confirms,
          );
        }
        return;
      } else if (e is JobPostException && isPostCheckCode(e.code)) {
        // 성별·나이 문구·급여 0원/협의·업체명 빈칸 되묻기(12-15 제품 1549) — 막지 않고 묻는다(업체명만 필수)
        final add = await askPostCheck(context, e.code, e.message);
        if (add != null && mounted) {
          await _submitOnce(
            isPaid: isPaid,
            passType: passType,
            payUnitConfirmed: payUnitConfirmed,
            confirms: {...confirms, ...add},
          );
        }
        return;
      } else {
        final base = e is JobPostException ? e.message : '공고를 등록하지 못했어요.\n잠시 후 다시 시도해주세요.';
        // 이미 결제한 뒤 실패했으면 돈이 나갔는지부터 걱정한다 — 이용권이 남아 있다고 먼저 알린다
        _showError(isPaid ? '$base\n결제한 이용권은 그대로 남아 있어요. 다시 올려 주세요.' : base);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// 완료 화면의 예약 취소 — 공고를 지운다. 확인을 받고, 실패하면 예약은 그대로라고 말한다
  Future<void> _cancelReserved(BuildContext ctx, int jobId) async {
    final ok = await showAppSheet(
      ctx,
      title: '공개 예약을 취소할까요?',
      message: '작성한 공고가 삭제되고 되돌릴 수 없어요.',
      cancelLabel: '그대로 두기',
      confirmLabel: '예약 취소',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await JobService.deleteJob('$jobId');
    } catch (_) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('취소하지 못했어요. 예약은 그대로예요. 다시 시도해 주세요.')));
      }
      return;
    }
    if (!mounted) return;
    widget.onSubmitComplete?.call();
    Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('공개 예약을 취소했어요.')));
  }

  /// 급여 단위 확인 바텀시트. "맞아요" 면 true.
  Future<bool?> _confirmPayUnit(String message) {
    return showAppSheet(
      context,
      title: '급여를 한 번만 확인해주세요',
      message: message,
      cancelLabel: '고칠게요',
      confirmLabel: '맞아요',
      child: const Text(
        '단위가 잘못되면 알림에도 그대로 나가서 지원이 줄어요.',
        style: AppTextStyles.body2,
      ),
    );
  }

  void _onPreview() {
    final susp =
        _suspension ??
        const SuspensionState(
          suspendedType: null,
          suspendedUntil: null,
          suspendedReason: null,
        );
    if (!guardSuspended(context, susp)) return;
    // 미리보기 화면 → 등록 방식 시트(2화면)를 '확인하고 올리기' 한 화면으로 합쳤다(2026-10).
    // 퍼널 이벤트는 그대로 둘 다 남긴다(preview_view → publish_options_view 연속성).
    _trackPost('job_post_preview_view');
    if (_nearbyFew && !_fewAsked) {
      if (_sheetOpen) return;
      _fewAsked = true;
      _sheetOpen = true;
      _askFewNearby().whenComplete(() => _sheetOpen = false);
      return;
    }
    _showPublishSheet();
  }

  Future<void> _loadNearby() async {
    final key = '$_lat,$_lng';
    if (_lat == 0 || _lng == 0 || key == _nearbyKey) return;
    _nearbyKey = key;
    try {
      final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/job/nearby-workers?lat=$_lat&lng=$_lng'));
      if (r.statusCode != 200 || !mounted || key != _nearbyKey) return;
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      setState(() {
        _nearby = (d['count'] as num?)?.toInt();
        _nearbyFew = d['few'] == true;
      });
    } catch (_) {}
  }

  /// 근처 알바생이 적을 때 올리기 전에 한 번 — 선택지 셋(결과 약속 문구·반경 넓히기 없음, 제품 12-14)
  Future<void> _askFewNearby() async {
    _trackPost('job_post_few_nearby_view', properties: {'count': _nearby});
    Widget row(String title, String? sub, String v) => AppRow(
          title: title,
          subtitle: sub,
          chevron: true,
          onTap: () => Navigator.pop(context, v),
        );
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '이 근처는 알바생이 적어\n지원이 늦을 수 있어요',
        subtitle: '근처 5km 안 최근 활동 알바생 ${_nearby ?? 0}명',
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          row('급여·교통비 다시 보기', null, 'pay'),
          row('바로 공개', '20km 안 목록 맨 위 최대 3일', 'instant'),
          row('그래도 올리기', null, 'go'),
        ]),
      ),
    );
    _sheetOpen = false; // 아래에서 게시 시트를 열 수 있게
    if (!mounted || pick == null) return;
    _trackPost('job_post_few_nearby_pick', properties: {'pick': pick, 'count': _nearby});
    if (pick == 'pay') return _edit(3);
    _showPublishSheet(choice: pick == 'instant' ? 'instant' : null);
  }

  /// 전체 화면 미리보기(구직자 상세 모양) — '확인하고 올리기'에서 링크로만 연다
  void _openFullPreview() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => JobPreviewDetailScreen(
              title: _title,
              category: _category,
              location: _location,
              lat: _lat,
              lng: _lng,
              companyName: companyName,
              managerName: managerName,
              // 떨어진 날은 기간이 아니라 날짜마다 보여 준다
              startDate: _startDate == null || _perDay ? null : toYmd(_startDate!),
              endDate: _endDate == null || _perDay ? null : toYmd(_endDate!),
              weekdays: _perDay
                  ? [if (_mode == 'repeat') ...[_daysText, ..._repeatLines] else for (final d in _workDates) shortDay(d), _ruleText!]
                  : _mode == 'nego'
                  ? ['협의: ${_negotiationText.trim()}']
                  : _isShortTerm
                  ? []
                  : kWeekdays.where(_weekdays.contains).toList(),
              workingTime: _timeText,
              payType: _payType,
              pay: isNegotiablePayType(_payType) ? 0 : _pay,
              description: _descForPost,
              images: _images,
              onSubmit: () => Navigator.pop(context),
            ),
      ),
    );
  }

  Widget _doneKv(String k, String v, {bool warn = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: AppTextStyles.body2),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            keepWords(v),
            textAlign: TextAlign.right,
            style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: warn ? AppColors.warningText : AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );

  /// 게시 방법 바텀시트(가격 V4 시안 1a·1b·2a·2b). 결제도 이 안에서 한다.
  /// [freeLimitHit] — 서버가 무료 한도로 막아 다시 여는 경우(2a/2b로 연다)
  Future<void> _showPublishSheet({bool freeLimitHit = false, String? choice}) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    setState(() => _preparing = true);
    try {
      if (!await _datesSupported() || !mounted) return;
      await _showPublishSheetInner(freeLimitHit: freeLimitHit, choice: choice);
    } finally {
      _sheetOpen = false;
      if (mounted) setState(() => _preparing = false);
    }
  }

  /// 여러 날 공고를 서버가 받을 수 있는지 — 공개 방법(결제) 전에 확인한다. 못 받으면 날짜가 기간으로 바뀌지 않게 막는다
  Future<bool> _datesSupported([BuildContext? ctx]) async {
    if (!_perDay || await JobService.supportsPostingDates()) return true;
    _trackFail('posting_dates_unsupported');
    if (!mounted) return false;
    await _saveDraft();
    final c = ctx ?? context;
    if (!c.mounted) return false;
    await showAppSheet(
      c,
      title: '여러 날 공고를 지금은 올릴 수 없어요',
      message: '결제는 되지 않았고 작성한 내용은 그대로예요. 잠시 뒤 다시 시도하거나, 날짜를 하루만 골라 올려 주세요.',
    );
    return false;
  }

  Future<void> _showPublishSheetInner({bool freeLimitHit = false, String? choice}) async {
    // 모든 날이 필수라면 첫 근무가 끝난 뒤에는 공고를 예약할 수 없다.
    final lastShift = _perDay && _rule == 'all' ? _startDate : _endDate;
    final endKst = lastShift == null
        ? null
        : shiftEndKst(
          startDay: lastShift,
          endDay: lastShift,
          startMinute: _startTime == null ? 0 : _toMin(_startTime!),
          endMinute: _endTime == null ? 0 : _toMin(_endTime!),
          negotiable: _timeNegotiable,
        );
    if (endKst != null && !kstNow().isBefore(endKst)) {
      _showError('이미 끝난 근무예요. 날짜와 시간을 다시 선택해 주세요.');
      await _edit(2);
      return;
    }
    // 처음에 프로필을 못 읽었으면 한 번 더 — 못 읽은 채로 두면 결제한 뒤에야 업체명을 묻게 된다
    if (_profileOwner == null) {
      try {
        final id = (await SharedPreferences.getInstance()).getInt('userId');
        if (id != null) await _fetchClientProfile(id).timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (!mounted) return;
    }
    // 프로필에서 빈 이름을 확인한 경우 결제 전에 묻고, 저장은 등록 요청과 함께 한다.
    if (_profileOwner != null && companyName.trim().isEmpty && _postingCompany == null) {
      final input = await askPostCheck(context, 'COMPANY_NAME_REQUIRED', null, beforePublish: true);
      if (!mounted || input == null) return;
      _postingCompany = input['company_name'];
    }
    // 급여 협의도 결제 전에 — 전에는 결제하고 올린 뒤에야 서버가 되물었다
    if ((isNegotiablePayType(_payType) || _pay <= 0) && _payNumberAckFor != '$_payType:$_pay') {
      final ok = await askPostCheck(context, 'PAY_NUMBER_CONFIRM', '금액이 보이는 공고에 지원이 더 많아요.', beforePublish: true);
      if (!mounted) return;
      if (ok == null) return _edit(3);
      _payNumberAckFor = '$_payType:$_pay';
    }
    // 아리 질문: 이미 동의한 사장님만 켜 둔 채로(12-15 대표). 동의 전·거절·조회 실패면 꺼짐 — 올릴 때 새로 묻지 않는다
    final consent = await AiConsent.status().timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (!mounted) return;
    _aiReply = {..._aiReply, 'enabled': consent == true && (_aiChoice ?? _aiMissing.isEmpty)};
    _aiUsable.value = false;
    _trackPost('job_post_publish_options_view');

    // 조회를 시트 앞에서 await하면 최대 8초+ 먹통이 된다(C2).
    // 시트를 먼저 띄우고 조회는 시트가 직접 하도록 넘긴다.
    if (!mounted) return;
    final ai = ValueNotifier(_aiReply);
    setState(() => _preparing = false);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder:
            (ctx) => Scaffold(
              backgroundColor: AppColors.bgCard,
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _topBar(step: _lastStep + 1, onBack: () => Navigator.maybePop(ctx)),
                    Expanded(
                      child: _PublishSheet(
            initialChoice: choice ?? widget.workSlot?['choice'],
            title: _title.trim(),
            workLines: _summaryLines,
            morePlaces: _extraLocations.length > 1,
            onReview: () async {
              final step = await _openReview(ctx);
              if (step == null || !ctx.mounted) return;
              Navigator.pop(ctx);
              _edit(step, back: _EditBack.sheet);
            },
            datesSupported: _datesSupported,
            workStartKst:
                _startDate != null && !_timeNegotiable && _startTime != null
                    ? DateTime.utc(_startDate!.year, _startDate!.month, _startDate!.day, _startTime!.hour, _startTime!.minute)
                    : null,
            workEndKst: endKst,
            onEditSchedule: () {
              Navigator.pop(ctx);
              _edit(2, back: _EditBack.sheet);
            },
            forceFreeExhausted: freeLimitHit,
            fetchPassCounts: _fetchPassCounts,
            track: (e, p) => _trackPost(e, properties: p),
            trackFail: _trackFail,
            nationwideHint: hasNationwideHint(_titleCtrl.text, _descCtrl.text),
            nationwideOn: _isNationwide,
            onNationwideChanged: (v) {
              setState(() => _isNationwide = v);
              _trackPost('job_post_nationwide_toggle', properties: {'on': v});
            },
            fetchReachableWorkerCount:
                () =>
                    (_lat != 0 && _lng != 0)
                        ? JobService.fetchAvailableWorkersCount(
                          lat: _lat,
                          lng: _lng,
                          radiusM: 30000,
                        )
                        : Future.value(0),
            fetchUrgentWorkerCount:
                () =>
                    (_lat != 0 && _lng != 0)
                        ? JobService.fetchAvailableWorkersCount(
                          lat: _lat,
                          lng: _lng,
                        )
                        : Future.value(0),
            externalApplyEnabled: _externalApplyEnabled,
            aiReply: ai,
            aiMissing: [if (_externalApplyEnabled) '앱에서 지원받기', ..._aiMissing],
            aiUsable: _aiUsable,
            callChoice: _callChoice,
            callOn: _callOn,
            fetchPhoneQuota: _fetchPhoneQuota,
            onAriChanged: (v) {
              // 켜고 끈 순간만 남긴다 — 질문 글은 보내지 않는다
              if (v['enabled'] != _aiReply['enabled']) {
                _trackPost('job_post_ai_question_set', properties: {'on': v['enabled'] == true});
              }
              _aiChoice = v['enabled'] == true;
              _aiReply = v;
              ai.value = v;
              _scheduleDraftSave();
            },
            onCallChanged: (v) {
              _trackPost('job_post_ai_call_set', properties: {'on': v});
              _callChoice.value = v;
              _scheduleDraftSave();
            },
            onFill: () {
              Navigator.pop(ctx);
              _edit(_aiMissing.any((m) => m == '급여 금액') ? 3 : _lastStep, back: _EditBack.sheet);
            },
            onSaveDraft: widget.isRepost || widget.existingJob != null ? null : () async {
              if (!await _saveDraftConfirmed()) {
                if (ctx.mounted) await showAppSheet(ctx, title: '임시 저장하지 못했어요', message: '작성한 내용은 그대로예요. 다시 시도해 주세요.');
                return;
              }
              if (mounted && ctx.mounted && ModalRoute.of(ctx)?.isCurrent == true) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('임시 저장했어요. 공고는 아직 공개되지 않았어요.')));
              }
            },
            onFreeSubmit: () {
              Navigator.pop(ctx);
              if (_externalApplyEnabled) {
                _showError('외부 신청 연결은 바로 공개 공고에서만 사용할 수 있어요.');
                return;
              }
              publishAt = null;
              _submit(isPaid: false);
            },
            onPaidSubmit: (dt, selectedPassType) {
              Navigator.pop(ctx);
              publishAt = dt;
              _trackPost(
                'job_post_paid_publish_start',
                properties: {'pass_type': selectedPassType},
              );
              _submit(isPaid: true, passType: selectedPassType);
            },
            onUrgentSubmit: () {
              Navigator.pop(ctx);
              // 긴급호출은 항상 즉시 노출이다. 이전에 즉시게시 예약을 골랐다가
              // 시트를 다시 연 경우 남아 있던 예약시각을 재사용하면 안 된다.
              publishAt = null;
              _trackPost(
                'job_post_paid_publish_start',
                properties: {'pass_type': 'urgent'},
              );
              _submit(isPaid: true, passType: 'urgent');
            },
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ),
    );
  }

  /// 공개 방법 화면의 두 줄 요약 — 날짜가 많으면 줄여 쓰고 전부는 '공고 확인'에서 본다
  List<String> get _summaryLines {
    final days = _workDates;
    final when = _mode == 'dates' && days.length > 3 ? '${shortDays(days.take(2).toList())} 외 ${days.length - 2}일' : _daysText;
    return [
      if (_mode == 'repeat' && _isShortTerm) ...['$when · 총 ${days.length}일', '${_repeatLines.first} · $_peopleText'] else '$when · $_peopleText',
      [_timeText, formatJobPay('$_pay', _payType, includeType: true)].where((s) => s.isNotEmpty).join(' · '),
    ];
  }

  /// 아리 전화를 쓸 수 있는 사장님인지와 공개 방법별 남은 통화. 못 읽거나 안 열려 있으면 null(채팅으로만 묻는다)
  Future<Map<String, dynamic>?> _fetchPhoneQuota() async {
    try {
      final r = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/phone-interviews/me')).timeout(const Duration(seconds: 3));
      if (r.statusCode != 200) return null;
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      return d['available'] == true && d['quota'] is Map ? Map<String, dynamic>.from(d['quota'] as Map) : null;
    } catch (_) {
      return null;
    }
  }

  void _fillFromJob(Map<String, dynamic> job) {
    setState(() {
      _title = job['title'] ?? '';
      _titleCtrl.text = _title;
      _placeName = '';
      _category = job['category'] ?? '';
      _tasks = [];
      _majorCat = majorOfCategory(_category);
      _location = job['location'] ?? '';
      _locationCity = job['location_city'] ?? '';
      _lat = (job['lat'] as num?)?.toDouble() ?? 0.0;
      _lng = (job['lng'] as num?)?.toDouble() ?? 0.0;
      _extraLocations
        ..clear()
        ..addAll(
          (job['locations'] as List? ?? const []).whereType<Map>().map(
            (e) => JobLocation.fromJson(Map<String, dynamic>.from(e)),
          ),
        );
      _pay = int.tryParse(job['pay']?.toString() ?? '') ?? 0;
      _payType = job['pay_type'] ?? '일급';
      _payCtrl.text = _pay > 0 ? NumberFormat('#,###').format(_pay) : '';
      _fillDescription('${job['description'] ?? ''}');
      _startTime = _parseTime(job['start_time']);
      _endTime = _parseTime(job['end_time']);
      _timeNegotiable =
          job['is_time_negotiable'] == 1 || job['is_time_negotiable'] == true;
      _applyWeekdays(job['weekdays']?.toString());
      // 고른 날짜가 있던 공고는 그 날짜들, 아니면 시작~끝. 지난 날은 빠진다
      final raw = job['posting_dates'];
      final picked = raw is String ? jsonDecode(raw) : raw;
      _setDates(!_isShortTerm
          ? const []
          : picked is List
          ? picked.map((s) => DateTime.tryParse('$s')).nonNulls
          : _daysBetween(DateTime.tryParse('${job['start_date']}')?.toLocal(), DateTime.tryParse('${job['end_date']}')?.toLocal()));
      _rule = const ['all', 'any'].contains(job['attendance_rule']) ? job['attendance_rule'] : null;
      _isAlwaysOpen = job['is_always_open'] == 1 || job['is_always_open'] == true;
      _requiredCertsCtrl.text = job['required_certs']?.toString() ?? '';
      _welfareCtrl.text = job['welfare']?.toString() ?? '';
      _isSameDayPay = job['is_same_day_pay'] == 1;
      _allowPhoneApply = job['allow_phone_apply'] == 1 || job['allow_phone_apply'] == true;
      _locDetailCtrl.text = job['location_detail']?.toString() ?? '';
      _headcount = int.tryParse('${job['headcount'] ?? ''}') ?? 1;
      _breakMinutes = int.tryParse('${job['break_minutes'] ?? ''}');
      final photos = job['image_urls'];
      _pastPhotos = photos is List ? photos.length : 0;
      _filledFrom = '지난 공고';
    });
    _validatePay();
    _scheduleDraftSave();
  }

  String? _normalizedExternalApplyUrl() {
    final raw = _externalApplyUrlCtrl.text.trim();
    if (raw.isEmpty) return null;
    final withScheme =
        raw.startsWith(RegExp(r'https?://')) ? raw : 'https://$raw';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.trim().isEmpty) return null;
    return uri.toString();
  }

  void _scheduleDraftSave() {
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(const Duration(milliseconds: 450), _saveDraft);
  }

  Future<bool> _saveDraftConfirmed() async {
    try {
      return await _writeDraft();
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveDraft() async {
    await _writeDraft();
  }

  Map<String, dynamic> _draftMap() => {
      'v': 3,
      'q': _q,
      'title': _title,
      'tasks': _tasks,
      'category': _category,
      'majorCat': _majorCat,
      'location': _location,
      'placeName': _placeName,
      'locationCity': _locationCity,
      'lat': _lat,
      'lng': _lng,
      'locations': _extraLocations.map((l) => l.toJson()).toList(),
      'mode': _mode,
      'dates': _dates.map(toYmd).toList(),
      'repeatStart': _repeatStart == null ? null : toYmd(_repeatStart!),
      'repeatWeeks': _repeatWeeks,
      'skipHolidays': _skipHolidays,
      'rule': _rule,
      'startNow': _startNow,
      'weekdays': [..._weekdays],
      'negotiationText': _negotiationText,
      'startTime': _fmt24(_startTime),
      'endTime': _fmt24(_endTime),
      'timeNegotiable': _timeNegotiable,
      'payType': _payType,
      'pay': _pay,
      'isSameDayPay': _isSameDayPay,
      'allowPhoneApply': _allowPhoneApply,
      'description': _description,
      'externalApplyEnabled': _externalApplyEnabled,
      'externalApplyUrl': _externalApplyUrlCtrl.text.trim(),
      'isAlwaysOpen': _isAlwaysOpen,
      'requiredCerts': _requiredCertsCtrl.text.trim(),
      'welfare': _welfareCtrl.text.trim(),
      'locationDetail': _locDetailCtrl.text.trim(),
      'headcount': _headcount,
      'breakMinutes': _breakMinutes,
      if (_aiChoice != null) 'aiReply': {..._aiReply, 'enabled': _aiChoice},
      'ariCall': _callChoice.value,
  };

  Future<bool> _writeDraft() async {
    if (_submitted || widget.isRepost || widget.existingJob != null) return false;
    final hasDraft =
        _title.trim().isNotEmpty ||
        _category.isNotEmpty ||
        _location.isNotEmpty ||
        _pay > 0 ||
        _description.trim().isNotEmpty ||
        _externalApplyEnabled ||
        _externalApplyUrlCtrl.text.trim().isNotEmpty;
    final draftJson = jsonEncode(_draftMap());
    final prefs = await SharedPreferences.getInstance();
    if (_submitted) return false;
    if (!hasDraft) {
      await prefs.remove(_draftKey);
      return false;
    }
    return prefs.setString(_draftKey, draftJson);
  }

  /// 저장해 둔 내용 넣기(임시 저장·고치기 취소). 예전 다섯 단계에서 저장한 초안은 새 화면과 날짜 목록으로 옮긴다
  void _applyDraft(Map<String, dynamic> d) {
    final old = d['v'] is! int; // 다섯 단계 이전 초안에는 번호가 없다
    _title = d['title']?.toString() ?? '';
    _titleCtrl.text = _title;
    _category = d['category']?.toString() ?? '';
    _majorCat = d['majorCat']?.toString() ?? majorOfCategory(_category);
    _tasks = List<String>.from(d['tasks'] as List? ?? const []);
    _location = d['location']?.toString() ?? '';
    _placeName = d['placeName']?.toString() ?? '';
    _locationCity = d['locationCity']?.toString() ?? '';
    _lat = (d['lat'] as num?)?.toDouble() ?? 0;
    _lng = (d['lng'] as num?)?.toDouble() ?? 0;
    _extraLocations
      ..clear()
      ..addAll((d['locations'] as List? ?? const []).whereType<Map>().map(
        (e) => JobLocation.fromJson(Map<String, dynamic>.from(e)),
      ));
    _weekdays = List<String>.from(d['weekdays'] as List? ?? const []);
    _negotiationText = d['negotiationText']?.toString() ?? '';
    _negoCtrl.text = _negotiationText;
    if (old) {
      final short = d['isShortTerm'] as bool? ?? true;
      _mode = short ? 'dates' : d['longTermMode'] == '요일 협의' ? 'nego' : 'repeat';
      _repeatWeeks = short ? null : 0;
      _setDates(short ? _daysBetween(DateTime.tryParse('${d['startDate']}'), DateTime.tryParse('${d['endDate']}')) : const []);
    } else {
      _mode = d['mode']?.toString() ?? 'dates';
      _repeatStart = DateTime.tryParse('${d['repeatStart']}');
      _repeatWeeks = d['repeatWeeks'] as int?;
      _setDates((d['dates'] as List? ?? const []).map((s) => DateTime.tryParse('$s')).nonNulls);
    }
    _skipHolidays = d['skipHolidays'] == true;
    _rule = d['rule'] as String?;
    _startNow = d['startNow'] != false;
    _startTime = _parseTime(d['startTime']?.toString());
    _endTime = _parseTime(d['endTime']?.toString());
    _timeNegotiable = d['timeNegotiable'] == true;
    _payType = d['payType']?.toString() ?? '시급';
    _pay = d['pay'] as int? ?? 0;
    _payCtrl.text = _pay > 0 ? NumberFormat('#,###').format(_pay) : '';
    _isSameDayPay = d['isSameDayPay'] as bool? ?? false;
    _allowPhoneApply = d['allowPhoneApply'] == true;
    _description = d['description']?.toString() ?? '';
    _descCtrl.text = _description;
    _externalApplyEnabled = d['externalApplyEnabled'] as bool? ?? false;
    _externalApplyUrlCtrl.text = d['externalApplyUrl']?.toString() ?? '';
    _isAlwaysOpen = d['isAlwaysOpen'] as bool? ?? false;
    _requiredCertsCtrl.text = d['requiredCerts']?.toString() ?? '';
    _welfareCtrl.text = d['welfare']?.toString() ?? '';
    _locDetailCtrl.text = d['locationDetail']?.toString() ?? '';
    _headcount = d['headcount'] as int? ?? 1;
    _breakMinutes = d['breakMinutes'] as int?;
    if (d['aiReply'] is Map) {
      _aiReply = {..._aiReply, ...Map<String, dynamic>.from(d['aiReply'])};
      _aiChoice = _aiReply['enabled'] == true;
    }
    _callChoice.value = d['ariCall'] as bool?;
  }

  /// 지난 근무일은 넣지 않는다 — 그대로 두면 등록 때 서버가 PAST_WORK_DATE로 막는다
  void _setDates(Iterable<DateTime> days) =>
      _dates = ({for (final d in days) if (!dayOnly(d).isBefore(_today)) dayOnly(d)}.toList()..sort());

  static List<DateTime> _daysBetween(DateTime? a, DateTime? b) {
    if (a == null) return const [];
    final first = dayOnly(a), last = b == null || b.isBefore(a) ? first : dayOnly(b);
    return [for (var i = 0; i < 366 && !plusDays(first, i).isAfter(last); i++) plusDays(first, i)];
  }

  Future<void> _restoreDraft() async {
    if (widget.isRepost || widget.existingJob != null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final d = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _applyDraft(d));
      _validatePay();
      final q = d['q'] as int? ?? 0;
      // 번호 없는 옛 초안: 0 업종, 1 일, 2 근무지, 3 일정, 4 급여, 5 내용
      var to = d['v'] is int ? q.clamp(0, _lastStep) : const [0, 0, 1, 2, 3, _lastStep][q.clamp(0, 5)];
      // 그사이 날짜가 지났거나 새로 정할 것(여러 날 지원 조건)이 생겼으면 그 화면부터
      final hole = _firstIncomplete;
      if (hole != null && hole < to) to = hole;
      setState(() => _q = to);
    } catch (e) {
      // 복원 실패 시 초안을 지운다 — 사장님 입장에선 쓰던 게 사라진 것이다.
      _trackFail('draft_restore_failed', {'message': e.toString()});
      await prefs.remove(_draftKey);
    }
  }

  Future<void> _maybeOfferDraftRestore() async {
    if (widget.isRepost || widget.existingJob != null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty || !mounted) return;

    final shouldRestore = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder:
          (ctx) => AppSheetFrame(
            title: '작성 중인 공고가 있어요',
            closeButton: false,
            body: Text(
              '이전에 입력하던 내용을 이어서 작성할까요?',
              style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
            ),
            bodyPadding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            bottom: AppSheetFrame.actions(
              cancelLabel: '새로 시작',
              onCancel: () => Navigator.pop(ctx, false),
              confirmLabel: '이어서 작성',
              onConfirm: () => Navigator.pop(ctx, true),
            ),
          ),
    );

    if (shouldRestore != false) {
      await _restoreDraft();
    } else {
      await _clearDraft();
    }
  }

  Future<void> _clearDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_draftKey);
  }

  // ════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Theme(data: _boxInputs(Theme.of(context)), child: _scaffold());
  }

  /// 입력칸은 흰 바탕에 얇은 테두리(#2387 시안)
  static ThemeData _boxInputs(ThemeData theme) {
    OutlineInputBorder line(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: BorderSide(color: c, width: 1.5),
    );
    return theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        filled: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
        border: line(AppColors.border),
        enabledBorder: line(AppColors.border),
        focusedBorder: line(AppColors.primaryDark),
      ),
    );
  }

  Widget _scaffold() {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          _buildBody(),
          // 등록 시트를 닫은 뒤 이미지 업로드 포함 수 초가 걸린다.
          // 피드백이 없으면 실패한 줄 알고 뒤로 가버린다(C1).
          if (_isSubmitting) _submittingOverlay(),
        ],
      ),
    );
  }

  Widget _submittingOverlay() => Positioned.fill(
    child: AbsorbPointer(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                SizedBox(height: 14),
                Text(
                  '공고를 등록하고 있어요',
                  style: TextStyle(
                    fontSize: AppFontSize.body1,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '사진이 있으면 조금 걸릴 수 있어요',
                  style: TextStyle(fontSize: AppFontSize.meta, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// 안 채운 빈칸 줄('· 휴게시간: ')은 빼고 올린다
  static final _contactRe = RegExp(
      r'https?://\S+|www\.\S+|\S+@\S+\.\S+|0\d{1,2}[-.\s]?\d{3,4}[-.\s]?\d{4}');
  int get _aiDescLength =>
      _ownDesc.replaceAll(_contactRe, '').replaceAll(RegExp(r'\s+'), ' ').trim().length;

  /// AI 응대를 켜려면 더 채워야 할 것. 비면 켤 수 있다.
  List<String> get _aiMissing => [
    if (_pay <= 0) '급여 금액',
    if (_location.trim().isEmpty) '근무지',
    if (!_timeNegotiable && (_startTime == null || _endTime == null)) '근무 시간',
    if (_aiDescLength < 50) '설명 50자 이상',
  ];

  String get _ownDesc =>
      _description.split('\n').where((l) => !RegExp(r'^· [^:]+:\s*$').hasMatch(l)).join('\n').trim();

  /// 올라가는 설명. 따로 칸이 없는 것(함께 맡길 일, 계속 근무의 시작 시점)은 글로 붙인다 — 확인 화면에도 그대로 보인다
  String get _descForPost => [
    _ownDesc,
    if (_tasks.length > 1 && _tasks.any((t) => !'$_title\n$_ownDesc'.contains(t))) '하는 일: ${_tasks.join(' · ')}',
    if (!_isShortTerm) '근무 시작: ${_startNow ? '바로 시작' : '협의'}',
  ].where((s) => s.isNotEmpty).join('\n');

  /// 지난 공고 설명 넣기 — 앱이 붙였던 근무 시작 줄은 칸으로 되돌린다
  void _fillDescription(String text) {
    final line = RegExp(r'\n?근무 시작: (바로 시작|협의)$');
    _startNow = line.firstMatch(text)?.group(1) != '협의';
    _description = text.replaceFirst(line, '');
    _descCtrl.text = _description;
  }

  /// 위 줄 [닫기·뒤로] 화면 이름 'N / 5' + 다섯 칸 진행 막대. 공고 확인(공개 방법)에는 번호가 없다
  Widget _topBar({required int step, required VoidCallback onBack, bool close = false}) => Column(
    children: [
      SizedBox(
        height: 52,
        child: Row(
          children: [
            SizedBox(
              width: 56,
              child: IconButton(
                tooltip: close ? '닫기' : '이전 단계',
                onPressed: onBack,
                icon: Icon(close ? Icons.close_rounded : Icons.arrow_back_rounded, size: 24, color: AppColors.textPrimary),
              ),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(_stepNames[step], style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
              ),
            ),
            SizedBox(
              width: 56,
              child: step > _lastStep
                  ? null
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${step + 1} / 5', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600, color: AppColors.textBody)),
                    ),
            ),
          ],
        ),
      ),
      if (step <= _lastStep)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (var i = 0; i <= _lastStep; i++)
                Expanded(
                  child: Container(
                    height: 3,
                    margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
                    decoration: BoxDecoration(
                      color: i <= step ? AppColors.primaryDark : AppColors.border,
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _buildBody() {
    final reason = _reason(_q);
    final last = _q == _lastStep;
    final suspended = _suspension?.isSuspended ?? false;
    final sub = switch (_q) {
      1 => const Text('알바생이 찾아올 주소를 확인해 주세요.', style: AppTextStyles.body2),
      3 => Text.rich(
          TextSpan(children: [
            const TextSpan(text: '근무일 기준 최저시급 '),
            TextSpan(text: wonText(minWagePerHour), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ]),
          style: AppTextStyles.body2,
        ),
      _lastStep => const Text('모두 선택 사항이에요.', style: AppTextStyles.body2),
      _ => null,
    };
    return SafeArea(
      child: Column(
        children: [
          _topBar(step: _q, onBack: _prevQ, close: _q == 0 && !_editing),
          Expanded(
            child: SingleChildScrollView(
              controller: _contentScrollCtrl,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              child: FadeTransition(
                opacity: _fadeAnim,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_heads[_q].split('\n').map(keepWords).join('\n'), style: _headStyle),
                    if (sub != null) ...[const SizedBox(height: 4), sub],
                    const SizedBox(height: 16),
                    switch (_q) {
                      0 => _buildStart(),
                      1 => _buildPlace(),
                      2 => _buildSchedule(),
                      3 => _buildPay(),
                      _ => _buildDetail(),
                    },
                  ],
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            decoration: const BoxDecoration(color: AppColors.bgCard, boxShadow: AppShadows.bottomNav),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 못 넘어가는 이유 한 줄
                if (reason != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        keepWords(reason),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
                      ),
                    ),
                  ),
                AppPrimaryButton(
                  height: 54,
                  loading: _preparing,
                  onPressed: reason != null || (last && (!_suspLoaded || suspended)) ? null : _nextQ,
                  label: last && !_suspLoaded
                      ? '계정 확인 중…'
                      : last && suspended
                      ? '정지된 계정'
                      : _editing
                      ? '수정 마치고 돌아가기'
                      : _nextLabels[_q],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static final _headStyle = AppTextStyles.h2.copyWith(fontSize: 22, height: 1.35); // 24·800은 갤럭시에서 너무 컸다(12-07)
  static final _labelStyle = AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700);

  void _setPlace(JobLocation p, String name) {
    setState(() {
      _location = p.address;
      _locationCity = p.locationCity ?? '';
      _lat = p.lat;
      _lng = p.lng;
      _placeName = name;
      _extraLocations.removeWhere((l) => l.address == p.address);
    });
    _scheduleDraftSave();
  }

  // 0. 업종과 제목
  void _setMajor(String name) {
    if (name == _major) return; // 불러온 공고의 세부 직종은 같은 업종을 다시 눌러도 그대로 둔다
    setState(() {
      _category = _majorCat = name;
      _tasks = [];
    });
    _scheduleDraftSave();
  }

  Future<void> _pickPastJob() async {
    if (_recentJobs.length == 1) return _fillFromRecent(_recentJobs.first);
    final job = await Navigator.push(context, MaterialPageRoute(builder: (_) => const SelectPreviousJobScreen()));
    if (job != null && mounted) _fillFromRecent(job);
  }

  Widget _buildStart() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_filledFrom != null) ...[
        _tint(keepWords('$_filledFrom에서 불러온 내용을 확인해 주세요.')),
        const SizedBox(height: 16),
      ],
      MajorGrid(value: _major, onChanged: _setMajor),
      const SizedBox(height: 24),
      Text('공고 제목', style: _labelStyle),
      const SizedBox(height: 8),
      TextField(
        controller: _titleCtrl,
        textInputAction: TextInputAction.done,
        maxLength: 40, // 목록에서 잘리지 않는 길이
        onChanged: (v) {
          setState(() => _title = v.trim());
          _scheduleDraftSave();
        },
        style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg),
        decoration: const InputDecoration(hintText: '예) 잠실 팝업 행사스태프', counterText: ''),
      ),
      const SizedBox(height: 6),
      Text(
        keepWords(_major == '기타'
            ? '하는 일을 제목에 적어 주세요.'
            // '알바'처럼 짧은 제목은 막지 않고 예시만 — 무슨 일인지 보여야 지원한다
            : _title.isNotEmpty && _title.replaceAll(' ', '').length < 3
            ? '어디서 무슨 일인지 적어 주세요. 예) 카페 주말 홀서빙'
            : '어떤 일인지 제목에 적으면 찾기 쉬워요.'),
        style: AppTextStyles.body2,
      ),
      const SizedBox(height: 20),
      const Divider(height: 1, color: AppColors.border),
      const SizedBox(height: 8),
      // 지난번에 올린 공고가 있던 사장님은 불러오는 동안 자리를 잡아 둔다 — 누르려는 순간 아래로 밀리지 않게
      if (_recentJobs.isNotEmpty || _recentWait)
        PostRow(
          icon: Icons.history_rounded,
          title: '지난 공고 불러오기',
          onTap: _recentJobs.isEmpty ? null : _pickPastJob,
        ),
      PostRow(
        icon: Icons.document_scanner_outlined,
        title: '공고 사진으로 채우기',
        divider: _recentJobs.isNotEmpty || _recentWait,
        onTap: _photoDrafting ? null : _fillFromPhoto,
        trailing: _photoDrafting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
      ),
      PostRow(icon: Icons.help_outline_rounded, title: '공고 작성 도움과 광고 문의', divider: true, onTap: _openHelp),
    ],
  );

  /// 직접 쓰기 어려울 때 카톡으로 맡기기(2026-11-23 할 일판 #173)와 광고만 하기
  Future<void> _openHelp() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: '무엇을 도와드릴까요?',
      bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetTile(
            icon: Icons.chat_bubble_outline_rounded,
            title: '카카오톡으로 맡기기',
            subtitle: '구인 내용만 보내주시면 대신 올려드려요 · 첫 1건 무료',
            onTap: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(kakaoChannelChatUrl('app_post_job')), mode: LaunchMode.externalApplication);
            },
          ),
          if (adEntryOn.value)
            AppSheetTile(
              icon: Icons.campaign_outlined,
              title: '공고 대신 광고만 하고 싶어요',
              onTap: () {
                Navigator.pop(ctx);
                openAds(Navigator.of(context));
              },
            ),
        ],
      ),
    ),
  );

  // 1. 근무지
  Widget _buildPlace() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: _findPlace,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(border: Border.all(color: AppColors.border, width: 1.5), borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, size: 22, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_location.isEmpty)
                        Text(keepWords('주소 또는 건물명으로 검색'), style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary))
                      else ...[
                        Text(_location, style: AppTextStyles.body1),
                        if (_placeName.isNotEmpty) Text(_placeName, style: AppTextStyles.body2),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      _gpsButton(),
      if (_location.isEmpty) ...[
        if (_pastPlaces.isNotEmpty) const SizedBox(height: 8),
        for (final (i, j) in _pastPlaces.indexed)
          PostRow(
            icon: Icons.history_rounded,
            title: '${j['location']}',
            lines: const ['지난 근무지'],
            divider: i > 0,
            onTap: () => _setPlace(
              JobLocation(
                address: '${j['location']}',
                locationCity: '${j['location_city'] ?? ''}',
                lat: (j['lat'] as num).toDouble(),
                lng: (j['lng'] as num?)?.toDouble() ?? 0,
              ),
              '',
            ),
          ),
      ] else ...[
        if (_lat != 0 && _lng != 0) ...[
          const SizedBox(height: 12),
          JobMapPreview(lat: _lat, lng: _lng, height: 160),
          Builder(builder: (_) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearby());
            if (_nearby == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                keepWords(_nearbyFew
                    ? '근처 5km 활동 알바생 $_nearby명 · 이 근처는 알바생이 적어 지원이 늦을 수 있어요'
                    : '근처 5km 활동 알바생 $_nearby명'),
                style: AppTextStyles.body2,
              ),
            );
          }),
        ],
        const SizedBox(height: 20),
        _optional('상세 주소'),
        const SizedBox(height: 8),
        TextField(
          controller: _locDetailCtrl,
          maxLength: 100,
          onChanged: (_) => _scheduleDraftSave(),
          decoration: const InputDecoration(hintText: '건물명, 층, 만날 곳', counterText: ''),
        ),
        const Divider(height: 40, color: AppColors.border),
        _buildExtraLocations(),
      ],
    ],
  );

  Widget _optional(String label) => Text.rich(
    TextSpan(children: [TextSpan(text: '$label ', style: _labelStyle), const TextSpan(text: '(선택)')]),
    style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
  );

  Widget _tint(String text, {bool selected = false}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.md)),
    child: Text(text, style: AppTextStyles.body2.copyWith(
      color: selected ? AppColors.primaryDark : AppColors.textBody, fontWeight: FontWeight.w600)),
  );

  Future<void> _findPlace() async {
    final found = await _searchAddress();
    if (found == null || !mounted) return;
    final (picked, name) = found;
    // 좌표가 없으면 거리 필터에 안 걸려서 등록해도 근처 구직자에게 안 보인다 —
    // 실측(2026-09-13): 6월 이후 공고 566건 중 23건이 좌표 없이 등록됐다.
    if (!picked.hasGeo) {
      _trackFail('location_no_coordinates', {'scope': 'main', 'address': picked.address});
      // 좌표를 못 얻는 기기가 있다. '지금 있는 곳'은 GPS를 직접 쓰므로 그 경로를 안내한다.
      _showError('이 주소의 좌표를 찾지 못했어요.\n가게에 계시다면 «현재 위치로 찾기»를 눌러 주세요.');
      return;
    }
    _setPlace(picked, name);
  }

  /// 사진으로 채우기 — 사진에서 읽은 칸만 덮어쓴다(근무지·좌표는 그대로: 주소 검색으로 정해야 지도에 뜬다)
  Future<void> _fillFromPhoto() async {
    if (!await ensureAiConsent(context) || !mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '사진 고르기',
        bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetTile(
              icon: Icons.photo_camera_outlined,
              title: '사진 찍기',
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            AppSheetTile(
              icon: Icons.photo_library_outlined,
              title: '앨범에서 고르기',
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    // 세로로 긴 전단(800×2000 등)이 1600 높이에 눌려 글자가 뭉개지지 않게 높이는 넉넉히
    final x = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 1600, maxHeight: 4000);
    if (x == null || !mounted) return;
    setState(() => _photoDrafting = true);
    try {
      final cats = [for (final c in jobCategories) ...c.sub];
      final d = await AIJobDescriptionService.draftFromPhoto(File(x.path), cats);
      if (!mounted) return;
      var filled = 0;
      setState(() {
        if (d['title'] is String) { _title = d['title']; _titleCtrl.text = _title; filled++; }
        final cat = d['category']?.toString() ?? '';
        if (cat.isNotEmpty && majorOfCategory(cat).isNotEmpty) { _category = cat; _majorCat = majorOfCategory(cat); _tasks = []; filled++; }
        if (d['payType'] is String) { _payType = d['payType']; filled++; }
        if (d['pay'] is num) { _pay = (d['pay'] as num).toInt(); _payCtrl.text = NumberFormat('#,###').format(_pay); filled++; }
        final st = _parseTime(d['startTime']?.toString()), et = _parseTime(d['endTime']?.toString());
        if (st != null) { _startTime = st; filled++; }
        if (et != null) { _endTime = et; filled++; }
        final sd = DateTime.tryParse(d['startDate']?.toString() ?? ''), ed = DateTime.tryParse(d['endDate']?.toString() ?? '');
        if (sd != null) { _mode = 'dates'; _setDates(_daysBetween(sd, ed)); filled++; }
        if (d['headcount'] is num) { _headcount = (d['headcount'] as num).toInt(); filled++; }
        if (d['description'] is String) { _description = d['description']; _descCtrl.text = _description; filled++; }
      });
      _scheduleDraftSave();
      _trackPost('job_post_fill_from_photo');
      final photo = File(x.path);
      final room = _images.length < _kMaxImages;
      if (room) setState(() => _images.add(photo)); // 기본은 붙인다 — 알바생이 상세에서 그대로 본다
      final keep = await _askAttachFlyer(filled, photo, room);
      if (!mounted) return;
      if (room && !keep) setState(() => _images.remove(photo));
      _trackPost('job_post_flyer_attach', properties: {'attached': room && keep});
      setState(() => _filledFrom = '전단 사진');
      _validatePay();
      await _moveTo(0); // 읽은 내용을 처음부터 하나씩 확인
    } catch (e) {
      if (mounted) _showError(e is AIGenerationException ? e.message : '사진을 읽지 못했어요. 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _photoDrafting = false);
    }
  }

  /// 지난 공고로 모든 단계를 채우고 안내 — 이후 단계는 '다음'만 눌러 확인하면 된다
  void _fillFromRecent(Map<String, dynamic> job) {
    _fillFromJob(job);
    // 업종·제목·근무지는 그대로 — 날짜부터 확인(12-08 시안). 앞에 빈 것이 있으면 거기부터
    _moveTo(math.min(_firstIncomplete ?? 2, 2));
    _trackPost('job_post_fill_from_recent');
  }

  /// 사진을 읽은 뒤 — 채운 칸 수와 '이 그림도 공고에 붙일게요'(기본 켬)
  Future<bool> _askAttachFlyer(int filled, File photo, bool room) async {
    var keep = room;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: filled > 0 ? '전단에서 $filled칸을 채웠어요' : '사진에서 읽은 칸이 없어요',
          subtitle: '근무지와 빈 칸은 직접 확인해 주세요',
          body: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Image.file(photo, width: 56, height: 76, fit: BoxFit.cover, alignment: Alignment.topCenter, cacheWidth: 200),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('이 그림도 공고에 붙일게요', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(room ? '알바생이 공고 상세에서 자르지 않고 그대로 봐요' : '사진이 이미 $_kMaxImages장이라 붙일 수 없어요',
                          style: AppTextStyles.body2),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: keep,
                  activeTrackColor: AppColors.primaryDark,
                  onChanged: room ? (v) => setSheet(() => keep = v) : null,
                ),
              ],
            ),
          ),
          bottom: AppPrimaryButton(label: '확인', onPressed: () => Navigator.pop(ctx)),
        ),
      ),
    );
    return keep;
  }

  // 현재 위치(GPS)로 근무지 자동 채우기 — 주소 검색 마찰 제거
  Future<void> _useCurrentLocation() async {
    if (_gpsLoading) return;
    setState(() => _gpsLoading = true);
    try {
      final pos = await getCurrentLocation();
      if (pos == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('위치 권한을 켜주세요. 허용하면 현재 위치로 바로 채워져요.')),
          );
        }
        return;
      }
      String address = '';
      try {
        final marks = await placemarkFromCoordinates(
          pos.latitude,
          pos.longitude,
        );
        if (marks.isNotEmpty) address = _addressFromPlacemark(marks.first);
      } catch (_) {}
      if (address.isEmpty) address = '내 위치';
      if (!mounted) return;
      _setPlace(JobLocation(address: address, locationCity: _extractCity(address), lat: pos.latitude, lng: pos.longitude), '');
    } finally {
      if (mounted) setState(() => _gpsLoading = false);
    }
  }

  // 역지오코딩 Placemark → 한국 주소 문자열 (중복 제거)
  String _addressFromPlacemark(Placemark p) {
    final parts = <String>[
      p.administrativeArea ?? '',
      p.subAdministrativeArea ?? '',
      p.locality ?? '',
      p.subLocality ?? '',
      p.thoroughfare ?? '',
      p.subThoroughfare ?? '',
    ];
    final seen = <String>{};
    final out = <String>[];
    for (final raw in parts) {
      final s = raw.trim();
      if (s.isEmpty || s == 'null' || seen.contains(s)) continue;
      seen.add(s);
      out.add(s);
    }
    return out.join(' ');
  }

  Widget _gpsButton() => AppGrayButton(
    label: _gpsLoading ? '위치 찾는 중…' : '현재 위치로 찾기',
    icon: Icons.my_location_rounded,
    onPressed: _gpsLoading ? null : _useCurrentLocation,
    height: 48,
  );

  void _setHeadcount(int n) {
    setState(() => _headcount = n);
    _scheduleDraftSave();
  }

  Widget _headcountBox() => SizedBox(
        child: Row(
          children: [
            Expanded(
              child: Text(_perDay ? '하루 모집 인원' : '모집 인원', style: _labelStyle),
            ),
            IconButton(
              tooltip: '한 명 줄이기',
              onPressed: _headcount > 1 ? () => _setHeadcount(_headcount - 1) : null,
              icon: const Icon(Icons.remove_rounded, size: 20),
              style: IconButton.styleFrom(side: const BorderSide(color: AppColors.border)),
            ),
            SizedBox(
              width: 56,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '$_headcount'),
                  const TextSpan(text: '명'),
                ]),
                textAlign: TextAlign.center,
                style: AppTextStyles.h3.copyWith(fontSize: AppFontSize.titleLg),
              ),
            ),
            IconButton(
              tooltip: '한 명 늘리기',
              onPressed: _headcount < 99 ? () => _setHeadcount(_headcount + 1) : null,
              icon: const Icon(Icons.add_rounded, size: 20),
              style: IconButton.styleFrom(side: const BorderSide(color: AppColors.border)),
            ),
          ],
        ),
      );

  /// 주소 검색 → 좌표와 제목에 쓸 곳 이름(건물, 없으면 동)까지. 취소하면 null.
  /// 주 근무지와 추가 근무지가 같은 경로를 쓰도록 모아둔다.
  Future<(JobLocation, String)?> _searchAddress() async {
    // kpostal 의 callback 은 `void Function(Kpostal)` 이라 await 되지 않는다.
    // 여기에 async 콜백을 넘기고 안에서 locationFromAddress 를 await 했더니,
    // 그 사이 kpostal 이 navigator.pop 을 먼저 실행해 결과가 통째로 버려졌다
    // — 주소를 골라도 근무지가 안 채워져 "근무지를 입력해주세요"가 계속 뜬 원인.
    // geocoding 이 pop 애니메이션(~300ms)보다 느린 기기·회선에서만 재현돼
    // 일부 사장님만 겪었다(2026-09-12 client 670 문의).
    //
    // kpostal 은 pop 직전에 이미 좌표를 채워준다(kpostal.dart: await result.latLng).
    // 그 값을 그대로 받으면 중복 geocoding 도 사라지고 경쟁 조건도 없다.
    final result = await Navigator.push<Kpostal>(
      context,
      MaterialPageRoute(builder: (_) => KpostalView(useLocalServer: false)),
    );
    if (result == null) return null;

    double lat = result.kakaoLatitude ?? result.latitude ?? 0;
    double lng = result.kakaoLongitude ?? result.longitude ?? 0;

    // 기기 geocoder(iOS CLGeocoder / Android Geocoder)가 실패하는 기기가 있다.
    // 그때 좌표 0 으로 등록되면 거리 필터에 안 걸려 근처 구직자에게 영영 안 보인다
    // (실측 2026-09-13: 6월 이후 566건 중 23건). 서버의 카카오 REST 로 한 번 더 본다.
    if (lat == 0 || lng == 0) {
      final fromServer = await _geocodeOnServer(result.address);
      if (fromServer != null) {
        lat = fromServer.$1;
        lng = fromServer.$2;
      }
    }

    return (
      JobLocation(address: result.address, locationCity: _extractCity(result.address), lat: lat, lng: lng),
      result.buildingName.isNotEmpty ? result.buildingName : result.bname,
    );
  }

  Future<(double, double)?> _geocodeOnServer(String address) async {
    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/job/geocode?address=${Uri.encodeQueryComponent(address)}',
        ),
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return null;
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final lat = (d['lat'] as num?)?.toDouble();
      final lng = (d['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      return (lat, lng);
    } catch (_) {
      return null; // 구버전 서버엔 이 경로가 없다 — 조용히 기존 동작으로.
    }
  }

  Future<void> _addExtraLocation() async {
    if (_extraLocations.length >= _maxExtraLocations) return;
    final picked = (await _searchAddress())?.$1;
    if (picked == null || !mounted) return;

    // 좌표를 못 얻으면 거리 필터에 안 걸려서 추가해도 노출되지 않는다
    if (!picked.hasGeo) {
      _trackFail('location_no_coordinates', {
        'scope': 'extra',
        'address': picked.address,
      });
      _showError('이 주소의 좌표를 찾지 못했어요. 다른 주소로 검색해주세요.');
      return;
    }
    if (_extraLocations.any((l) => l.address == picked.address) ||
        picked.address == _location) {
      _showError('이미 추가된 근무지예요.');
      return;
    }
    setState(() => _extraLocations.add(picked));
    _scheduleDraftSave();
  }

  Widget _buildExtraLocations() {
    final canAdd = _extraLocations.length < _maxExtraLocations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '추가 근무지',
          style: TextStyle(
            fontSize: AppFontSize.body1,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        // 여기서 무료/유료로 막지 않는다 — 결제 선택은 맨 마지막 발행 시트라
        // 순서가 안 맞고, 입력 단계에서 결제 얘기를 꺼내면 이탈만 난다.
        // 입력·저장은 전부 받고 노출만 서버가 조절한다. 즉시게시로 전환하면
        // 추가한 근무지가 그대로 살아난다.
        const Text(
          '날짜·인원·급여가 같을 때만 추가해 주세요.\n주 근무지 포함 무료 2곳, 바로 공개 5곳까지 보여요.',
          style: TextStyle(fontSize: AppFontSize.body2, height: 1.45, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < _extraLocations.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              decoration: BoxDecoration(
                color: AppColors.bgMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  const Icon(Icons.place_outlined, size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _extraLocations[i].address,
                      style: const TextStyle(
                        fontSize: AppFontSize.body1,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: '${_extraLocations[i].address} 삭제',
                    child: IconButton(
                      tooltip: '근무지 삭제',
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () {
                        setState(() => _extraLocations.removeAt(i));
                        _scheduleDraftSave();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        AppGrayButton(
          label: canAdd ? '근무지 추가' : '최대 ${_maxExtraLocations + 1}곳까지 가능해요',
          icon: canAdd ? Icons.add_rounded : null,
          onPressed: canAdd ? _addExtraLocation : null,
        ),
      ],
    );
  }

  /// 지난 공고 근무지(좌표 있는 것, 겹치지 않게 둘까지) — 누르면 바로 채운다(12-08 시안 '저장된 근무지')
  List<Map<String, dynamic>> get _pastPlaces {
    final seen = <String>{};
    return [
      for (final j in _recentJobs)
        if ('${j['location'] ?? ''}'.isNotEmpty && (j['lat'] as num? ?? 0) != 0 && seen.add('${j['location']}')) j,
    ].take(2).toList();
  }

  // 2. 근무 일정
  void _setMode(String m) {
    if (m == _mode) return;
    setState(() => _mode = m);
    _scheduleDraftSave();
  }

  void _tapDay(DateTime day) {
    setState(() => _setDates(_dates.contains(day) ? _dates.where((d) => d != day) : [..._dates, day]));
    _scheduleDraftSave();
  }

  Future<void> _pickRepeatStart() async {
    final d = await pickDateSheet(
      context,
      title: '반복 시작일',
      firstDate: _today,
      lastDate: plusDays(_today, 270), // 12주를 더해도 서버가 받는 1년 안
      initial: _repeatFrom,
    );
    if (d == null || !mounted) return;
    setState(() => _repeatStart = dayOnly(d));
    _scheduleDraftSave();
  }

  Future<void> _pickRepeatWeeks() async {
    final n = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '얼마나 반복하나요?',
        bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i <= 12; i++)
              AppSheetTile(
                title: i == 0 ? '계속 · 종료일 없음' : '$i주',
                selected: _repeatWeeks == i,
                onTap: () => Navigator.pop(ctx, i),
              ),
          ],
        ),
      ),
    );
    if (n == null || !mounted) return;
    setState(() => _repeatWeeks = n);
    _scheduleDraftSave();
  }

  Widget _dropBox(String label, String value, VoidCallback onTap, {bool empty = false}) => Semantics(
    button: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        decoration: BoxDecoration(border: Border.all(color: AppColors.border, width: 1.5), borderRadius: BorderRadius.circular(AppRadius.md)),
        child: Row(
          children: [
            Text(label, style: AppTextStyles.body2),
            const SizedBox(width: 10),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  style: AppTextStyles.body1.copyWith(
                    fontWeight: empty ? FontWeight.w500 : FontWeight.w700,
                    color: empty ? AppColors.textSecondary : AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.expand_more_rounded, size: 20, color: AppColors.textSecondary),
          ],
        ),
      ),
    ),
  );

  Widget _weekdayRow() => Row(
    children: [
      for (final d in kWeekdays)
        Expanded(
          child: Semantics(
            button: true,
            selected: _weekdays.contains(d),
            label: '$d요일',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() => _weekdays.contains(d) ? _weekdays.remove(d) : _weekdays.add(d));
                _scheduleDraftSave();
              },
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: AnimatedContainer(
                  duration: AppMotion.fast,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _weekdays.contains(d) ? AppColors.primaryDark : AppColors.bgMuted,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text(
                    d,
                    style: AppTextStyles.body1.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _weekdays.contains(d) ? Colors.white : AppColors.textBody,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _buildSchedule() {
    final days = _workDates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_filledFrom != null) ...[
          _tint(keepWords([
            '$_filledFrom · $_title · ${formatJobPay('$_pay', _payType, includeType: true)}',
            if (_isShortTerm && days.isEmpty) '날짜를 새로 골라 주세요.' else '일정을 확인해 주세요.',
            if (_pastPhotos > 0) '사진 $_pastPhotos장은 상세 내용에서 다시 넣어 주세요.',
          ].join('\n'))),
          const SizedBox(height: 12),
        ],
        PostSegment<String>(
          items: const [('dates', '날짜 선택'), ('repeat', '매주 반복'), ('nego', '요일 협의')],
          value: _mode,
          onChanged: _setMode,
        ),
        const SizedBox(height: 10),
        Text(
          keepWords(switch (_mode) {
            'dates' => '하루 또는 며칠만 일할 때 날짜를 눌러요.',
            'repeat' => '같은 요일에 매주 일해요.',
            _ => '지원자와 이야기한 뒤 일할 요일을 정해요.',
          }),
          style: AppTextStyles.body2,
        ),
        const SizedBox(height: 12),
        if (_mode == 'dates') ...[
          PostingMonthCalendar(today: _today, selected: _dates, onTap: _tapDay),
          if (days.isNotEmpty) ...[const SizedBox(height: 10), _tint(shortDays(days), selected: true)],
        ] else if (_mode == 'repeat') ...[
          Text('매주 일할 요일', style: _labelStyle),
          const SizedBox(height: 8),
          _weekdayRow(),
          const SizedBox(height: 12),
          if (_repeatWeeks != 0) ...[
            _dropBox('시작일', shortDay(_repeatFrom), _pickRepeatStart),
            const SizedBox(height: 8),
          ],
          _dropBox(
            '반복 기간',
            _repeatWeeks == null ? '기간을 선택하세요' : _repeatWeeks == 0 ? '계속 · 종료일 없음' : '$_repeatWeeks주',
            _pickRepeatWeeks,
            empty: _repeatWeeks == null,
          ),
          if (_weekdays.isNotEmpty && _repeatWeeks != null && (_repeatWeeks == 0 || days.isNotEmpty)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    keepWords([_daysText, if (_isShortTerm) '총 ${days.length}일'].join(' · ')),
                    style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                  ),
                  if (_isShortTerm) Text(keepWords(_repeatLines.first), style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
                ],
              ),
            ),
          ],
          if ([for (final d in _repeatDays) if (isHoliday(d)) d] case final off when off.isNotEmpty) ...[
            const SizedBox(height: 4),
            PostCheck(
              label: keepWords('공휴일 ${off.length}일은 쉬어요  ${off.map((d) => '${d.month}/${d.day}').join(' · ')}'),
              value: _skipHolidays,
              onChanged: (v) {
                setState(() => _skipHolidays = v);
                _scheduleDraftSave();
              },
            ),
          ],
        ],
        if (!_isShortTerm) ...[
          const SizedBox(height: 20),
          Text('언제부터 일하나요?', style: _labelStyle),
          const SizedBox(height: 8),
          PostSegment<bool>(
            items: const [(true, '바로 시작'), (false, '시작일 협의')],
            value: _startNow,
            onChanged: (v) {
              setState(() => _startNow = v);
              _scheduleDraftSave();
            },
          ),
        ],
        if (_mode == 'nego') ...[
          const SizedBox(height: 20),
          _optional('희망 일정'),
          const SizedBox(height: 8),
          TextField(
            controller: _negoCtrl,
            onChanged: (v) {
              setState(() => _negotiationText = v);
              _scheduleDraftSave();
            },
            decoration: const InputDecoration(hintText: '예) 주 3일, 요일은 함께 정해요'),
          ),
        ],
        if (_perDay) ...[
          const SizedBox(height: 20),
          Text('하루만 지원해도 되나요?', style: _labelStyle),
          const SizedBox(height: 8),
          PostSegment<String>(
            items: const [('all', '모든 날 필수'), ('any', '하루만도 가능')],
            value: _rule,
            onChanged: (v) {
              setState(() => _rule = v);
              _scheduleDraftSave();
            },
          ),
        ],
        const SizedBox(height: 16),
        _headcountBox(),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('근무 시간', style: _labelStyle),
            PostCheck(
              label: '시간 협의',
              value: _timeNegotiable,
              onChanged: (v) {
                setState(() => _timeNegotiable = v);
                _scheduleDraftSave();
              },
            ),
          ],
        ),
        if (_timeNegotiable)
          // 12-14 제품(1500): 끝난 공고 중 시간 안 적은 공고 58%가 지원 0명 — 막지 않고 한 줄만
          Text(
            keepWords('지원자와 채팅으로 시간을 정해요. 시간을 적은 공고가 지원을 더 받아요.'
                '${_payType == '일급' ? ' 일급이라면 하루 몇 시간 기준인지 설명에 적어 주세요.' : ''}'),
            style: AppTextStyles.body2,
          )
        else
          Row(
            children: [
              Expanded(child: _timeBox('출근', _startTime, false)),
              const SizedBox(width: 8),
              Expanded(child: _timeBox('퇴근', _endTime, true)),
            ],
          ),
      ],
    );
  }

  Widget _timeBox(String label, TimeOfDay? t, bool end) {
    final next = end && t != null && _startTime != null && _toMin(t) <= _toMin(_startTime!);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => _showTimeSheet(end),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(border: Border.all(color: AppColors.border, width: 1.5), borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(keepWords(next ? '다음 날 $label' : label), style: AppTextStyles.body2),
              Text(
                t == null ? '선택' : koTime(t),
                style: AppTextStyles.h3.copyWith(color: t == null ? AppColors.textSecondary : AppColors.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTimeSheet(bool editEnd) async {
    final r = await pickPostTimeSheet(context, start: _startTime, end: _endTime, editEnd: editEnd && _startTime != null);
    if (r == null || !mounted) return;
    setState(() {
      _startTime = r.$1;
      _endTime = r.$2;
      if ((_breakMinutes ?? 0) >= _workMins()) _breakMinutes = null; // 근무보다 긴 휴게시간은 남기지 않는다
    });
    _scheduleDraftSave();
  }

  // 3. 급여
  Widget _buildPay() {
    final fmt = NumberFormat('#,###');
    final units = [('시급', '시급'), if (!_isShortTerm) ('월급', '월급'), ('일급', '일급'), ('주급', '주급'), ('협의', '협의')];
    final nego = isNegotiablePayType(_payType);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PostSegment<String>(
          items: units,
          value: _payType,
          onChanged: (t) {
            // 단위만 바꾼다 — '월급 금액 아닌가요?'를 보고 단위를 고치면 금액을 다시 쳐야 했다
            setState(() {
              _payType = t;
              if (t == '월급' || isNegotiablePayType(t)) _isSameDayPay = false;
            });
            _validatePay();
            _scheduleDraftSave();
          },
        ),
        const SizedBox(height: 12),
        if (nego)
          // 12-14 제품(1500): 급여 협의 공고 56%가 지원 0명 — 막지 않고 한 줄만
          Text(keepWords('급여는 지원자와 상의해서 정해요.\n급여를 적은 공고가 지원을 더 받아요.'), style: AppTextStyles.body2)
        else
          TextField(
            controller: _payCtrl,
            keyboardType: TextInputType.number,
            style: AppTextStyles.h1.copyWith(fontSize: AppFontSize.display),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              const CommaNumberInputFormatter(),
            ],
            decoration: InputDecoration(
              hintText: switch (_payType) {
                '월급' => '2,500,000',
                '주급' => '412,800',
                '시급' => fmt.format(minWagePerHour),
                _ => '100,000',
              },
              hintStyle: AppTextStyles.h1.copyWith(fontSize: AppFontSize.display, color: AppColors.textDisabled),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: _payLine(AppColors.border),
              enabledBorder: _payLine(AppColors.border),
              focusedBorder: _payLine(AppColors.primaryDark),
              suffixText: ' 원 / ${switch (_payType) { '시급' => '시간', '일급' => '일', '주급' => '주', _ => '월' }}',
              suffixStyle: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
              helperText: _hourlyFromDaily != null
                  ? '시급으로 ${fmt.format(_hourlyFromDaily)}원'
                  : _payType == '월급'
                  ? '월급은 최저 ${fmt.format(_minMonthlyPay())}원 이상${_minMonthlyPay() == minWagePerHour * 209 ? ' (주 40시간 기준)' : ' (고른 요일·시간 기준)'}'
                  : null,
              helperStyle: AppTextStyles.body2,
              helperMaxLines: 2,
            ),
            onChanged: (v) => _setPay(int.tryParse(v.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0),
          ),
        // ── 급여 단위 되묻기 (입력 자리에서)
        if (_payUnitMsg case final msg? when !_payUnitOk) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Expanded(child: Text(msg, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary))),
                AppTextLink('맞아요', onPressed: () => setState(() => _payUnitAckFor = '$_payType:$_pay')),
              ],
            ),
          ),
        ],
        // ── 같은 업종 급여 리포트 (SQL 통계 + Gemini 요약). 보조 행동이라 글자 링크 하나
        if (_category.isNotEmpty) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Transform.translate(
              offset: const Offset(-8, 0),
              child: AppTextLink('이 업종 다른 공고는 얼마 주나요? ›', onPressed: _openWageReport),
            ),
          ),
        ],
        if (!nego && _payType != '월급') ...[
          const SizedBox(height: 12),
          PostToggle(
            '당일 지급',
            '일이 끝난 날 바로 지급해요.',
            value: _isSameDayPay,
            onChanged: (v) {
              setState(() => _isSameDayPay = v);
              _scheduleDraftSave();
            },
          ),
        ],
      ],
    );
  }

  static UnderlineInputBorder _payLine(Color c) => UnderlineInputBorder(borderSide: BorderSide(color: c, width: 1.5));

  // 4. 상세 내용
  Widget _buildDetail() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('상세 내용', style: _labelStyle),
          AppTextLink(
            _isAIGenerating ? '아리가 쓰는 중…' : '아리가 대신 써 주기',
            icon: Icons.auto_awesome_outlined,
            onPressed: _isAIGenerating
                ? null
                : () async {
                    if (!await _loadAiQuota()) return;
                    // -1=무제한(pro), N>0=잔여, 0=소진
                    if (_aiQuotaRemaining != 0) {
                      _showAIDialog();
                    } else {
                      _showAiPaywall();
                    }
                  },
          ),
        ],
      ),
      TextField(
        controller: _descCtrl,
        maxLines: null,
        minLines: 5,
        keyboardType: TextInputType.multiline,
        textAlignVertical: TextAlignVertical.top,
        style: AppTextStyles.body1.copyWith(height: 1.6),
        decoration: const InputDecoration(hintText: '맡을 일과 준비물이 있다면 적어 주세요.'),
        onChanged: (v) {
          setState(() => _description = v);
          _scheduleDraftSave();
        },
      ),
      const SizedBox(height: 6),
      Text(
        keepWords([
          _aiDescLength >= 50 ? '아리가 지원자에게 먼저 질문할 수 있어요.' : '아리 질문은 설명 50자부터 가능해요. 지금 $_aiDescLength자예요.',
          if (_aiQuotaLoaded && _aiQuotaRemaining > 0) '아리가 대신 써 주기 이번 달 $_aiQuotaRemaining회 남음',
        ].join('\n')),
        style: AppTextStyles.body2,
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: Text(_perDay ? '하루 모집 인원' : '모집 인원', style: _labelStyle)),
          AppTextLink('$_headcount명 변경 ›', onPressed: () => _edit(2, back: _EditBack.detail)),
        ],
      ),
      const SizedBox(height: 12),
      _optional('매장 사진'),
      if (_pastPhotos > 0 && _images.isEmpty) ...[
        const SizedBox(height: 4),
        Text(keepWords('지난 공고 사진은 따라오지 않아요. 쓰려면 다시 넣어 주세요.'), style: AppTextStyles.body2),
      ],
      const SizedBox(height: 8),
      SizedBox(
        height: 80,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Semantics(
              button: true,
              label: '사진 추가',
              child: Material(
                color: AppColors.bgMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: _pickImages,
                  child: SizedBox(
                    width: 80,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        children: [
                          const Icon(Icons.photo_camera_outlined, size: 24, color: AppColors.textBody),
                          const SizedBox(height: 4),
                          Text('${_images.length} / $_kMaxImages', style: AppTextStyles.body2.copyWith(color: AppColors.textBody)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            for (final (i, f) in _images.indexed)
              _ImgThumb(
                Image.file(f, width: 80, height: 80, fit: BoxFit.cover),
                () => setState(() => _images.removeAt(i)),
              ),
          ],
        ),
      ),
      const Divider(height: 36, color: AppColors.border),
      // 사장님 41%가 채팅에 번호를 직접 적었다(30일) — 전화로 받고 싶은 사장님은 켜고, 지원 기록은 남긴다
      PostToggle(
        '전화로도 지원 받기',
        '알바생이 사장님에게 직접 전화할 수 있어요.',
        value: _allowPhoneApply,
        onChanged: (v) {
          setState(() => _allowPhoneApply = v);
          _scheduleDraftSave();
        },
      ),
      PostToggle(
        '별도 페이지로 지원 받기',
        '외부 지원은 아리가 응대할 수 없어요.',
        value: _externalApplyEnabled,
        onChanged: (v) {
          setState(() => _externalApplyEnabled = v);
          _scheduleDraftSave();
        },
      ),
      if (_externalApplyEnabled) ...[
        const SizedBox(height: 4),
        TextField(
          controller: _externalApplyUrlCtrl,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          onChanged: (_) {
            setState(() {});
            _scheduleDraftSave();
          },
          decoration: const InputDecoration(
            hintText: 'https://example.com/apply',
            helperText: '바로 공개 공고에서만 쓸 수 있어요',
            helperStyle: AppTextStyles.body2,
          ),
        ),
      ],
      const SizedBox(height: 8),
      PostRow(
        icon: Icons.tune_rounded,
        title: '더 정하기',
        lines: const ['휴게시간 · 자격요건 · 복리후생'],
        divider: true,
        onTap: _openMore,
      ),
    ],
  );

  void _setPay(int n) {
    setState(() => _pay = n);
    _validatePay();
    _scheduleDraftSave();
  }

  Future<void> _openWageReport() async {
    if (_subscriptionPlan == null) {
      final go = await showAppSheet(
        context,
        title: '구독하면 볼 수 있어요',
        message: '같은 업종·지역 공고들이 얼마를 주는지, 지원이 많은 공고는 얼마였는지 보여 드려요.',
        confirmLabel: '구독 플랜 보기',
        cancelLabel: '닫기',
      );
      if (go && mounted) Navigator.pushNamed(context, '/subscribe', arguments: 'post_wage_report');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WageReportScreen(
          category: _category,
          locationCity: _locationCity.isNotEmpty ? _locationCity : null,
          payType: _payType,
          currentPay: _pay > 0 ? _pay : null,
          hours: (_workMins() / 60).round().clamp(1, 24),
        ),
      ),
    );
  }

  /// 일급을 근무시간으로 나눈 시급 — 시간이 정해진 일급일 때만
  int? get _hourlyFromDaily =>
      _payType == '일급' && _pay > 0 && !_timeNegotiable && _startTime != null && _endTime != null && _workMins() > 0
          ? (_pay * 60 / (_workMins() - (_breakMinutes ?? 0)).clamp(1, 1440)).round()
          : null;

  /// 공개 방법에서 여는 '공고 확인' — 올라갈 내용 전부. 줄을 누르면 고칠 화면 번호를 돌려준다
  Future<int?> _openReview(BuildContext context) => showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      Widget row(IconData icon, int step, String title, List<String> lines, {int maxLines = 3}) => PostRow(
        icon: icon,
        title: title,
        lines: lines,
        maxLines: maxLines,
        divider: step > 0,
        onTap: () => Navigator.pop(ctx, step),
      );
      final desc = _descForPost;
      return AppSheetFrame(
        title: '공고 확인',
        subtitle: '바꾸고 싶은 항목을 눌러 수정하세요.',
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            row(Icons.work_outline_rounded, 0, _title, [_category == _major || _major.isEmpty ? _category : '$_major · $_category']),
            row(Icons.place_outlined, 1, _location, [
              [_placeName, _locDetailCtrl.text.trim()].where((s) => s.isNotEmpty).join(' · '),
              if (_extraLocations.isNotEmpty) '추가 근무지 ${_extraLocations.length}곳',
            ]),
            row(Icons.calendar_month_outlined, 2, _daysText, _scheduleLines, maxLines: 40),
            row(Icons.payments_outlined, 3, [formatJobPay('$_pay', _payType, includeType: true), if (_isSameDayPay) '당일 지급'].join(' · '), const []),
            row(Icons.notes_rounded, 4, '상세 내용', [
              desc.isEmpty ? '상세 설명 없음' : desc,
              if (_images.isNotEmpty) '공고 사진 ${_images.length}장',
              if (_requiredCertsCtrl.text.trim().isNotEmpty) '자격요건 · ${_requiredCertsCtrl.text.trim()}',
              if (_welfareCtrl.text.trim().isNotEmpty) '복리후생 · ${_welfareCtrl.text.trim()}',
              if (!_isShortTerm && _isAlwaysOpen) '상시 모집',
              if (_externalApplyEnabled) '별도 페이지에서 지원받기' else if (_allowPhoneApply) '전화로도 지원받기',
            ], maxLines: 6),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _openFullPreview,
              icon: const Icon(Icons.visibility_outlined, size: 20),
              label: const Text('알바생 화면 미리보기'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
          ],
        ),
        bottom: AppPrimaryButton(label: '공개 방법으로 돌아가기', onPressed: () => Navigator.pop(ctx)),
      );
    },
  );

  /// 꼭 정하지 않아도 되는 것 — 휴게시간·자격요건·복리후생·상시 모집
  Future<void> _openMore() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void put(VoidCallback f) {
            setState(f);
            set(() {});
            _scheduleDraftSave();
          }

          return Theme(
            data: _boxInputs(Theme.of(ctx)),
            child: AppSheetFrame(
            title: '더 정하기',
            closeTooltip: '닫기',
            onClose: () => Navigator.pop(ctx),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_workMins() > 0) ...[
                  Text('휴게시간', style: _labelStyle),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (m, label) in const [(null, '미입력'), (0, '없음'), (30, '30분'), (60, '60분'), (90, '90분')])
                        if ((m ?? 0) < _workMins())
                          PostChip(label: label, selected: _breakMinutes == m, onTap: () => put(() => _breakMinutes = m)),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Text('자격요건', style: _labelStyle),
                const SizedBox(height: 8),
                TextField(
                  controller: _requiredCertsCtrl,
                  maxLength: 500,
                  onChanged: (_) => put(() {}),
                  decoration: const InputDecoration(hintText: '예) 건설업 이수증, 경력 1개월', counterText: ''),
                ),
                const SizedBox(height: 16),
                Text('복리후생', style: _labelStyle),
                const SizedBox(height: 8),
                TextField(
                  controller: _welfareCtrl,
                  maxLength: 500,
                  onChanged: (_) => put(() {}),
                  decoration: const InputDecoration(hintText: '예) 4대보험, 식대 별도', counterText: ''),
                ),
                const SizedBox(height: 8),
                if (!_isShortTerm)
                  PostToggle('상시 모집', '종료일 없이 계속 모집해요', value: _isAlwaysOpen, onChanged: (v) => put(() => _isAlwaysOpen = v)),
              ],
            ),
            bottom: AppPrimaryButton(label: '완료', onPressed: () => Navigator.pop(ctx)),
          ));
        },
      ),
    );
  }

  Future<void> _showAiPaywall() async {
    final go = await showAppSheet(
      context,
      title: '이번 달 횟수를 다 썼어요',
      message: '다음 충전: $_aiQuotaResetText\n무제한 플랜은 횟수 제한 없이 쓸 수 있어요.',
      confirmLabel: '구독 플랜 보기',
      cancelLabel: '닫기',
    );
    if (go && mounted) Navigator.pushNamed(context, '/subscribe', arguments: 'post_ai_quota');
  }

  Future<void> _showAIDialog() async {
    if (_title.trim().isEmpty ||
        _location.isEmpty ||
        (_pay <= 0 && !isNegotiablePayType(_payType))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('제목, 지역, 급여를 먼저 입력해주세요')));
      return;
    }
    if (!await ensureAiConsent(context) || !mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
    setState(() => _isAIGenerating = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (ctx) => AIJobDescriptionWidget(
              title: _titleCtrl.text.trim(),
              category: _category,
              location: _location,
              payType: _payType,
              pay: isNegotiablePayType(_payType) ? 0 : _pay,
              workingTime:
                  _timeNegotiable
                      ? '시간 협의'
                      : (_startTime != null && _endTime != null)
                      ? '${_startTime!.format(ctx)} ~ ${_endTime!.format(ctx)}'
                      : null,
              weekdays: _isShortTerm ? null : _weekdays,
              companyName: companyName.isNotEmpty ? companyName : null,
              managerName: managerName.isNotEmpty ? managerName : null,
              managerPhone: managerPhone.isNotEmpty ? managerPhone : null,
              isShortTerm: _isShortTerm,
              onGenerated: (text) async {
                await _loadAiQuota();
                if (!mounted) return;
                setState(() {
                  _description = text;
                  _descCtrl.text = text;
                  _isAIGenerating = false;
                });
                if (ctx.mounted) Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _subscriptionPlan == null
                          ? '이번 달 무료 작성 1회를 사용했습니다.'
                          : '공고문이 적용되었습니다.',
                    ),
                    backgroundColor: AppColors.success,
                  ),
                );
              },
            ),
    );
    if (mounted && _isAIGenerating) setState(() => _isAIGenerating = false);
  }
}

// ════════════════════════════════════════════════════════
//  공통 위젯
// ════════════════════════════════════════════════════════
class _ImgThumb extends StatelessWidget {
  final Widget img;
  final VoidCallback onRemove;
  const _ImgThumb(this.img, this.onRemove);
  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Container(
        width: 80,
        height: 80,
        margin: const EdgeInsets.only(right: 8),
        child: ClipRRect(borderRadius: BorderRadius.circular(AppRadius.sm), child: img),
      ),
      // 탭 영역 44×44 확보. Stack이 clipBehavior:none이라 바깥으로 빼면 히트테스트가
      // 안 먹으므로, 히트박스는 썸네일 안쪽(right:8 = 이미지 우측 끝)에 둔다.
      Positioned(
        right: 8,
        top: 0,
        child: Semantics(
          button: true,
          label: '사진 삭제',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onRemove,
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Align(
                alignment: Alignment.topRight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.textSecondary,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close, size: 14, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _LaborNotice extends StatefulWidget {
  @override
  State<_LaborNotice> createState() => _LaborNoticeState();
}

class _LaborNoticeState extends State<_LaborNotice> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Column(
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: '공고를 올리면 채용 준수사항에 동의합니다, 자세히 보기',
          child: GestureDetector(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  const Icon(Icons.shield_outlined, size: 14, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '공고를 올리면 채용 준수사항에 동의합니다',
                      style: TextStyle(fontSize: AppFontSize.meta, color: AppColors.textSecondary),
                    ),
                  ),
                  Icon(
                    _open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: AppColors.textSecondary,
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open) ...[
          const Divider(height: 1, color: AppColors.border),
          ListTile(
            dense: true,
            leading: const Icon(Icons.gavel_rounded, size: 16, color: AppColors.primaryDark),
            title: const Text('최저임금법 준수', style: TextStyle(fontSize: AppFontSize.meta)),
            subtitle: Text(
              '시급 ${wonText(minWageOn())} 이상${minWageOn(DateTime(DateTime.now().year + 1)) > minWageOn() ? ' · 내년 ${wonText(minWageOn(DateTime(DateTime.now().year + 1)))}' : ''}',
              style: TextStyle(fontSize: AppFontSize.caption),
            ),
            trailing: const Icon(Icons.chevron_right, size: 14),
            onTap:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => PolicyDetailScreen(
                          filePath: 'assets/policies/wage_policy.md',
                          title: '최저임금법',
                        ),
                  ),
                ),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.schedule_rounded, size: 16, color: AppColors.primaryDark),
            title: const Text('근로기준법 준수', style: TextStyle(fontSize: AppFontSize.meta)),
            subtitle: const Text(
              '근무시간·휴게시간 법적 기준 준수',
              style: TextStyle(fontSize: AppFontSize.caption),
            ),
            trailing: const Icon(Icons.chevron_right, size: 14),
            onTap:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => PolicyDetailScreen(
                          filePath: 'assets/policies/labor_policy.md',
                          title: '근로기준법',
                        ),
                  ),
                ),
          ),
          ListTile(
            dense: true,
            leading: const Icon(
              Icons.verified_user_rounded,
              size: 16,
              color: AppColors.primaryDark,
            ),
            title: const Text('고용차별 금지', style: TextStyle(fontSize: AppFontSize.meta)),
            subtitle: const Text(
              '성별·연령·외모 등 차별 금지',
              style: TextStyle(fontSize: AppFontSize.caption),
            ),
            trailing: const Icon(Icons.chevron_right, size: 14),
            onTap:
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (_) => PolicyDetailScreen(
                          filePath: 'assets/policies/equality_policy.md',
                          title: '고용차별 금지',
                        ),
                  ),
                ),
          ),
        ],
      ],
    ),
  );
}

// ════════════════════════════════════════════════════════
//  등록 방식 바텀시트
// ════════════════════════════════════════════════════════
class _PublishSheet extends StatefulWidget {
  /// 이용권 잔여 조회(구독 기간 제공량 포함). null이면 조회 실패(= "0개"와 구분해야 함).
  final Future<({int instant, int instant7, int urgent})?> Function() fetchPassCounts;
  final Future<int> Function() fetchReachableWorkerCount;
  final Future<int> Function() fetchUrgentWorkerCount;

  /// 숙식·기숙사·셔틀 키워드가 잡혔을 때만 전국 노출 카드를 띄운다.
  final bool nationwideHint;
  final bool nationwideOn;
  final ValueChanged<bool> onNationwideChanged;
  final VoidCallback onFreeSubmit;
  final void Function(DateTime?, String) onPaidSubmit;
  final VoidCallback onUrgentSubmit;
  final bool externalApplyEnabled;
  /// 여러 날 공고를 서버가 받는지 — 결제 직전에 한 번 더 확인한다
  final Future<bool> Function(BuildContext) datesSupported;
  /// 아리 질문 값(서버로 가는 모양 그대로) · 켜기 전에 채울 것 · 지금 고른 공개 방법으로 쓸 수 있는지
  final ValueNotifier<Map<String, dynamic>> aiReply;
  final List<String> aiMissing;
  final ValueNotifier<bool> aiUsable;
  /// 전화면접 우선을 사장님이 직접 켜거나 끈 값 · 화면에 보이는 결과(그대로 보낸다)
  final ValueNotifier<bool?> callChoice;
  final ValueNotifier<bool> callOn;
  final Future<Map<String, dynamic>?> Function() fetchPhoneQuota;
  final ValueChanged<Map<String, dynamic>> onAriChanged;
  final ValueChanged<bool> onCallChanged;
  final VoidCallback onFill;
  final VoidCallback onReview;
  final Future<void> Function()? onSaveDraft;
  /// 근무 시작(KST 벽시계). 무료 공개가 이보다 늦으면 미리 알려준다. 장기 공고는 null
  final DateTime? workStartKst;
  final DateTime? workEndKst;
  final VoidCallback onEditSchedule;
  /// 공고 제목과 두 줄 요약(날짜·인원 / 시간·급여)
  final String title;
  final List<String> workLines;
  /// 추가 근무지가 둘 이상 — 무료로는 다 안 보인다
  final bool morePlaces;
  /// 서버가 FREE_LIMIT_REACHED로 막아 다시 연 경우 — 조회값과 상관없이 2a/2b로
  final bool forceFreeExhausted;
  final void Function(String event, Map<String, dynamic> props) track;
  final void Function(String reason, Map<String, dynamic> extra) trackFail;
  final String? initialChoice;
  const _PublishSheet({
    this.initialChoice,
    required this.datesSupported,
    required this.aiReply,
    required this.aiMissing,
    required this.aiUsable,
    required this.callChoice,
    required this.callOn,
    required this.fetchPhoneQuota,
    required this.onAriChanged,
    required this.onCallChanged,
    required this.onFill,
    required this.onReview,
    required this.title,
    this.morePlaces = false,
    this.onSaveDraft,
    this.workStartKst,
    required this.workEndKst,
    required this.onEditSchedule,
    required this.workLines,
    this.forceFreeExhausted = false,
    required this.fetchPassCounts,
    required this.fetchReachableWorkerCount,
    required this.fetchUrgentWorkerCount,
    required this.nationwideHint,
    required this.nationwideOn,
    required this.onNationwideChanged,
    required this.onFreeSubmit,
    required this.onPaidSubmit,
    required this.onUrgentSubmit,
    required this.track,
    required this.trackFail,
    this.externalApplyEnabled = false,
  });
  @override
  State<_PublishSheet> createState() => _PublishSheetState();
}

// 가격 V4 시안(12-05): 게시 방법을 고르고 그 자리에서 결제한다(이용권 구매 화면으로 넘어가지 않는다).
//  1a 무료 남음 — 무료(실제 공개 시각) · 바로 공개 8,900원. 근무 이틀 안이면 바로 공개를 골라 둔다
//  1b 이용권·구독으로 결제 없이 바로 공개 가능 — '이용권 1장으로 바로 공개'
//  2a 무료 다 씀 — 많이 올리는 사장님 9,900 · 바로 공개 한 번 · 급하게 구하는 사장님 39,900 (상시 모집이면 9,900)
//  2b 무료 다 씀 + 근무 이틀 안 — 39,900을 골라 둔다. '단건이면 44,500원'은 이번 달 4번 이상 산 사장님만
// 옛 7일권·긴급 호출은 가진 사람에게만 보인다(판매 끝, 쓰기만).
class _PublishSheetState extends State<_PublishSheet> {
  bool _isScheduled = false;
  DateTime? _scheduledDate;
  TimeOfDay? _scheduledTime;

  // 시트가 조회를 소유한다. 부모에서 await하면 시트가 뜨기까지 최대 8초+ 걸린다.
  int _paidPassCount = 0;
  int _sevenDayPassCount = 0;
  int _urgentPassCount = 0;
  int? _reachableWorkersCount;
  int? _urgentWorkersCount;
  bool _passCountLoading = true;
  int _countRequest = 0;
  bool _passCountFailed = false;
  BillingSummary? _summary;
  Map<String, dynamic>? _phone; // 공개 방법별 남은 아리 전화. null이면 채팅으로만
  // 늦게 확인된 결제(iOS 지난 거래·PortOne 늦은 paid)가 지급되면 가진 이용권을 다시 읽는다
  late final PlanCheckout _checkout = PlanCheckout(source: 'publish_sheet', onRecovered: () {
    if (mounted) _loadCounts();
  });
  bool _paying = false;
  bool _acted = false;
  bool _viewTracked = false;

  /// 유료 구매는 직접 선택한 경우에만 활성화한다.
  String? _choice;

  /// 처음부터 골라져 있던 방법 — 작은 화면에서도 첫 줄에 보이게 맨 위에 둔다(누를 때마다 자리가 바뀌지 않게 고정)
  String? _firstChoice;

  final ScrollController _scrollCtrl = ScrollController();

  void _pendingChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    PlanCheckout.pending.addListener(_pendingChanged);
    _checkout.start();
    _loadCounts();
    widget
        .fetchReachableWorkerCount()
        .then((c) {
          if (mounted) setState(() => _reachableWorkersCount = c);
        })
        .catchError((_) {});
    widget
        .fetchUrgentWorkerCount()
        .then((c) {
          if (mounted) setState(() => _urgentWorkersCount = c);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    widget.track('publish_sheet_close', {
      'reason': _acted ? 'submit' : 'dismiss',
      'state': _state,
      'choice': _choice,
    });
    PlanCheckout.pending.removeListener(_pendingChanged);
    _checkout.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool get _workSoon => workWithinTwoDays(widget.workStartKst, kstNow());
  bool get _hasSubscription => _summary?.subscription != null;
  bool get _unlimitedInstant => _paidPassCount == -1 || (_summary?.subscription?.unlimitedInstant ?? false);
  bool get _paidOk => !_passCountFailed && (_paidPassCount > 0 || _unlimitedInstant);
  bool get _freeExhausted {
    final s = _summary;
    if (s == null) return widget.forceFreeExhausted;
    return s.freeExhausted || (widget.forceFreeExhausted && !s.freeUnlimited);
  }

  String get _state => publishSheetState(
    freeExhausted: _freeExhausted,
    canInstantWithoutPay: _paidOk,
    workSoon: _workSoon,
  );

  bool get _late => delayedPostTooLate(startKst: widget.workStartKst, endKst: widget.workEndKst, nowKst: kstNow());
  bool get _allowsFree => !_freeExhausted && !_late && !widget.externalApplyEnabled;
  bool _openingPlans = false;

  Future<void> _plans() async {
    if (_openingPlans || _paying || _late) return;
    _openingPlans = true;
    try {
      widget.track('subscription_offer_tap', {'source': 'post_free_limit', 'state': _state});
      await Navigator.pushNamed(context, '/subscribe', arguments: 'post_free_limit');
      if (!mounted) return;
      _choice = null;
      await _loadCounts();
    } finally {
      _openingPlans = false;
    }
  }

  Future<void> _loadCounts({bool retryPrice = false}) async {
    if (retryPrice && (_paying || _passCountLoading)) return;
    final request = ++_countRequest;
    setState(() {
      _passCountLoading = true;
      _passCountFailed = false;
    });
    final passFuture = widget.fetchPassCounts();
    final summaryFuture = BillingService.fetchSummary();
    final phoneFuture = widget.fetchPhoneQuota();
    final r = await passFuture;
    final s = await summaryFuture;
    final phone = await phoneFuture; // 버튼이 켜진 뒤 전화·채팅 표시가 바뀌지 않게 같이 기다린다
    if (!mounted || request != _countRequest) return;
    setState(() {
      _summary = s;
      _phone = phone;
      _passCountLoading = false;
      if (r == null) {
        _passCountFailed = true;
      } else {
        _paidPassCount = r.instant;
        _sevenDayPassCount = r.instant7;
        _urgentPassCount = r.urgent;
      }
      // 가격만 다시 확인할 때는 원래 선택과 카드 순서를 유지한다.
      if (!retryPrice || (_choice != 'instant' && !(_choice == 'free' && _allowsFree))) {
        _choice = publishDefaultChoice(
          allowFree: _allowsFree, canInstantWithoutPay: _paidOk,
          initialChoice: widget.initialChoice,
        );
        _firstChoice = _choice;
      }
    });
    _syncAi();
    _checkout.loadStorePrices(s.forSale).then((_) {
      if (mounted) setState(() {});
    });
    if (!_viewTracked) {
      _viewTracked = true;
      final props = {
        'state': _state,
        'choice': _choice,
        'has_pass': _paidOk,
        'work_soon': _workSoon,
        'free_used': s.freeUsed,
        'free_limit': s.freeLimit,
        'legacy_summary': s.fromLegacy,
      };
      widget.track('publish_sheet_view', props);
      if (_freeExhausted) {
        widget.track('free_limit_view', {...props, 'source': widget.forceFreeExhausted ? 'server_reject' : 'publish_sheet'});
      }
    }
  }

  String get _scheduledLabel {
    if (_scheduledDate == null || _scheduledTime == null) return '날짜·시간 선택';
    return '${DateFormat('M월 d일', 'ko_KR').format(_scheduledDate!)} '
        '${_scheduledTime!.hour.toString().padLeft(2, '0')}:${_scheduledTime!.minute.toString().padLeft(2, '0')}';
  }

  bool get _canConfirm =>
      !_isScheduled || (_reservedAt?.isAfter(publishNowForTest ?? DateTime.now()) ?? false);

  DateTime? get _reservedAt {
    if (!_isScheduled || _scheduledDate == null || _scheduledTime == null) return null;
    return DateTime(
      _scheduledDate!.year, _scheduledDate!.month, _scheduledDate!.day,
      _scheduledTime!.hour, _scheduledTime!.minute,
    );
  }

  String? get _timingError {
    final canReserve = (_choice == 'instant' && _paidOk) || _choice == 'instant_7d';
    if (_choice == 'free' && _late) return '무료 공개가 근무 시작보다 늦어요. 일정을 바꾸거나 바로 공개를 골라 주세요.';
    return publishTimingError(
      nowKst: kstNow(),
      endKst: widget.workEndKst,
      choice: _choice,
      scheduledKst: canReserve ? _reservedAt?.toUtc().add(const Duration(hours: 9)) : null,
    );
  }

  // 예약 시각을 로컬 DateTime으로 명시적 생성
  //         → _submit()에서 .toUtc()로 변환되므로 여기선 로컬로 넘겨야 함
  void _exec(String passType) {
    // 버튼을 그린 뒤에도 시간이 흐르므로 이용권을 쓰는 순간 다시 확인한다.
    if (_choice != passType || !_canConfirm || _timingError != null) {
      setState(() {});
      return;
    }
    _acted = true;
    widget.onPaidSubmit(_reservedAt, passType);
  }

  /// 시트 안에서 결제 → 지급 확인 뒤 [then]으로 바로 올린다. 취소·실패면 시트에 그대로 남아 다른 방법을 고를 수 있다.
  Future<void> _pay(PlanProduct p, VoidCallback then) async {
    if (_paying || _passCountLoading || _choice != 'instant' || _paidOk ||
        _passCountFailed || _summary?.pass != p || _checkout.confirmedPrice(p) == null) {
      return;
    }
    if (PlanCheckout.isPending(p.id)) {
      await showAppSheet(context, title: pendingPurchaseLabel, message: notPaidYetMessage);
      return;
    }
    setState(() => _paying = true);
    if (!await widget.datesSupported(context) || !mounted) {
      if (mounted) setState(() => _paying = false);
      return;
    }
    if (_passCountLoading || _summary?.pass != p || _paidOk || _choice != 'instant') {
      setState(() => _paying = false);
      return;
    }
    widget.track('job_post_payment_start', {'product': p.id, 'state': _state});
    final r = await _checkout.buy(context, p);
    if (!mounted) return;
    setState(() => _paying = false);
    if (r == CheckoutResult.success) {
      widget.track('job_post_payment_success', {'product': p.id, 'state': _state});
      _acted = true;
      then();
    } else {
      // payment_start 중 취소인지 실패인지 나눠 남긴다
      widget.trackFail('payment_not_completed', {'result': r.name, 'product': p.id, 'state': _state});
      // 서버가 다른 구독을 늘려 준 경우(conflict) 등 — 가진 것·구독을 다시 읽는다
      if (r == CheckoutResult.fail) _loadCounts(retryPrice: true);
    }
  }

  void _submitFree() {
    _acted = true;
    widget.onFreeSubmit();
  }

  static const _refundNote = kPassRefundLine;

  /// 돈이나 이용권이 나갈 때 버튼 바로 위에 보이는 '고른 방법 · 비용' — 선택지가 화면 밖으로 밀려도 무엇에 얼마가 나가는지 안다
  (String, String)? get _picked {
    final s = _summary;
    if (s == null || _passCountLoading) return null;
    return switch (_choice) {
      'instant' => (
        _isScheduled ? '예약 공개' : '지금 바로 공개',
        _passCountFailed
            ? '이용권 확인 실패'
            : _unlimitedInstant
            ? '구독 혜택'
            : _paidOk
            ? '$_paidPassCount장 중 1장 사용'
            : _checkout.priceLabel(s.pass),
      ),
      'instant_7d' => (_isScheduled ? '7일권 예약 공개' : '7일권으로 공개', '$_sevenDayPassCount장 중 1장 사용'),
      'urgent' => ('긴급 호출', _urgentPassCount == -1 ? '구독 혜택' : '$_urgentPassCount장 중 1장 사용'),
      _ => null,
    };
  }

  /// 하단 버튼 — 버튼 글자는 행동, 무엇이 나가는지는 버튼 위 한 줄(note).
  ({String label, String? note, VoidCallback? onTap, bool loading}) get _cta {
    final s = _summary;
    if (s == null || _passCountLoading) {
      return (label: '확인 중', note: null, onTap: null, loading: true);
    }
    if (_choice == null) return (label: '공개 방법을 선택해 주세요', note: null, onTap: null, loading: false);
    if (_paying) return (label: '결제 중', note: null, onTap: null, loading: true);
    final timingError = _timingError;
    if (timingError != null) {
      return (label: '근무 일정 수정하기', note: timingError, onTap: widget.onEditSchedule, loading: false);
    }
    if (_passCountFailed && (_choice == 'instant' || _choice == 'instant_7d' || _choice == 'urgent')) {
      return (label: '다시 확인하기', note: '가진 이용권을 확인하지 못했어요', onTap: () => _loadCounts(retryPrice: true), loading: false);
    }
    switch (_choice) {
      case 'free':
        // 외부 신청 연결 공고는 무료로 못 올린다 — 눌러서 시트가 닫힌 뒤 오류를 보게 하지 않고 여기서 막는다
        return (label: s.freeUnlimited ? '구독으로 올리기' : '무료 공개 예약하기', note: null, onTap: _allowsFree ? _submitFree : null, loading: false);
      case 'urgent':
        return (
          label: '긴급 호출로 올리기',
          note: null,
          onTap: () {
            _acted = true;
            widget.onUrgentSubmit();
          },
          loading: false,
        );
      case 'instant_7d':
        if (!_canConfirm) return (label: '예약하기', note: '지금보다 뒤의 날짜와 시간을 골라 주세요', onTap: null, loading: false);
        return (
          label: _isScheduled ? '$_scheduledLabel에 올리기' : '7일권 1장으로 바로 공개',
          note: null,
          onTap: () => _exec('instant_7d'),
          loading: false,
        );
      default: // instant
        if (!_paidOk) {
          if (PlanCheckout.isPending('instant_1')) {
            return (label: pendingPurchaseLabel, note: notPaidYetMessage, onTap: null, loading: false);
          }
          final pass = s.pass;
          final price = _checkout.confirmedPrice(pass);
          if (pass == null || price == null) {
            if (_checkout.checkingPrices) {
              return (label: '가격 확인 중', note: null, onTap: null, loading: true);
            }
            return (
              label: '가격 다시 확인하기',
              note: '가격을 확인하지 못했어요.',
              onTap: () => _loadCounts(retryPrice: true),
              loading: false,
            );
          }
          return (
            label: '$price 결제 후 바로 공개',
            note: _refundNote,
            onTap: () => _pay(pass, () => widget.onPaidSubmit(null, 'instant')),
            loading: false,
          );
        }
        if (!_canConfirm) return (label: '예약하기', note: '지금보다 뒤의 날짜와 시간을 골라 주세요', onTap: null, loading: false);
        return (
          label: _isScheduled
              ? '$_scheduledLabel에 올리기'
              : _unlimitedInstant
              ? '구독 혜택으로 바로 공개'
              : '이용권 1장으로 바로 공개',
          note: _unlimitedInstant ? null : _refundNote,
          onTap: () => _exec('instant'),
          loading: false,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding.bottom;
    final now = kstNow();
    final s = _summary;
    final lowScreen = MediaQuery.sizeOf(context).height < 700;
    final cta = _cta;
    final waitingForPayment = _choice == 'instant' && !_paidOk && PlanCheckout.isPending('instant_1');
    final picked = waitingForPayment ? null : _picked;
    final instantPrice = _passCountLoading ? null : _checkout.confirmedPrice(s?.pass);
    final blockedByTiming = _timingError != null;
    final exhausted = _freeExhausted;

    Widget option({
      required String value,
      required String title,
      required List<String> lines,
      required String price,
      String? badge,
      bool money = true,
    }) {
      final on = _choice == value;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        // 흰 화면에선 그림자만으로 카드가 안 보인다 — 안 고른 카드에 옅은 테두리
        child: Container(
          foregroundDecoration: on
              ? null
              : BoxDecoration(border: Border.all(color: AppColors.border, width: 1.5), borderRadius: BorderRadius.circular(AppRadius.lg)),
          child: AppSelectCard(
          selected: on,
          onTap: () {
            if (_choice != value) widget.track('job_post_publish_choice', {'from': _choice, 'to': value});
            setState(() => _choice = value);
            _syncAi();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(
                  on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  size: 22,
                  color: on ? AppColors.primaryDark : AppColors.textDisabled,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 큰 글씨에선 값이 제목 아래로 내려간다 — 옆 칸에 두면 제목이 '바로 공/개'로 끊겼다
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 2,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(title, style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700)),
                            // 내는 돈은 검정 — 초록은 '받는 돈' 색(12-15 디자인 점검)
                            Text(price, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                          ],
                        ),
                      ),
                      if (badge != null) ...[const SizedBox(height: 4), TossBadge(badge)],
                      for (final l in lines.where((l) => l.isNotEmpty)) ...[
                        const SizedBox(height: 2),
                        Text(keepWords(l), style: AppTextStyles.body2),
                      ],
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

    final options = <Widget>[];
    if (s != null) {
      final soonWord = widget.workStartKst == null ? null : workDayWord(widget.workStartKst!, now);
      final freeAt = freePublishAt(now);
      final instant = option(
        value: 'instant',
        title: '지금 바로 공개',
        lines: [
          if (!_paidOk && !_unlimitedInstant && instantPrice != null) s.pass?.offerLabel ?? '',
          if (_isScheduled && _reservedAt != null)
            ['$_scheduledLabel 공개', if (_lead(_reservedAt!.toUtc().add(const Duration(hours: 9))) case final l?) l].join(' · ')
          else
            '${_paidOk ? '바로 공개' : '결제 후 바로 공개'} · ${widget.workEndKst == null ? '최대 7일 노출' : '근무 종료일까지 최대 7일 노출'}',
          ['최대 3일 위쪽 노출', if (!_isScheduled && _workSoon) if (_lead(now) case final l?) l].join(' · '),
        ],
        price: waitingForPayment
            ? '확인 중'
            : _passCountFailed
            ? '확인 실패'
            : _unlimitedInstant
            ? '구독 혜택'
            : _paidOk
            ? '이용권 $_paidPassCount장'
            : instantPrice ?? (_passCountLoading ? '확인 중' : _checkout.priceStatus),
        money: !_paidOk && instantPrice != null,
        badge: !exhausted && _workSoon && soonWord != null ? '$soonWord 근무라 추천' : null,
      );
      if (_late) {
        options.add(Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(keepWords('12시간 뒤에는 이미 근무가 시작돼요.\n${kstWhenLabel(freeAt, now)} 공개는 선택할 수 없어요.'),
              style: AppTextStyles.body2.copyWith(color: AppColors.warningDark)),
            TextButton(onPressed: _paying ? null : widget.onEditSchedule, child: const Text('근무 일정 바꾸기')),
          ]),
        ));
      }
      if (_firstChoice == 'instant') options.add(instant);
      if (_allowsFree) {
        options.add(option(
          value: 'free',
          title: '12시간 뒤 공개',
          price: s.freeUnlimited ? '구독 포함' : '무료',
          money: false,
          lines: [
            '${kstWhenLabel(freeAt, now)} 공개 · ${s.freeUnlimited ? '3일' : '최대 3일'} 노출',
            [
              if (s.freeUnlimited)
                '구독 · 횟수 제한 없음'
              else if (s.freeLimit != null && s.freeUsed != null)
                '이번 달 무료 ${s.freeLimit}회 중 ${s.freeUsed! + 1}회 사용',
              if (_workSoon) if (_lead(freeAt) case final l?) l,
            ].join(' · '),
            if (widget.morePlaces) '무료 공개에서는 첫 두 곳만 보여요.',
          ],
        ));
      }
      final many = s.subscriptionFor('many');
      if (exhausted && !_late && !widget.externalApplyEnabled && !_hasSubscription && many != null) {
        options.add(SubscriptionExposure(
          key: const ValueKey('post_free_limit'),
          onView: () => widget.track('subscription_offer_view', {
            'plan': 'many', 'source': 'post_free_limit', 'state': _state,
          }),
          child: Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.lg)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_checkout.confirmedPrice(many) == null ? '구독으로 무제한 등록' : '${Platform.isIOS ? '월' : '30일'} ${_checkout.priceLabel(many)}으로 무제한 등록', style: AppTextStyles.h3),
              const SizedBox(height: 6),
              Text('공고는 매번 12시간 뒤 공개돼요.\n${instantPrice == null ? '바로 공개는 별도예요.' : '바로 공개는 건당 $instantPrice 별도예요.'}', style: AppTextStyles.body1),
              const SizedBox(height: 12),
              AppPrimaryButton(label: '구독 혜택 보기', onPressed: _paying ? null : _plans, height: 48),
            ]),
          ),
        ));
        options.add(const Padding(padding: EdgeInsets.only(top: 18), child: Text('이번 한 건만 올릴 때', style: AppTextStyles.body1)));
      }
      if (_firstChoice != 'instant') options.add(instant);
      if (!_passCountFailed && _sevenDayPassCount > 0) {
        options.add(option(
          value: 'instant_7d',
          title: '바로 공개 이용권 7일권',
          price: '$_sevenDayPassCount장 보유',
          money: false,
          lines: const ['일주일 동안 목록에 보여요'],
        ));
      }
      if (!_passCountFailed && _urgentPassCount != 0) {
        options.add(option(
          value: 'urgent',
          title: '긴급 호출',
          price: _urgentPassCount == -1 ? '구독 혜택' : '$_urgentPassCount장 보유',
          money: false,
          lines: const ['최대 3일 맨 위 + 근처 10명에게 직접 연락'],
        ));
      }
    }

    Widget chip(String label, bool on, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: on,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        labelStyle: AppTextStyles.body2.copyWith(color: on ? Colors.white : AppColors.textPrimary),
        selectedColor: AppColors.primaryDark,
        backgroundColor: AppColors.bgCard,
        side: BorderSide(color: on ? AppColors.primaryDark : AppColors.border),
        shape: const StadiumBorder(),
      ),
    );

    final freeOnly = _choice == 'free';
    return PopScope(
      // 결제 중에는 닫히지 않게 — 닫히면 결제 결과를 받을 곳이 없다
      canPop: !_paying,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    exhausted ? '이번 달 무료 ${s?.freeLimit ?? 3}건을 다 썼어요' : '언제 공개할까요?',
                    style: _PostJobFormState._headStyle,
                  ),
                  if (exhausted) const Text('무료는 다음 달 1일에 다시 생겨요', style: AppTextStyles.body2),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          keepWords(widget.title),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      AppTextLink('공고 확인 ›', onPressed: _paying ? null : widget.onReview),
                    ],
                  ),
                  Text(
                    widget.workLines.map(keepWords).join('\n'),
                    style: AppTextStyles.body1.copyWith(color: AppColors.textBody),
                  ),
                  if (s == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: AppSkeletonList(rows: 2),
                    )
                  else ...[
                    ...options,
                    // 낮은 화면은 아래 고정 칸이 선택지를 가린다 — 돌려주는 조건은 선택지 바로 밑에
                    if (cta.note != null && lowScreen) ...[const SizedBox(height: 8), Text(keepWords(cta.note!), style: AppTextStyles.body2)],
                    const Divider(height: 40, color: AppColors.border),
                    _ari(),
                  const SizedBox(height: 14),
                  // 결제 전 기대치(11-24 대표 결정): 30km는 서울 전체라 부풀려 보였다. 지원은 5km 밀도를 따라간다
                  // (90일 지원 0 공고 — 서울 유료 9% vs 지방 45%). 5km를 먼저, 적으면 그대로 말한다.
                  if (_urgentWorkersCount != null)
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: _urgentWorkersCount == 0 ? '근무지 5km 안에 최근 활동한 알바생이 아직 없어요' : '근무지 5km 안에 최근 활동한 알바생 '),
                        if (_urgentWorkersCount! > 0)
                          TextSpan(
                            text: '$_urgentWorkersCount명',
                            style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                          ),
                        if ((_reachableWorkersCount ?? 0) > 0) TextSpan(text: ' (30km 안 $_reachableWorkersCount명)'),
                        if (_urgentWorkersCount! < 10)
                          const TextSpan(text: '\n근처 알바생이 적어 바로 공개해도 지원이 늦을 수 있어요.'),
                      ]),
                      style: AppTextStyles.body2,
                    ),
                    if ((exhausted || _late) && widget.onSaveDraft != null)
                      TextButton(onPressed: _paying ? null : widget.onSaveDraft, child: const Text('임시 저장하고 나중에 올리기')),
                  ],
                  if ((_choice == 'instant' && _paidOk) || (_choice == 'instant_7d' && _sevenDayPassCount > 0)) ...[
                    const SizedBox(height: 16),
                    Text('공개 시점', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        chip('지금 바로', !_isScheduled, () => setState(() {
                          _isScheduled = false;
                          _scheduledDate = null;
                          _scheduledTime = null;
                        })),
                        chip('날짜·시간 예약', _isScheduled, () => setState(() => _isScheduled = true)),
                      ],
                    ),
                    if (_isScheduled) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _dateBtn(context)),
                          const SizedBox(width: 10),
                          Expanded(child: _timeBtn(context)),
                        ],
                      ),
                    ],
                  ],
                  if (widget.nationwideHint) ...[
                    const SizedBox(height: 12),
                    Material(
                      color: AppColors.bgMuted,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: SwitchListTile.adaptive(
                        value: widget.nationwideOn,
                        onChanged: widget.onNationwideChanged,
                        activeTrackColor: AppColors.primaryDark,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                        title: Text('전국에 노출하기', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                        subtitle: const Text('숙식·셔틀을 제공하는 공고라 거리와 상관없이 보여드려요', style: AppTextStyles.caption),
                      ),
                    ),
                  ],
                  if (widget.externalApplyEnabled && !freeOnly) ...[
                    const SizedBox(height: 12),
                    const Text('알바생은 공고를 본 뒤 외부 신청 페이지로 이동해요', style: AppTextStyles.caption),
                  ],
                  if (widget.externalApplyEnabled && freeOnly) ...[
                    const SizedBox(height: 12),
                    Text('외부 신청 연결은 바로 공개 공고에서만 쓸 수 있어요', style: AppTextStyles.caption.copyWith(color: AppColors.error)),
                  ],
                  const SizedBox(height: 16),
                  _LaborNotice(),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, pad + 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 유료를 골라 보거나 결제를 그만둔 뒤에도 무료로 바로 돌아간다
                if (_choice == 'instant' && !_paidOk && _allowsFree)
                  AppTextLink('무료 예약으로 돌아가기', onPressed: _paying ? null : () {
                    widget.track('job_post_publish_choice', {'from': _choice, 'to': 'free'});
                    setState(() => _choice = 'free');
                    _syncAi();
                  }),
                if (picked case final p?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Semantics(
                      liveRegion: true,
                      child: Row(children: [
                        Expanded(child: Text(p.$1, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700))),
                        const SizedBox(width: 8),
                        Text(p.$2, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                // 카드 설명은 작은 화면에서 접힌 자리에 가린다 — 결제·이용권 쓰기 버튼 바로 위에 둔다
                if (picked != null && _choice == 'instant' && !_passCountFailed && !blockedByTiming && (_paidOk || instantPrice != null))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(keepWords(kPinScopeLine), textAlign: TextAlign.center, style: AppTextStyles.caption),
                  ),
                if (cta.note != null && !lowScreen)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(keepWords(cta.note!), textAlign: TextAlign.center, style: AppTextStyles.body2),
                  ),
                // 올리기 직전에 아리가 무엇을 하는지 — 화면이 길어도 늘 보인다
                if (s != null) _ariStatus(),
                AppPrimaryButton(
                  label: cta.label,
                  height: 54,
                  loading: cta.loading,
                  onPressed: cta.onTap == null ? null : () {
                    // 시트를 열어 둔 동안 종료 시각을 넘겼다면 결제 대신 안내를 갱신한다.
                    if (blockedByTiming != (_timingError != null)) {
                      setState(() {});
                      return;
                    }
                    if (!_passCountLoading && !_paying) cta.onTap?.call();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── 아리가 먼저 물어보기 ──
  /// 지금 고른 공개 방법으로 쓸 수 있는지(2027-01-15부터 무료 공고는 구독만)
  bool get _entitled => aiFreeNow() || _hasSubscription || (_choice != null && _choice != 'free');
  bool get _aiUsable => widget.aiMissing.isEmpty && _entitled;
  bool get _aiOn => _aiUsable && AiConsent.agreedNow && widget.aiReply.value['enabled'] == true;
  /// 고른 공개 방법에 남은 아리 전화
  int get _callsLeft => ((_phone?[_choice == 'free' ? 'free' : 'paid'] as Map?)?['left'] as num?)?.toInt() ?? 0;
  bool get _callOn => _aiOn && _callsLeft > 0 && (widget.callChoice.value ?? true);
  bool _aiViewTracked = false;

  /// 켤 수 없는 이유. 동의만 남았으면 스위치를 눌러 그 자리에서 동의한다
  String? get _ariBlock {
    final gaps = [if (!AiConsent.agreedNow) '사장님 이용 동의', ...widget.aiMissing];
    if (gaps.isNotEmpty) return '${gaps.join(' · ')} 필요';
    return _entitled ? null : '바로 공개나 구독 공고에서 쓸 수 있어요.';
  }

  /// 공개 방법이나 설정이 바뀔 때마다 — 화면에 보이는 값과 올릴 때 보내는 값을 맞춘다. 쓸 수 있게 된 첫 순간은 한 번 남긴다
  void _syncAi() {
    widget.aiUsable.value = _aiUsable;
    widget.callOn.value = _callOn;
    if (!_aiUsable || _aiViewTracked) return;
    _aiViewTracked = true;
    widget.track('job_post_ai_question_view', {'on': _aiOn, 'call': _callOn, 'choice': _choice});
  }

  void _setAri(Map<String, dynamic> change) {
    widget.onAriChanged({...widget.aiReply.value, ...change});
    setState(() {});
    _syncAi();
  }

  Future<void> _toggleAri(bool v) async {
    if (v && !await ensureAiConsent(context)) return; // 켤 때 외부 AI 동의(12-08)
    if (mounted) _setAri({'enabled': v});
  }

  void _toggleCall(bool v) {
    widget.onCallChanged(v);
    setState(() {});
    _syncAi();
  }

  Widget _ari() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Iljui(size: 28),
          const SizedBox(width: 8),
          Expanded(child: Text(keepWords('아리가 먼저 물어보기'), style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700))),
          AppTextLink('설정 ›', onPressed: _paying ? null : _openAri),
        ],
      ),
      PostToggle(
        _callOn ? '전화면접 우선' : _aiOn ? '채팅으로 질문' : '사용 안 함',
        _callOn
            ? '지원자가 전화를 받고 동의하면 질문해요. 전화를 원하지 않으면 채팅으로 물어봐요.'
            : _aiOn
            ? '지원자에게 채팅으로 근무 가능 여부를 물어봐요.'
            : _ariBlock ?? '직접 지원자에게 연락해 주세요.',
        value: _aiOn,
        onChanged: _aiUsable && !_paying ? _toggleAri : null,
      ),
    ],
  );

  Widget _ariStatus() => Semantics(
    button: true,
    child: InkWell(
      onTap: _paying ? null : _openAri,
      child: SizedBox(
        height: 44,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.tune_rounded, size: 18, color: AppColors.textBody),
              const SizedBox(width: 6),
              Text(
                _callOn ? '아리 전화면접 켜짐 · 이용량 사용' : _aiOn ? '아리 채팅 질문 켜짐' : '아리 질문 꺼짐',
                style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.button, fontWeight: FontWeight.w600, color: AppColors.textBody),
              ),
              const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    ),
  );

  /// 아리 설정 — 켜고 끄기, 전화·채팅, 물어볼 것
  Future<void> _openAri() async {
    widget.track('job_post_ai_question_open', {'on': _aiOn, 'call': _callOn, 'choice': _choice});
    final custom = TextEditingController(text: '${widget.aiReply.value['custom'] ?? ''}');
    final fill = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final v = widget.aiReply.value;
          final checks = {...(v['checks'] as List).cast<String>(), 'date'};
          void put(Map<String, dynamic> change) {
            _setAri(change);
            set(() {});
          }

          Widget pill(String key, String label) {
            final sel = checks.contains(key);
            return RawChip(
              // ChoiceChip은 못 누르면 글자를 38%로 흐린다(파랑 위 1.9:1) — 늘 켜진 '근무 날짜'도 또렷하게(12-26 #2275)
              label: Text(label),
              selected: sel,
              showCheckmark: false,
              onSelected: key == 'date' ? null : (on) => put({'checks': on ? [...checks, key] : [...checks.where((c) => c != key)]}),
              labelStyle: AppTextStyles.body2.copyWith(
                fontSize: AppFontSize.button,
                fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
                color: sel ? Colors.white : AppColors.textPrimary,
              ),
              selectedColor: AppColors.primaryDark,
              backgroundColor: AppColors.bgCard,
              side: BorderSide(color: sel ? AppColors.primaryDark : AppColors.border),
              shape: const StadiumBorder(),
            );
          }

          return AppSheetFrame(
            title: '아리 설정',
            closeTooltip: '닫기',
            onClose: () => Navigator.pop(ctx),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(keepWords('먼저 근무 조건을 확인할게요'), style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(keepWords('가능한 날짜와 시간을 물어보고 답변을 사장님께 전해요.${aiFreeNow() ? ' 채팅 질문은 1월 14일까지 무료예요.' : ''}'), style: AppTextStyles.body2),
                const Divider(height: 28, color: AppColors.border),
                PostToggle(
                  '아리가 먼저 물어보기',
                  _ariBlock ?? '공고별로 사용 여부를 정할 수 있어요.',
                  value: _aiOn,
                  onChanged: !_aiUsable ? null : (on) async {
                    await _toggleAri(on);
                    if (ctx.mounted) set(() {});
                  },
                ),
                if (widget.aiMissing.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(offset: const Offset(-8, 0), child: AppTextLink('채우러 가기 ›', onPressed: () => Navigator.pop(ctx, true))),
                  ),
                if (_phone != null)
                  PostToggle(
                    '전화면접 우선',
                    _callsLeft > 0
                        ? '채팅을 선택하지 않은 분께 전화해요. 통화 중 동의해야 질문을 시작해요. 남은 전화 $_callsLeft통'
                        : '남은 전화가 없어 채팅으로 물어봐요.',
                    value: _callOn,
                    onChanged: !_aiOn || _callsLeft <= 0 ? null : (on) {
                      _toggleCall(on);
                      set(() {});
                    },
                  ),
                if (_aiOn) ...[
                  const Divider(height: 28, color: AppColors.border),
                  Text('물어볼 것', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [pill('date', '근무 날짜 가능'), pill('experience', '비슷한 경험'), pill('vehicle', '차량 있음')]),
                  const SizedBox(height: 10),
                  TextField(
                    controller: custom,
                    maxLength: 100,
                    onChanged: (t) => _setAri({'custom': t.trim()}),
                    decoration: const InputDecoration(hintText: '직접 질문 (예: 보건증 있으세요?)', counterText: '', isDense: true),
                  ),
                  PostToggle(
                    '미성년 지원자에게 안내하기',
                    '만 18세 미만에게 답장으로 알려요. 지원을 막지는 않아요',
                    value: v['adultOnly'] == true,
                    onChanged: (on) => put({'adultOnly': on}),
                  ),
                ],
                if (_phone != null) ...[
                  const Divider(height: 28, color: AppColors.border),
                  Text(keepWords('전화면접은 이용량을 사용해요. 사장님이 직접 전화를 받는 전화 지원과 별개예요.'), style: AppTextStyles.body2),
                ],
              ],
            ),
            bottom: AppPrimaryButton(label: '확인', onPressed: () => Navigator.pop(ctx)),
          );
        },
      ),
    );
    if (fill == true && mounted) widget.onFill();
  }

  /// 공개하고 나서 근무 시작까지 실제로 남는 시간. 시작 시각을 모르면(시간 협의·장기) null
  String? _lead(DateTime atKst) {
    final d = widget.workStartKst?.difference(atKst);
    return d == null || d.inMinutes <= 0 ? null : '근무 시작까지 ${durationWords(d)}';
  }

  Widget _dateBtn(BuildContext context) => Semantics(
    button: true,
    label:
        _scheduledDate != null
            ? '공개 날짜 ${DateFormat('M월 d일', 'ko_KR').format(_scheduledDate!)}, 변경하려면 두 번 탭'
            : '공개 날짜 선택',
    child: GestureDetector(
      onTap: () async {
        // 같은 퍼널의 근무 날짜와 동일한 바텀시트를 쓴다.
        // Material 다이얼로그를 섞으면 인터랙션을 두 번 배워야 한다.
        final now = DateTime.now();
        final p = await pickDateSheet(
          context,
          title: '공개 날짜 선택',
          initial: _scheduledDate ?? now.add(const Duration(days: 1)),
          firstDate: DateTime(now.year, now.month, now.day),
          lastDate: now.add(const Duration(days: 365)),
        );
        if (p != null) setState(() => _scheduledDate = p);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: _underlineBox,
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 15,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _scheduledDate != null
                    ? DateFormat('M월 d일', 'ko_KR').format(_scheduledDate!)
                    : '날짜',
                style: TextStyle(
                  fontSize: AppFontSize.body2,
                  fontWeight: FontWeight.w600,
                  color: _scheduledDate != null ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _timeBtn(BuildContext context) => Semantics(
    button: true,
    label:
        _scheduledTime != null
            ? '공개 시각 ${_scheduledTime!.hour}시 ${_scheduledTime!.minute}분, 변경하려면 두 번 탭'
            : '공개 시각 선택',
    child: GestureDetector(
      onTap: () async {
        // 근무 시간 시트와 동일한 스피너. Material 다이얼로그 혼용 제거.
        final p = await pickTimeSheet(
          context,
          title: '공개 시각 선택',
          initial: _scheduledTime,
        );
        if (p != null) setState(() => _scheduledTime = p);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: _underlineBox,
        child: Row(
          children: [
            Icon(
              Icons.access_time_rounded,
              size: 15,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _scheduledTime != null
                    ? '${_scheduledTime!.hour.toString().padLeft(2, '0')}:${_scheduledTime!.minute.toString().padLeft(2, '0')}'
                    : '시간',
                style: TextStyle(
                  fontSize: AppFontSize.body2,
                  fontWeight: FontWeight.w600,
                  color: _scheduledTime != null ? AppColors.textPrimary : AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// AI 유료 시작 전인지(서버 lib/aiEntitlement PAYWALL_FROM 2027-01-15 00:00 KST와 같게). 문구만 — 실제 판단은 서버
bool aiFreeNow() => aiFreeForTest ?? DateTime.now().toUtc().isBefore(DateTime.utc(2027, 1, 14, 15));
@visibleForTesting
bool? aiFreeForTest;

@visibleForTesting
DateTime? publishNowForTest;

/// 밑줄 한 줄 칸(주소 검색·시간·공개 날짜) — 입력칸 밑줄과 같은 선
const _underlineBox = BoxDecoration(
  border: Border(bottom: BorderSide(color: AppColors.border, width: 1.5)),
);
