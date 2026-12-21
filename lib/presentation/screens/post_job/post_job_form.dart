import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart' show kPassRefundLine, runInstantPass;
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
import 'package:table_calendar/table_calendar.dart';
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
import '../../phone_interview/phone_interview.dart';

const int _kMaxImages = 10;
const int _totalQ = 6;
const String _draftKey = 'post_job_draft_v1';

// 보조 정보·아이콘. textTertiary(#9CA3AF)는 AppColors.bgPage 위 2.35:1로 WCAG AA 미달이라 승격.

// ════════════════════════════════════════════════════════
//  업종 데이터
// ════════════════════════════════════════════════════════

// 12-08 대표 승인 시안: 업종을 먼저 고르고, 고른 일로 제목을 만든다(순서만 바뀜 — 이벤트 이름은 내용에 붙어 같이 옮겼다)
const _qTitles = [
  '업종을 선택해주세요',
  '어떤 일인가요?',
  '근무지가 어디인가요?',
  '언제 일하나요?',
  '급여는 얼마인가요?',
  '공고 내용을 채워주세요',
];
// 부제는 정보가 있을 때만 — 버튼 글자('공고 제목을 입력해주세요')와 같은 말을 되풀이하던 것 정리
// 화면에 보이는 질문. _qTitles는 이벤트 step_name이라 바꾸지 않는다(버전 사이 집계가 갈라진다)
// 12-14 리팩: 0·1단계를 한 화면으로 합쳐 0단계 머리는 '무슨 일을' (1단계는 이제 거치지 않는다)
const _qHeads = [
  '무슨 일을\n맡기실 건가요?',
  '무슨 일을\n맡기실 건가요?',
  '어디서\n일하나요?',
  '언제\n일하나요?',
  '얼마\n드리나요?',
  '조금 더\n알려 주세요',
];
// *별표* 사이는 진하게 (_subText)
const _qSubs = [
  '고르면 제목이 만들어져요 · 1분이면 끝나요',
  '누르면 제목이 만들어져요. 여러 개 골라도 돼요',
  '알바생에게 *집에서 몇 km*인지 보여 줘요',
  '',
  '최저시급 *{min}* 이상이어야 해요',
  '모두 선택이에요. 적을수록 지원이 늘어요',
];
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
  const PostJobForm({
    super.key,
    required this.isRepost,
    required this.existingJob,
    this.workSlot,
    this.onSubmitComplete,
    this.onDraftSaverReady,
  });
  @override
  State<PostJobForm> createState() => _PostJobFormState();
}

class _PostJobFormState extends State<PostJobForm>
    with TickerProviderStateMixin {
  bool _altOpen = false; // 업종 단계 '사진·카톡으로 맡기기' 펼침
  // 하는 일 칩(여러 개). 첫 칩이 jobs.category, 제목은 칩으로 만든다 — 사장님이 제목을 직접 고치면 그 뒤로는 안 덮는다
  List<String> _tasks = [];
  String get _major => _majorCat.isNotEmpty ? _majorCat : majorOfCategory(_category);
  int _q = 0;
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
  bool _isShortTerm = true;
  DateTime? _startDate, _endDate;
  int get minWagePerHour => minWageOn(_startDate); // 근무일 기준(1월 근무면 2027 값)
  List<String> _weekdays = [];
  String _longTermMode = '요일 지정';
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
  bool _photoDrafting = false; // 사진으로 채우는 중
  int? _breakMinutes; // null = 안 정함
  String _description = '';
  bool _externalApplyEnabled = false;
  // AI 지원자 응대 — 유료 공고 + 공고 정보 충분할 때만, 사장님이 직접 켠다(기본 끔)(서버 lib/aiReply.js readiness와 같은 기준)
  Map<String, dynamic> _aiReply = {'enabled': false, 'checks': ['date'], 'custom': '', 'adultOnly': false};
  bool _aiTouched = false; // 사장님이 직접 끄면 다시 켜 두지 않는다
  bool _phoneTouched = false; // 한 번 열렸거나 직접 껐으면 시트를 다시 열어도 다시 켜지 않는다
  Map<String, dynamic>? _phoneInterview; // AI 전화 면접(12-15) — 게시 시트에서 켜면 {call, extraQuestion}
  final List<File> _images = [];
  List<String> _imageUrls = [];
  final List<String> _deleteImageUrls = [];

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
  bool _descAutoFilled = false; // 설명을 자동으로 채웠는지 — 안내 한 줄
  // 1단계 '최근에 올린 공고' (서버 원본 — _fillFromJob이 원본 키를 읽는다). 다시 올리기·수정이 아닐 때만
  List<Map<String, dynamic>> _recentJobs = [];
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

  /// 비활성 상태에서 "뭐가 남았는지"를 버튼 라벨로 알려준다.
  /// 버튼을 숨기면 화면에 CTA가 아예 없어 다음 행동을 못 찾는다.
  String get _nextLabel {
    if (_canNext) return '다음';
    switch (_q) {
      case 0:
      case 1:
        if (_major.isEmpty) return '업종을 골라 주세요';
        return _category.isEmpty ? '하는 일을 골라 주세요' : '공고 제목을 적어 주세요';
      case 2:
        return '근무지를 입력해주세요';
      case 3:
        return '근무 날짜와 시간을 입력해주세요';
      case 4:
        if (_pay > 0 && _payWarning == null && !_payUnitOk) return '급여 단위를 확인해주세요';
        return _payWarning != null ? '급여를 확인해주세요' : '급여를 입력해주세요';
      default:
        return '다음';
    }
  }

  bool get _canNext {
    switch (_q) {
      case 0:
      case 1:
        return _major.isNotEmpty && _category.isNotEmpty && _title.trim().isNotEmpty;
      case 2:
        return _location.isNotEmpty;
      case 3:
        final hasDate =
            _isShortTerm
                ? _startDate != null
                : _longTermMode == '요일 지정'
                ? _weekdays.isNotEmpty
                : true;
        return hasDate &&
            (_timeNegotiable || (_startTime != null && _endTime != null));
      case 4:
        return isNegotiablePayType(_payType) ||
            (_pay > 0 && _payWarning == null && _payUnitOk);
      case 5:
        return true;
      default:
        return false;
    }
  }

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
      properties: {'reason': reason, 'step': _q, ...safe},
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
          'step': _q,
          'step_name': _q < _qTitles.length ? _qTitles[_q] : null,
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

    // GA4 퍼널 이벤트
    FirebaseAnalytics.instance.logEvent(
      name: 'post_job_step_complete',
      parameters: {
        'step': _q,
        'step_name': _qTitles[_q],
        'pay_type': _payType,
        'is_short_term': _isShortTerm ? 1 : 0,
      },
    );
    _trackPost(
      _jobPostStepEvents[_q],
      properties: {
        'step': _q,
        'step_name': _qTitles[_q],
        'pay_type': _payType,
        'is_short_term': _isShortTerm,
      },
    );

    if (_q == _totalQ - 1) {
      _saveDraft();
      _onPreview();
      return;
    }
    // 12-14 리팩: 0단계가 1단계(하는 일·제목)까지 받는다 — 1단계 완료도 같이 남겨 퍼널 집계를 잇는다
    if (_q == 0) {
      _trackPost(_jobPostStepEvents[1], properties: {'step': 1, 'step_name': _qTitles[1], 'pay_type': _payType, 'is_short_term': _isShortTerm, 'merged': true});
    }
    await _fadeCtrl.reverse();
    setState(() {
      _q += _q == 0 ? 2 : 1;
      if (_q == _totalQ - 1) _autoFillDescription();
    });
    _scheduleDraftSave();
    _fadeCtrl.forward();
    _scrollToCurrent();
  }

  Future<void> _prevQ() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_q == 0) {
      _requestExit();
      return;
    }
    if (_navBusy) return;
    _navBusy = true;
    try {
      await _fadeCtrl.reverse();
      setState(() => _q -= _q == 2 ? 2 : 1);
    } finally {
      _navBusy = false;
    }
    _scheduleDraftSave();
    _fadeCtrl.forward();
    _scrollToCurrent();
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
      final purchasedInstant =
          int.tryParse(
            '${d['instant'] ?? d['remaining'] ?? d['remain'] ?? 0}',
          ) ??
          0;
      return (
        instant:
            subscriptionInstant == -1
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
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/my-jobs?clientId=$clientId&page=1&limit=3'),
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200 || !mounted) return;
      final list = (jsonDecode(res.body)['jobs'] as List? ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
      setState(() => _recentJobs = list);
    } catch (_) {} // 없으면 안 보일 뿐 — 작성은 그대로 된다
  }

  Future<void> _loadInitialData() async {
    final slot = widget.workSlot;
    if (slot != null) {
      final site = slot['site'] as Map?;
      _isShortTerm = true;
      _startDate = DateTime.tryParse(slot['date'] ?? '');
      _endDate = _startDate;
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
      if (clientId != null) await _fetchClientProfile(clientId);
      if (clientId != null && !widget.isRepost) unawaited(_loadRecentJobs(clientId));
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
        _description = job.description ?? '';
        _descCtrl.text = _description;
        _isSameDayPay = job.isSameDayPay;
        _allowPhoneApply = job.allowPhoneApply;
        _locDetailCtrl.text = job.locationDetail ?? '';
        _headcount = job.headcount ?? 1;
        _breakMinutes = job.breakMinutes;
        _requiredCertsCtrl.text = job.requiredCerts ?? '';
        _welfareCtrl.text = job.welfare ?? '';
        _imageUrls = List<String>.from(job.imageUrls);
        final weekdaysText = job.weekdays?.trim() ?? '';
        _isShortTerm = weekdaysText.isEmpty;
        if (weekdaysText == '협의' || weekdaysText.startsWith('협의:')) {
          _longTermMode = '요일 협의';
          _negotiationText = weekdaysText.replaceFirst(
            RegExp(r'^협의\s*:?\s*'),
            '',
          );
          _negoCtrl.text = _negotiationText;
          _weekdays = [];
        } else {
          _longTermMode = '요일 지정';
          _weekdays =
              weekdaysText
                  .split(',')
                  .where((d) => d.trim().isNotEmpty)
                  .toList();
        }
        // 재공고는 이전 근무일을 복사하지 않는다. 새 날짜를 직접 선택해야 게시할 수 있다.
        _startDate = null;
        _endDate = null;
        _startTime = _parseTime(job.startTime);
        _endTime = _parseTime(job.endTime);
        _timeNegotiable = job.isTimeNegotiable;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('지난 공고를 불러왔어요. 새 근무일과 급여·조건을 확인해 주세요.')),
        );
      });
    }
    if (!mounted) return;
    if (slot == null) await _maybeOfferDraftRestore();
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

  int _inclDays(DateTime s, DateTime e) =>
      DateTime(
        e.year,
        e.month,
        e.day,
      ).difference(DateTime(s.year, s.month, s.day)).inDays +
      1;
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
        if (_startDate != null && _endDate != null) {
          dpw = _inclDays(_startDate!, _endDate!).clamp(1, 7);
        } else {
          return;
        }
      } else {
        if (_longTermMode == '요일 지정') {
          dpw = _weekdays.length;
          if (dpw <= 0) return;
        } else {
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
    final available = _kMaxImages - _images.length - _imageUrls.length;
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
      // AI 응대가 켜져 있는데 외부 AI 동의 전이면 여기서 한 번 묻는다(Apple 5.1.2(i)). '안 쓸래요'면 끄고 그대로 올린다
      // AI 전화 면접도 공고·사장님 질문을 외부 AI에 넘긴다 — 둘 중 하나만 켜져도 묻고, 거절하면 둘 다 끈다(12-15 검토)
      final aiOn = _aiReply['enabled'] == true && _aiMissing.isEmpty;
      final callOn = _phoneInterview?['call'] == true;
      if ((aiOn || callOn) && !AiConsent.agreedNow) {
        if (!await ensureAiConsent(context)) {
          _aiReply = {..._aiReply, 'enabled': false};
          if (callOn) _phoneInterview = {..._phoneInterview!, 'call': false};
        }
        if (!mounted) return;
      }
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
              ? (_weekdays.isNotEmpty ? _weekdays.join(',') : null)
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

      final result = await JobService.postJobWithImages(
        payUnitConfirmed: payUnitConfirmed,
        extraFields: {
          ...postCheckFields,
          if (clientId == _profileOwner && _postingCompany != null)
            'company_name': _postingCompany!,
          ...confirms,
        },
        title: _title.trim(),
        category: _category,
        categoryMajor: majorOfCategory(_category),
        categorySub: _category,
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
        requiredCerts: !_isShortTerm ? _requiredCertsCtrl.text.trim() : null,
        welfare: !_isShortTerm ? _welfareCtrl.text.trim() : null,
        externalApplyEnabled: isPaid && _externalApplyEnabled,
        externalApplyUrl: externalApplyUrl,
        requestId: _attemptId,
        // 무료 공고도 보낸다 — 쓸 수 있는지는 서버 유료 범위(체험 중 전체, 뒤엔 이용권 공고·구독)
        aiReply: _aiReply['enabled'] == true && _aiMissing.isEmpty ? _aiReply : null,
        phoneInterview: _phoneInterview,
        locationDetail: _locDetailCtrl.text,
        headcount: _headcount,
        breakMinutes: _timeNegotiable ? null : _breakMinutes,
      );

      _submitted = true;
      final jobId = result['jobId'] as int?;
      final postType = passType ?? 'free';
      _trackPost(
        'job_post_complete',
        properties: {'type': postType, 'job_id': jobId},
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
      // 서버가 전화 면접을 못 켰으면 그 이유를 알린다 — 켜진 줄 알고 기다리지 않게(12-15 검토, 서버 066268fd)
      final pi = result['phone_interview'];
      if (_phoneInterview?['call'] == true && pi is Map && pi['call'] == false) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('AI 전화 면접은 켜지 못했어요${pi['message'] != null ? ' — ${pi['message']}' : ''}. 공고 ⋯ 메뉴에서 다시 켤 수 있어요.'),
        ));
      }
      final isUrgent = passType == 'urgent';
      // 같은 요청번호로 이미 등록된 공고가 돌아오면(duplicate) 그 공고의 유료 여부를 따른다.
      final serverPaid = result['is_paid'] == true || result['is_paid'] == 1;
      final isDelayed = !serverPaid && result['status'] == 'reserved';
      // 공개 시각은 올리기 화면과 같은 계산으로 — 'now+12시간'을 '오늘 HH:MM'으로 써서 저녁에 올리면 날짜가 틀렸다
      final nowKst = kstNow();
      // 공개 시각은 한 번만 — 서버가 정한 값(UTC→KST), 없으면 12시간 뒤. 시트 위 문구·줄·늦음 판정이 모두 이 값을 쓴다
      final srvPub = DateTime.tryParse('${result['publish_at'] ?? ''}');
      final freeAtKst = srvPub != null ? srvPub.toUtc().add(const Duration(hours: 9)) : freePublishAt(nowKst);
      final etaStr = kstWhenLabel(freeAtKst, nowKst);
      // 12-14 리팩 행동 유도: 알림이 꺼져 있으면 '지원 오면 알려 드릴게요'가 거짓이 된다 — 켜기 버튼을 앞에
      final pushOff = userType == 'client' && !await isPushAllowed();
      // 무료 예약 공고: 공개 시각·근무 시작을 키·값 줄로, 근무보다 늦으면 일정 고치기를 앞에(12-15 O3)
      final timeNeg = _isShortTerm && _startDate != null && (_timeNegotiable || _startTime == null);
      final workStartKst =
          _isShortTerm && _startDate != null && !timeNeg
              ? DateTime.utc(_startDate!.year, _startDate!.month, _startDate!.day, _startTime!.hour, _startTime!.minute)
              : null;
      final busy = ValueNotifier<bool>(false);
      final failMsg = ValueNotifier<String?>(null);
      final publishLate = isDelayed && workStartKst != null && freeAtKst.isAfter(workStartKst);
      final canPublishNow = isDelayed && jobId != null && userType == 'client';
      if (!mounted) return;
      await showModalBottomSheet(
        context: context,
      isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        useSafeArea: true,
        builder:
            (sheetCtx) => PopScope(
              // 뒤로 가기로 닫히면 올린 뒤에도 폼이 남아 '작성 중' 확인이 뜬다 — 버튼으로만 나간다
              canPop: false,
              child: AppSheetFrame(
              title:
                  isUrgent
                      ? '긴급 공고를 올렸어요'
                      : isDelayed
                      ? '공고를 올렸어요'
                      : '공고가 공개됐어요',
              body: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 끝난 순간을 또렷하게 (피크엔드). 튕김(emph)은 '공개됐어요'(바로 공개·긴급) 도착에만 —
                  // 결제 진행·12시간 뒤 공개는 차분하게 out (12-14 움직임 규칙)
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: AppMotion.reduced(sheetCtx) ? 1 : 0.6, end: 1),
                    duration: AppMotion.slow,
                    curve: isDelayed ? AppMotion.out : AppMotion.emph,
                    builder: (_, v, child) => Transform.scale(scale: v, child: child),
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color:
                            isUrgent
                                ? const Color(0xFFFFEBEB)
                                : isDelayed
                                ? AppColors.warningLight
                                : AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                      ),
                      child: Icon(
                        isUrgent
                            ? Icons.emergency_rounded
                            : isDelayed
                            ? Icons.schedule_rounded
                            : Icons.check_circle_rounded,
                        size: 38,
                        color:
                            isUrgent
                                ? AppColors.urgentCall
                                : isDelayed
                                ? AppColors.pending
                                : AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isUrgent
                        ? '지금 공개됐어요.\n근처 알바생에게 바로 연락해 보세요.'
                        : isDelayed
                        ? '$etaStr에 공개되고 근처 알바생에게 알려요.\n그 전까지 언제든 고칠 수 있어요.'
                        : '근처 알바생에게 알림이 가요.\n지원이 오면 바로 알려 드릴게요.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
                  ),
                  if (isDelayed) ...[
                    const SizedBox(height: 14),
                    _doneKv('무료 공개', kstWhenLabel(freeAtKst, nowKst), warn: publishLate),
                    if (workStartKst != null)
                      _doneKv('근무 시작', kstWhenLabel(workStartKst, nowKst))
                    else if (timeNeg)
                      _doneKv('근무 시작', '시간 협의'),
                    if (publishLate)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('무료 공개가 근무 시작보다 늦어요',
                            style: AppTextStyles.body2.copyWith(color: AppColors.pending)),
                      ),
                  ],
                  // 첫 지원까지 중앙값 약 22시간(12-14 Codex 퍼널) — 기다릴 시간을 미리 말해 '왜 안 와?' 이탈을 줄인다
                  if (!isUrgent) ...[
                    const SizedBox(height: 12),
                    Text(
                      pushOff ? '첫 지원은 보통 하루 안에 와요 · 지금은 알림이 꺼져 있어요' : '첫 지원은 보통 하루 안에 와요',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.body2,
                    ),
                  ],
                ],
              ),
              bottom: Column(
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
                        backgroundColor: isUrgent ? AppColors.urgentCall : AppColors.primary,
                      ),
                      child: Text(isUrgent ? '긴급 호출 발송하기' : publishLate && canPublishNow ? '근무 일정 고치기' : isDelayed && canPublishNow ? '확인' : '내 공고 보러가기'),
                    ),
                  ),
                  if (canPublishNow) ...[
                    const SizedBox(height: 8),
                    ValueListenableBuilder<bool>(
                      valueListenable: busy,
                      builder: (_, b, __) => AppGrayButton(
                      label: publishLate ? '지금 공개 · 8,900원' : '기다리지 않고 지금 공개 · 8,900원',
                      height: 52,
                      onPressed: b ? null : () async {
                        busy.value = true;
                        failMsg.value = null;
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
                          final applied = await runInstantPass(sheetCtx, job, source: 'post_done');
                          if (applied && mounted && sheetCtx.mounted) {
                            widget.onSubmitComplete?.call();
                            Navigator.pop(sheetCtx);
                            Navigator.pushNamedAndRemoveUntil(context, '/client_main', (_) => false);
                          }
                        } finally {
                          busy.value = false;
                        }
                      },
                    )),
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
                      onPressed: () => requestPushPermission(source: 'post_done'),
                    ),
                  ],
                  // 공고 퍼뜨리기(#462) — 공개된 공고만. 등록 완료 시트 위에 열고, 닫으면 이 시트로 돌아온다
                  if (!isDelayed && jobId != null && userType == 'client') ...[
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
          row('바로 공개', '30km 안 목록 맨 위 최대 3일', 'instant'),
          row('그래도 올리기', null, 'go'),
        ]),
      ),
    );
    _sheetOpen = false; // 아래에서 게시 시트를 열 수 있게
    if (!mounted || pick == null) return;
    _trackPost('job_post_few_nearby_pick', properties: {'pick': pick, 'count': _nearby});
    if (pick == 'pay') return _goToStep(4);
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
              startDate:
                  _isShortTerm
                      ? (_startDate != null ? _dateToYmd(_startDate!) : null)
                      : null,
              endDate:
                  _isShortTerm
                      ? (_endDate != null ? _dateToYmd(_endDate!) : null)
                      : null,
              weekdays: _isShortTerm ? [] : _weekdays,
              workingTime:
                  _timeNegotiable
                      ? '시간 협의'
                      : (_startTime != null && _endTime != null)
                      ? '${_startTime!.format(context)} ~ '
                          '${_toMin(_endTime!) <= _toMin(_startTime!) ? '익일 ' : ''}'
                          '${_endTime!.format(context)}'
                      : '시간 미정',
              payType: _payType,
              pay: isNegotiablePayType(_payType) ? 0 : _pay,
              description: _descForPost,
              images: _images,
              onSubmit: () => Navigator.pop(context),
            ),
      ),
    );
  }

  /// '이렇게 올라가요' 맨 위(12-08 시안) — 알바생 목록에 보일 카드 + 고칠 곳 바로 가기
  Widget _publishHeader(BuildContext ctx) {
    String hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final schedule = [
      if (formatWorkDays(_isShortTerm ? _startDate : null, _isShortTerm ? _endDate : null, _isShortTerm ? null : _weekdays.join(',')) case final d?) d,
      if (_timeNegotiable)
        '시간 협의'
      else if (_startTime != null && _endTime != null)
        '${hhmm(_startTime!)}~${hhmm(_endTime!)}',
    ].join(' · ');
    final place = (_locationCity.isNotEmpty ? _locationCity : _location);
    Widget edit(String label, int step) => ActionChip(
      label: Text('$label ›'),
      onPressed: () {
        Navigator.pop(ctx);
        _goToStep(step);
      },
      labelStyle: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
      backgroundColor: AppColors.bgCard,
      side: const BorderSide(color: AppColors.border),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 2),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: AppColors.bgCard,
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: _openFullPreview, // 누르면 알바생이 보는 상세 그대로
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
            Row(
              children: [
                if (_category.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.xs)),
                    child: Text(_category, style: AppTextStyles.caption.copyWith(color: AppColors.textBody)),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('알바생에게 이렇게 보여요 ›',
                      textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.h3),
            const SizedBox(height: 4),
            Text(
              [formatJobPay('$_pay', _payType, includeType: true), if (_isSameDayPay) '당일 지급'].join(' · '),
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
            ),
            if (schedule.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(schedule, style: AppTextStyles.body2),
            ],
            const SizedBox(height: 2),
            Text([if (place.isNotEmpty) place, '모집 $_headcount명'].join(' · '), style: AppTextStyles.body2),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text('고칠 곳이 있으면', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [edit('제목', 1), edit('근무지', 2), edit('일정', 3), edit('급여', 4), edit('상세 내용', 5)],
        ),
      ],
    );
  }

  Widget _doneKv(String k, String v, {bool warn = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k, style: AppTextStyles.body2),
        Text(v, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, color: warn ? AppColors.pending : AppColors.textPrimary)),
      ],
    ),
  );

  /// 게시 방법 바텀시트(가격 V4 시안 1a·1b·2a·2b). 결제도 이 안에서 한다.
  /// [freeLimitHit] — 서버가 무료 한도로 막아 다시 여는 경우(2a/2b로 연다)
  Future<void> _showPublishSheet({bool freeLimitHit = false, String? choice}) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    try {
      await _showPublishSheetInner(freeLimitHit: freeLimitHit, choice: choice);
    } finally {
      _sheetOpen = false;
    }
  }

  Future<void> _showPublishSheetInner({bool freeLimitHit = false, String? choice}) async {
    final endKst = !_isShortTerm || _startDate == null
        ? null
        : shiftEndKst(
          startDay: _startDate!,
          endDay: _endDate,
          startMinute: _startTime == null ? 0 : _toMin(_startTime!),
          endMinute: _endTime == null ? 0 : _toMin(_endTime!),
          negotiable: _timeNegotiable,
        );
    if (endKst != null && !kstNow().isBefore(endKst)) {
      _showError('이미 끝난 근무예요. 날짜와 시간을 다시 선택해 주세요.');
      await _goToStep(3);
      return;
    }
    // 프로필에서 빈 이름을 확인한 경우 결제 전에 묻고, 저장은 등록 요청과 함께 한다.
    if (_profileOwner != null && companyName.trim().isEmpty && _postingCompany == null) {
      final input = await askPostCheck(context, 'COMPANY_NAME_REQUIRED', null, beforePublish: true);
      if (!mounted || input == null) return;
      _postingCompany = input['company_name'];
    }
    _trackPost('job_post_publish_options_view');
    // 12-15 대표 'AI는 켜 둔 채로': '안 쓸래요'라고 한 사장님만 빼고 응대를 켜 둔 채로 연다(30일 공고 125개 중 3개만 켬).
    // 아직 동의 전이면 올릴 때 한 번 묻는다(_submit)
    if (!_aiTouched && !AiConsent.declinedNow && _aiMissing.isEmpty) _aiReply = {..._aiReply, 'enabled': true};

    // 조회를 시트 앞에서 await하면 최대 8초+ 먹통이 된다(C2).
    // 시트를 먼저 띄우고 조회는 시트가 직접 하도록 넘긴다.
    if (!mounted) return;
    String hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final workLabel =
        _isShortTerm && _startDate != null
            ? '${DateFormat('M월 d일 (E)', 'ko_KR').format(_startDate!)}'
                '${_timeNegotiable || _startTime == null ? '' : ' ${hhmm(_startTime!)}'} 근무'
            : '상시 모집';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // 끌어서 닫기는 끈다 — 결제 중에 닫히면 결과를 받을 곳이 없다(닫기는 바깥 탭·뒤로, 결제 중엔 막힘)
      enableDrag: false,
      builder:
          (ctx) => SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.85,
            child: Column(
              children: [
                const AppSheetHandle(),
                Expanded(
                  child: _PublishSheet(
            initialChoice: choice ?? widget.workSlot?['choice'],
            header: _publishHeader(ctx),
            workStartKst:
                _isShortTerm && _startDate != null
                    ? DateTime.utc(_startDate!.year, _startDate!.month, _startDate!.day,
                        _timeNegotiable ? 0 : (_startTime?.hour ?? 0), _timeNegotiable ? 0 : (_startTime?.minute ?? 0))
                    : null,
            workLabel: workLabel,
            workEndKst: endKst,
            onEditSchedule: () {
              Navigator.pop(ctx);
              _goToStep(3);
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
            aiReplyCard: _AiReplyCard(
              missing: _aiMissing,
              initial: _aiReply,
              onChanged: (v) {
                _aiTouched = true;
                _aiReply = v;
              },
              onFill: () => Navigator.pop(ctx),
            ),
            phoneInterviewCard: PhoneInterviewPostCard(
              initial: _phoneInterview,
              touched: _phoneTouched,
              onChanged: (v) {
                _phoneTouched = true;
                _phoneInterview = v;
              },
            ),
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
    );
  }

  void _fillFromJob(Map<String, dynamic> job) {
    setState(() {
      _title = job['title'] ?? '';
      _titleCtrl.text = _title;
      _category = job['category'] ?? '';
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
      _description = job['description'] ?? '';
      _descCtrl.text = _description;
      // 날짜 파싱 시 toLocal() 명시
      _startDate =
          job['start_date'] != null
              ? DateTime.tryParse(job['start_date'])?.toLocal()
              : null;
      final parsedEnd =
          job['end_date'] != null
              ? DateTime.tryParse(job['end_date'])?.toLocal()
              : null;
      _endDate = parsedEnd ?? _startDate;
      // 지난 근무일은 불러오지 않는다 — 그대로 두면 등록 때 서버가 PAST_WORK_DATE로 막는다
      final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
      if ((_endDate ?? _startDate) != null && (_endDate ?? _startDate)!.isBefore(today)) {
        _startDate = null;
        _endDate = null;
      }
      _startTime = _parseTime(job['start_time']);
      _endTime = _parseTime(job['end_time']);
      _timeNegotiable =
          job['is_time_negotiable'] == 1 || job['is_time_negotiable'] == true;
      _weekdays =
          job['weekdays'] != null ? (job['weekdays'] as String).split(',') : [];
      _isSameDayPay = job['is_same_day_pay'] == 1;
      _allowPhoneApply = job['allow_phone_apply'] == 1 || job['allow_phone_apply'] == true;
      _locDetailCtrl.text = job['location_detail']?.toString() ?? '';
      _headcount = int.tryParse('${job['headcount'] ?? ''}') ?? 1;
      _breakMinutes = int.tryParse('${job['break_minutes'] ?? ''}');
      final raw = job['image_urls'];
      _imageUrls = raw is List ? List<String>.from(raw) : [];
    });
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

  Future<void> _saveDraft() async {
    if (_submitted || widget.isRepost || widget.existingJob != null) return;
    final hasDraft =
        _title.trim().isNotEmpty ||
        _category.isNotEmpty ||
        _location.isNotEmpty ||
        _pay > 0 ||
        _description.trim().isNotEmpty ||
        _externalApplyEnabled ||
        _externalApplyUrlCtrl.text.trim().isNotEmpty;
    final draftJson = jsonEncode({
      'q': _q,
      'title': _title,
      'category': _category,
      'majorCat': _majorCat,
      'location': _location,
      'locationCity': _locationCity,
      'lat': _lat,
      'lng': _lng,
      'locations': _extraLocations.map((l) => l.toJson()).toList(),
      'isShortTerm': _isShortTerm,
      'startDate': _startDate?.toIso8601String(),
      'endDate': _endDate?.toIso8601String(),
      'weekdays': _weekdays,
      'longTermMode': _longTermMode,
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
    });
    final prefs = await SharedPreferences.getInstance();
    if (_submitted) return;
    if (!hasDraft) {
      await prefs.remove(_draftKey);
      return;
    }
    await prefs.setString(_draftKey, draftJson);
  }

  Future<void> _restoreDraft() async {
    if (widget.isRepost || widget.existingJob != null) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final d = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _q = (d['q'] as int? ?? 0).clamp(0, _totalQ - 1);
        if (_q == 1) _q = 0;
        _title = d['title']?.toString() ?? '';
        _titleCtrl.text = _title;
        _category = d['category']?.toString() ?? '';
        _majorCat = d['majorCat']?.toString() ?? majorOfCategory(_category);
        _location = d['location']?.toString() ?? '';
        _locationCity = d['locationCity']?.toString() ?? '';
        _lat = (d['lat'] as num?)?.toDouble() ?? 0;
        _lng = (d['lng'] as num?)?.toDouble() ?? 0;
        _extraLocations
          ..clear()
          ..addAll((d['locations'] as List? ?? const []).whereType<Map>().map(
            (e) => JobLocation.fromJson(Map<String, dynamic>.from(e)),
          ));
        _isShortTerm = d['isShortTerm'] as bool? ?? true;
        _startDate = DateTime.tryParse(d['startDate']?.toString() ?? '');
        _endDate = DateTime.tryParse(d['endDate']?.toString() ?? '');
        // 임시저장 뒤 날짜가 지나면 등록 때 PAST_WORK_DATE로 막혔다(30일 3회) — 다시 불러오기(_fillFromJob)와 같게 비운다
        final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
        if ((_endDate ?? _startDate)?.isBefore(today) ?? false) {
          _startDate = null;
          _endDate = null;
        }
        _weekdays = List<String>.from(d['weekdays'] as List? ?? const []);
        _longTermMode = d['longTermMode']?.toString() ?? '요일 지정';
        _negotiationText = d['negotiationText']?.toString() ?? '';
        _negoCtrl.text = _negotiationText;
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
      });
      _validatePay();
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
    // 입력칸은 회색 덩어리 대신 밑줄(12-07 앱 총괄 '공고 올리기 회색 덩어리') — 근무 칸 AppField와 같은 모양
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          filled: false,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: _underlineBorder,
          enabledBorder: _underlineBorder,
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: AppColors.primary, width: 1.5),
          ),
        ),
      ),
      child: _scaffold(),
    );
  }

  static const _underlineBorder = UnderlineInputBorder(
    borderSide: BorderSide(color: AppColors.border, width: 1.5),
  );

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

  void _scrollToCurrent() {
    if (_contentScrollCtrl.hasClients) _contentScrollCtrl.jumpTo(0);
  }

  Future<void> _goToStep(int i) async {
    if (i == 1) i = 0; // 12-14 리팩: 하는 일·제목은 0단계 화면에
    FocusManager.instance.primaryFocus?.unfocus();
    await _fadeCtrl.reverse();
    setState(() => _q = i);
    _scheduleDraftSave();
    _fadeCtrl.forward();
    _scrollToCurrent();
  }

  /// 설명이 비어 있으면 앞에서 입력한 것으로 미리 써 둔다(급구식). AI 횟수를 쓰지 않는다 — 고치기만 하면 된다
  void _autoFillDescription() {
    if (_description.trim().isNotEmpty) return;
    // 일정·급여·장소는 공고 상단에 이미 나온다. 알바생이 채팅으로 묻는 것만 빈칸으로.
    final text = [
      if (_category.isNotEmpty) '$_category 업무를 함께할 분을 찾아요.',
      '',
      '· 하는 일: ',
      '· 준비물·복장: ',
      '· 휴게시간: ',
      _isSameDayPay ? '· 급여 지급: 근무 당일' : '· 급여 지급일: ',
      '',
      '궁금한 점은 채팅으로 편하게 물어봐 주세요.',
    ].join('\n').trim();
    _descCtrl.text = text;
    _description = text;
    _descAutoFilled = true;
  }

  /// 안 채운 빈칸 줄('· 휴게시간: ')은 빼고 올린다
  static final _contactRe = RegExp(
      r'https?://\S+|www\.\S+|\S+@\S+\.\S+|0\d{1,2}[-.\s]?\d{3,4}[-.\s]?\d{4}');
  int get _aiDescLength =>
      _descForPost.replaceAll(_contactRe, '').replaceAll(RegExp(r'\s+'), ' ').trim().length;

  /// AI 응대를 켜려면 더 채워야 할 것. 비면 켤 수 있다.
  List<String> get _aiMissing => [
    if (_pay <= 0) '급여',
    if (_location.trim().isEmpty) '근무지',
    if (!_timeNegotiable && (_startTime == null || _endTime == null)) '근무 시간',
    if (_aiDescLength < 50) '상세 설명 50자 (지금 $_aiDescLength자)',
  ];

  String get _descForPost =>
      _description.split('\n').where((l) => !RegExp(r'^· [^:]+:\s*$').hasMatch(l)).join('\n').trim();

  Widget _buildBody() {
    return SafeArea(
      child: Column(
        children: [
          // 12-08 대표 승인 시안: 위는 [닫기/뒤로] + 여섯 칸 진행바 + 'N/6', 한 화면에 질문 하나
          SizedBox(
            height: 56,
            child: Row(
              children: [
                IconButton(
                  tooltip: _q == 0 ? '닫기' : '이전 단계',
                  onPressed: _prevQ, // 첫 단계에선 나가기
                  icon: Icon(_q == 0 ? Icons.close_rounded : Icons.arrow_back_rounded,
                      size: 24, color: AppColors.textPrimary),
                ),
                Expanded(
                  child: Row(
                    children: [
                      for (var i = 0; i < _totalQ - 1; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          child: AnimatedContainer(
                            duration: AppMotion.fast,
                            height: 4,
                            decoration: BoxDecoration(
                              color: i <= (_q == 0 ? 0 : _q - 1) ? AppColors.primary : AppColors.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text('${_q == 0 ? 1 : _q}/${_totalQ - 1}',
                      textAlign: TextAlign.center, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _contentScrollCtrl,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              child: FadeTransition(
                opacity: _fadeAnim,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_qHeads[_q], style: _headStyle),
                    if (_qSubs[_q].isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _subText(_qSubs[_q].replaceFirst('{min}', wonText(minWagePerHour))),
                    ],
                    const SizedBox(height: 24),
                    _buildQ(),
                  ],
                ),
              ),
            ),
          ),
          // 다음 버튼은 화면 맨 아래 고정 (급구·토스) — 단계마다 내용 길이 따라 위치가 바뀌었다.
          // 키보드가 올라오면 그 위로 같이 올라온다(Scaffold resizeToAvoidBottomInset).
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            decoration: const BoxDecoration(
              color: AppColors.bgCard,
              boxShadow: AppShadows.bottomNav, // 다른 화면 하단 버튼 띠(AppBottomBar)와 같은 모양
            ),
            child: _q == _totalQ - 1
                ? _NextBtn(
                    onTap: _suspLoaded && !(_suspension?.isSuspended ?? false)
                        ? _nextQ
                        : null,
                    label:
                      !_suspLoaded
                          ? '계정 확인 중…'
                          : (_suspension?.isSuspended ?? false)
                          ? '정지된 계정'
                          : '다 적었어요',
                )
                : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 못 넘어가는 이유는 버튼 위 한 줄로 — 버튼 글자는 '다음' 하나
                    if (!_canNext)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_nextLabel, style: AppTextStyles.body2),
                      ),
                    _NextBtn(onTap: _canNext ? _nextQ : null, label: '다음'),
                  ],
                ),
          ),
        ],
      ),
    );
  }

  static final _headStyle = AppTextStyles.h2.copyWith(fontSize: 22, height: 1.35); // 24·800은 갤럭시에서 너무 컸다(12-07)

  /// 부제 — *별표* 사이를 진하게 (핵심 숫자 강조)
  Widget _subText(String s) {
    final parts = s.split('*');
    return Text.rich(TextSpan(
      style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            // 파랑은 누르는 것에만(DESIGN.md CTA Blue) — 강조는 진한 글씨로
            style: i.isOdd ? const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700) : null,
          ),
      ],
    ));
  }

  Widget _buildQ() {
    switch (_q) {
      case 0:
        return _buildQ1();
      case 1:
        return _buildQ0();
      case 2:
        return _buildQ2();
      case 3:
        return _buildQ3();
      case 4:
        return _buildQ5();
      case 5:
        return _buildQ6();
      default:
        return const SizedBox();
    }
  }

  // 하는 일 + 제목 (12-08 시안 2단계) — 칩을 누르면 제목이 만들어진다
  String _autoTitle() {
    final head = _major.split('·').first;
    return _tasks.isEmpty ? '' : '$head ${_tasks.join('·')}';
  }

  void _toggleTask(String t) {
    final auto = _title.isEmpty || _title == _autoTitle(); // 직접 고친 제목은 덮지 않는다
    setState(() {
      _tasks.contains(t) ? _tasks.remove(t) : _tasks.add(t);
      _category = _tasks.isEmpty ? '' : _tasks.first;
      if (auto) {
        _title = _autoTitle();
        _titleCtrl.text = _title;
      }
    });
    _scheduleDraftSave();
  }

  Widget _buildQ0() {
    final subs = [for (final c in jobCategories) if (c.name == _major) ...c.sub];
    // 지난 공고·사진으로 채운 직종도 칩에 켜져 보이게
    if (!_tasks.contains(_category)) _tasks = _category.isEmpty ? [] : [_category];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in subs)
              ChoiceChip(
                label: Text(t),
                selected: _tasks.contains(t),
                showCheckmark: false,
                onSelected: (_) => _toggleTask(t),
                labelStyle: AppTextStyles.body1.copyWith(
                  fontWeight: _tasks.contains(t) ? FontWeight.w600 : FontWeight.w400,
                  color: _tasks.contains(t) ? AppColors.primaryDark : AppColors.textPrimary,
                ),
                selectedColor: AppColors.primaryLight,
                backgroundColor: AppColors.bgCard,
                side: BorderSide(color: _tasks.contains(t) ? AppColors.primary : AppColors.border, width: 1.5),
                shape: const StadiumBorder(),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text('공고 제목', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600, color: AppColors.textBody)),
        TextField(
          controller: _titleCtrl,
          textInputAction: TextInputAction.done,
          maxLength: 40, // 목록에서 잘리지 않는 길이
          onChanged: (v) {
            setState(() => _title = v.trim());
            _scheduleDraftSave();
          },
          onSubmitted: (_) {
            if (_canNext) _nextQ();
          },
          style: const TextStyle(fontSize: AppFontSize.titleLg, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          decoration: const InputDecoration(
            hintText: '예) 카페 주말 홀서빙',
            hintStyle: TextStyle(fontSize: AppFontSize.buttonLg, color: AppColors.textSecondary, fontWeight: FontWeight.w400),
            contentPadding: EdgeInsets.symmetric(vertical: 14),
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        Text('알바생이 목록에서 가장 먼저 보는 한 줄이에요 · ${_title.length}/40', style: AppTextStyles.body2),
        // '알바'처럼 짧은 제목은 막지 않고 예시만 — 무슨 일인지 보여야 지원한다
        if (_title.isNotEmpty && _title.replaceAll(' ', '').length < 5)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('어디서 무슨 일인지 적어 주세요. 예) 카페 주말 홀서빙', style: AppTextStyles.body2),
          ),
      ],
    );
  }

  /// 업종 단계 아래 — 지난 공고로 한 번에, 사진·카톡으로 맡기기, 채용 홍보
  List<Widget> _startHelpers() => [
      // 지난 공고로 채우기 — '공고 올리기' 앞의 선택 시트를 없애고 여기로 (2026-10, 대표)
      if (_recentJobs.isNotEmpty) ...[
        const SizedBox(height: 32),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            const Expanded(child: Text('지난 공고로 한 번에 채우기', style: AppTextStyles.h3)),
            GestureDetector(
              onTap: () async {
                final job = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SelectPreviousJobScreen()),
                );
                if (job != null) _fillFromRecent(job);
              },
              child: Text('전체 보기', style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final j in _recentJobs) _recentJobCard(j),
      ],
      // 사진·카톡 두 길을 한 줄로 접는다 — 제목 화면에 시작 길이 넷이라 다시 고르게 했다(12-05 디자인 점수)
      const SizedBox(height: 20),
      InkWell(
        onTap: () => setState(() => _altOpen = !_altOpen),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            const Expanded(child: Text('직접 쓰기 어려우세요? 카톡으로 맡기기', style: AppTextStyles.body1)),
            Icon(_altOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.textTertiary),
          ]),
        ),
      ),
      if (_altOpen) ...[
      const SizedBox(height: 6),
      // 카톡으로 맡기기 — 직접 쓰기 번거로운 사장님은 채널 채팅으로 대행 접수 (2026-11-23, 할 일판 #173)
      Material(
        color: AppColors.bgCard,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () => launchUrl(Uri.parse(kakaoChannelChatUrl('app_post_job')), mode: LaunchMode.externalApplication),
          child: const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline_rounded, color: AppColors.textSecondary),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('카카오톡으로 맡기기', style: AppTextStyles.body1),
                      SizedBox(height: 2),
                      Text('구인 내용만 보내주시면 대신 올려드려요 · 첫 1건 무료', style: AppTextStyles.caption),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.textTertiary),
              ],
            ),
          ),
        ),
      ),
      ],
      // '채용 홍보만 맡기기' — 12-09엔 홈 고르기 창에 있었는데 12-14 리팩에서 그 창을 없애고 여기 글자 링크로
      if (adEntryOn.value) ...[
        const SizedBox(height: 4),
        Center(child: AppTextLink('공고 대신 광고만 하고 싶어요', gray: true, onPressed: () => openAds(Navigator.of(context)))),
      ],
    ];

  Widget _recentJobCard(Map<String, dynamic> j) {
    final cat = '${j['category'] ?? ''}';
    final major = majorOfCategory(cat);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.bgCard,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () => _fillFromRecent(j),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (cat.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.bgMuted,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                          ),
                          child: Text(
                            major.isEmpty || major == cat ? cat : '$major › $cat',
                            style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.meta),
                          ),
                        ),
                      Text(
                        '${j['title'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          formatJobPay('${j['pay'] ?? ''}', '${j['pay_type'] ?? ''}', includeType: true),
                          if ('${j['location'] ?? ''}'.isNotEmpty) '${j['location']}',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text('채우기',
                      style: AppTextStyles.btnMd.copyWith(color: AppColors.primary)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _flyerCard() => Material(
        color: AppColors.primaryLight,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.primary, width: 1),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: _photoDrafting ? null : _fillFromPhoto,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                const Iljui(size: 36, mood: IljuiMood.happy),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('전단·공고문 있으세요?', style: AppTextStyles.h3),
                      SizedBox(height: 3),
                      Text('사진 한 장이면 아리가 칸을 채우고, 그 그림도 공고에 붙여요', style: AppTextStyles.body2),
                    ],
                  ),
                ),
                if (_photoDrafting)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  const Icon(Icons.chevron_right, color: AppColors.textTertiary),
              ],
            ),
          ),
        ),
      );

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
        if (cat.isNotEmpty && majorOfCategory(cat).isNotEmpty) { _category = cat; _majorCat = majorOfCategory(cat); filled++; }
        if (d['payType'] is String) { _payType = d['payType']; filled++; }
        if (d['pay'] is num) { _pay = (d['pay'] as num).toInt(); _payCtrl.text = NumberFormat('#,###').format(_pay); filled++; }
        final st = _parseTime(d['startTime']?.toString()), et = _parseTime(d['endTime']?.toString());
        if (st != null) { _startTime = st; filled++; }
        if (et != null) { _endTime = et; filled++; }
        final sd = DateTime.tryParse(d['startDate']?.toString() ?? ''), ed = DateTime.tryParse(d['endDate']?.toString() ?? '');
        if (sd != null) { _startDate = sd; _endDate = ed ?? sd; filled++; }
        if (d['headcount'] is num) { _headcount = (d['headcount'] as num).toInt(); filled++; }
        if (d['description'] is String) { _description = d['description']; _descCtrl.text = _description; filled++; }
      });
      _scheduleDraftSave();
      _trackPost('job_post_fill_from_photo');
      final photo = File(x.path);
      final room = _images.length + _imageUrls.length < _kMaxImages;
      if (room) setState(() => _images.add(photo)); // 기본은 붙인다 — 알바생이 상세에서 그대로 본다
      final keep = await _askAttachFlyer(filled, photo, room);
      if (!mounted) return;
      if (room && !keep) setState(() => _images.remove(photo));
      _trackPost('job_post_flyer_attach', properties: {'attached': room && keep});
    } catch (e) {
      if (mounted) _showError(e is AIGenerationException ? e.message : '사진을 읽지 못했어요. 다시 시도해주세요.');
    } finally {
      if (mounted) setState(() => _photoDrafting = false);
    }
  }

  /// 지난 공고로 모든 단계를 채우고 안내 — 이후 단계는 '다음'만 눌러 확인하면 된다
  void _fillFromRecent(Map<String, dynamic> job) {
    _fillFromJob(job);
    _goToStep(3); // 업종·제목·근무지는 그대로 — 날짜부터 확인(12-08 시안)
    _trackPost('job_post_fill_from_recent');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(_startDate == null ? '지난 공고로 채웠어요. 근무 날짜만 골라 주세요' : '지난 공고로 채웠어요. 단계마다 확인해 주세요'),
        ),
      );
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
                  activeTrackColor: AppColors.primary,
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

  // 업종 (12-08 시안 1단계) — 네모 칸 넷씩, 앱 아이콘 + 이름
  Widget _buildQ1() {
    final picked = _major;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 전단 한 장으로 시작 — 접힌 메뉴 안에선 45일 72명 중 7명만 썼다(12-21 대표 시안)
        if (picked.isEmpty) ...[
          _flyerCard(),
          const SizedBox(height: 20),
        ],
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.86,
          children: [
            for (final cat in jobCategories)
              _catTile(cat, picked == cat.name),
          ],
        ),
        // 12-14 리팩: 업종을 고르면 같은 화면 아래에 하는 일·제목(예전 2단계)
        if (picked.isNotEmpty) ...[
          const SizedBox(height: 24),
          _buildQ0(),
        ] else
          ..._startHelpers(),
      ],
    );
  }

  Widget _catTile(JobCategory cat, bool on) => Semantics(
    button: true,
    selected: on,
    label: cat.name,
    child: GestureDetector(
      onTap: () {
        if (on) return;
        final auto = _title == _autoTitle();
        setState(() {
          // 업종을 바꾸면 고른 일·자동 제목은 지운다(직접 쓴 제목은 둔다)
          _majorCat = cat.name;
          _tasks = [];
          _category = '';
          if (auto) {
            _title = '';
            _titleCtrl.clear();
          }
        });
        _scheduleDraftSave();
        // 12-14 리팩: 하는 일·제목이 같은 화면 아래에 생긴다 — 화면 밖이라 못 보던 것, 내려서 보여 준다
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_contentScrollCtrl.hasClients) {
            _contentScrollCtrl.animateTo(_contentScrollCtrl.position.maxScrollExtent,
                duration: AppMotion.slow, curve: AppMotion.out);
          }
        });
      },
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: on ? AppColors.primaryLight : AppColors.bgCard,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: on ? AppColors.primary : AppColors.border, width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(cat.icon, size: 24, color: on ? AppColors.primaryDark : AppColors.textSecondary),
            const SizedBox(height: 4),
            Text(
              // 네모 폭에 맞게 '·'에서 줄을 바꾼다
              cat.name.replaceFirst('·', '·\n'),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: AppTextStyles.body2.copyWith(
                fontSize: AppFontSize.meta,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: on ? AppColors.primaryDark : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    ),
  );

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
      setState(() {
        _location = address;
        _locationCity = _extractCity(address);
        _lat = pos.latitude;
        _lng = pos.longitude;
      });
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
    label: _gpsLoading ? '위치 찾는 중…' : '지금 있는 곳으로 찾기',
    icon: Icons.my_location_rounded,
    onPressed: _gpsLoading ? null : _useCurrentLocation,
    height: 48,
  );

  // 단기 근무 날짜 — 오늘부터 나흘 타일 + 그 밖은 달력 (급구 시안)
  Widget _dateTiles(DateTime today) {
    const wd = ['월', '화', '수', '목', '금', '토', '일'];
    Widget tile({required bool sel, required VoidCallback onTap, required Widget child, required String label, double? width}) =>
        Semantics(
          button: true,
          selected: sel,
          label: label,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              width: width,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sel ? AppColors.primaryLight : AppColors.bgMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: sel ? AppColors.primary : Colors.transparent, width: 1.5),
              ),
              child: child,
            ),
          ),
        );

    final quick = [for (var i = 0; i < 4; i++) today.add(Duration(days: i))];
    final picked = _startDate != null && !quick.any((d) => isSameDay(_startDate, d));
    return Row(
      children: [
        for (final d in quick) ...[
          tile(
            width: 58,
            sel: isSameDay(_startDate, d),
            label: '${d.month}월 ${d.day}일 근무',
            onTap: () => setState(() {
              _startDate = d;
              _endDate = d;
            }),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(d == today ? '오늘' : wd[d.weekday - 1],
                    style: AppTextStyles.body2.copyWith(
                        fontSize: AppFontSize.meta,
                        color: isSameDay(_startDate, d) ? AppColors.primary : AppColors.textSecondary)),
                Text('${d.day}',
                    style: AppTextStyles.h3.copyWith(
                        color: isSameDay(_startDate, d) ? AppColors.primary : AppColors.textPrimary)),
              ],
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: tile(
            sel: picked,
            label: '근무 날짜 달력에서 고르기',
            onTap: () async {
              final p = await pickDateSheet(
                context,
                title: '근무 날짜 선택',
                initial: _startDate,
                firstDate: today,
                lastDate: today.add(const Duration(days: 365)),
              );
              if (p != null) {
                setState(() {
                  _startDate = p;
                  _endDate = p;
                });
              }
            },
            child: Text(
              picked ? DateFormat('M월 d일 (E)', 'ko_KR').format(_startDate!) : '날짜 선택',
              style: AppTextStyles.body1.copyWith(
                fontSize: AppFontSize.button,
                fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                color: picked ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 주소 검색 → 좌표까지. 취소하면 null.
  /// 주 근무지와 추가 근무지가 같은 경로를 쓰도록 모아둔다.
  Future<JobLocation?> _searchAddress() async {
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

    return JobLocation(
      address: result.address,
      locationCity: _extractCity(result.address),
      lat: lat,
      lng: lng,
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
    final picked = await _searchAddress();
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
  }

  Widget _buildExtraLocations() {
    final canAdd = _extraLocations.length < _maxExtraLocations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '추가 근무지',
          style: TextStyle(
            fontSize: AppFontSize.caption,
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
          '근무지가 여러 곳이면 추가하세요. 각 지역 구직자에게 노출됩니다.\n'
          '무료 공고는 2곳까지, 바로 공개는 5곳까지 노출돼요.',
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
                      tooltip: '닫기',
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      onPressed:
                          () => setState(() => _extraLocations.removeAt(i)),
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

  // Q2: 근무지
  /// 지난 공고 근무지(좌표 있는 것, 겹치지 않게 둘까지) — 누르면 바로 채운다(12-08 시안 '저장된 근무지')
  List<Map<String, dynamic>> get _pastPlaces {
    final seen = <String>{};
    return [
      for (final j in _recentJobs)
        if ('${j['location'] ?? ''}'.isNotEmpty && (j['lat'] as num? ?? 0) != 0 && seen.add('${j['location']}')) j,
    ].take(2).toList();
  }

  Widget _buildQ2() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_location.isEmpty && _pastPlaces.isNotEmpty) ...[
        Text('지난 근무지', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
        for (final j in _pastPlaces)
          AppRow(
            leading: const Icon(Icons.place_outlined, size: 22, color: AppColors.textSecondary),
            title: '${j['location']}',
            trailing: Text('고르기', style: AppTextStyles.body2.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
            onTap: () {
              setState(() {
                _location = '${j['location']}';
                _locationCity = '${j['location_city'] ?? ''}';
                _lat = (j['lat'] as num).toDouble();
                _lng = (j['lng'] as num?)?.toDouble() ?? 0.0;
              });
              _scheduleDraftSave();
            },
          ),
        const SizedBox(height: 16),
        Text('다른 곳 찾기', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
      ],
      Semantics(
        button: true,
        label:
            _location.isNotEmpty
                ? '근무지 주소 $_location, 변경하려면 두 번 탭'
                : '근무지 주소 검색',
        child: GestureDetector(
          onTap: () async {
            final picked = await _searchAddress();
            if (picked == null || !mounted) return;
            // 좌표가 없으면 거리 필터에 안 걸려서 등록해도 근처 구직자에게 안 보인다.
            // 추가 근무지는 원래 막고 있었는데 주 근무지만 빠져 있었다 —
            // 실측(2026-09-13): 6월 이후 공고 566건 중 23건이 좌표 없이 등록됐다.
            if (!picked.hasGeo) {
              _trackFail('location_no_coordinates', {
                'scope': 'main',
                'address': picked.address,
              });
              // 좌표는 기기 geocoder 로 얻는데(kpostal 내부), 이게 실패하는 기기가
              // 있다. 아래 '현재 위치로 설정' 은 GPS 를 직접 쓰므로 그 경로를 안내한다.
              _showError(
                '이 주소의 좌표를 찾지 못했어요.\n'
                '가게에 계시다면 아래 «지금 있는 곳으로 찾기»를 눌러 주세요.',
              );
              return;
            }
            setState(() {
              _location = picked.address;
              _locationCity = picked.locationCity ?? '';
              _lat = picked.lat;
              _lng = picked.lng;
            });
          },
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: _underlineBox,
            child: Row(
              children: [
                const Icon(Icons.search_rounded, size: 20, color: AppColors.textTertiary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _location.isNotEmpty ? _location : '건물명, 도로명, 지번으로 검색',
                    style: AppTextStyles.body1.copyWith(
                      fontSize: AppFontSize.buttonLg,
                      color: _location.isNotEmpty ? AppColors.textPrimary : AppColors.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      _gpsButton(),
      if (_lat != 0 && _lng != 0) ...[
        const SizedBox(height: 12),
        JobMapPreview(lat: _lat, lng: _lng, height: 168),
        Builder(builder: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearby());
          if (_nearby == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _nearbyFew
                  ? '근처 5km 활동 알바생 $_nearby명 · 이 근처는 알바생이 적어 지원이 늦을 수 있어요'
                  : '근처 5km 활동 알바생 $_nearby명',
              style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
            ),
          );
        }),
      ],
      if (_location.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: '상세 주소 '),
            TextSpan(text: '(선택)', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary, fontWeight: FontWeight.w400)),
          ]),
          style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _locDetailCtrl,
          maxLength: 100,
          onChanged: (_) => _scheduleDraftSave(),
          decoration: const InputDecoration(hintText: '예) 2층, 정문 옆 카페', counterText: ''),
        ),
        const SizedBox(height: 24),
        _buildExtraLocations(),
      ],
    ],
  );

  // Q3: 날짜 + 시간
  Widget _buildQ3() {
    final today = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    const days = ['월', '화', '수', '목', '금', '토', '일'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSegment<bool>(
          items: const [(true, '하루'), (false, '한 달 넘게')],
          value: _isShortTerm,
          onChanged: (short) {
            if (short == _isShortTerm) return;
            setState(() {
              _isShortTerm = short;
              if (short) {
                if (_payType == '월급') _payType = '시급';
              } else {
                _startDate = null;
                _endDate = null;
                _payType = '월급';
              }
            });
          },
        ),
        const SizedBox(height: 20),

        if (_isShortTerm) ...[
          _dateTiles(today),
        ] else ...[
          Row(
            children: [
              _SmallToggle(
                '요일 지정',
                _longTermMode == '요일 지정',
                () => setState(() {
                  _longTermMode = '요일 지정';
                  _negotiationText = '';
                }),
              ),
              const SizedBox(width: 10),
              _SmallToggle(
                '요일 협의',
                _longTermMode == '요일 협의',
                () => setState(() {
                  _longTermMode = '요일 협의';
                  _weekdays.clear();
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_longTermMode == '요일 지정')
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  days.map((d) {
                    final sel = _weekdays.contains(d);
                    return Semantics(
                      button: true,
                      selected: sel,
                      label: '$d요일',
                      child: GestureDetector(
                        onTap:
                            () => setState(() {
                              sel ? _weekdays.remove(d) : _weekdays.add(d);
                            }),
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: sel ? AppColors.primary : AppColors.bgMuted,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Center(
                            child: Text(
                              d,
                              style: TextStyle(
                                fontSize: AppFontSize.body1,
                                fontWeight: FontWeight.w800,
                                color: sel ? Colors.white : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
            )
          else ...[
            TextField(
              controller: _negoCtrl,
              onChanged: (v) => setState(() => _negotiationText = v),
              style: const TextStyle(fontSize: AppFontSize.body1, color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: '예) 주 3회, 주중 오후 가능',
                hintStyle: const TextStyle(fontSize: AppFontSize.button, color: AppColors.textSecondary),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '비워두면 요일 협의로 등록돼요.',
              style: TextStyle(fontSize: AppFontSize.caption, color: AppColors.textSecondary),
            ),
          ],
        ],
        const SizedBox(height: 20),
        const Divider(height: 1, color: AppColors.borderSub),
        const SizedBox(height: 16),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _timeNegotiable = !_timeNegotiable),
          child: Row(
            children: [
              Icon(
                _timeNegotiable
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 22,
                color: _timeNegotiable ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                '근무시간 협의',
                style: AppTextStyles.body2.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (_timeNegotiable) ...[
          const SizedBox(height: 6),
          Text(
            '시간은 지원자와 채팅으로 정해요. 일급이라면 하루 몇 시간 기준인지 본문에 적어주세요.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          // 12-14 제품(1500): 끝난 공고 중 시간 안 적은 공고 58%가 지원 0명 — 막지 않고 한 줄만
          const SizedBox(height: 2),
          Text('시간을 적은 공고가 지원을 더 받아요.', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
        ],
        const SizedBox(height: 10),
        // 자주 쓰는 시간은 한 번에(12-08 시안) — 다른 시간은 아래 칸에서
        if (!_timeNegotiable) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (sh, eh) in const [(9, 13), (10, 19), (18, 22)])
                ChoiceChip(
                  label: Text('${'$sh'.padLeft(2, '0')}:00–$eh:00'),
                  selected: _startTime == TimeOfDay(hour: sh, minute: 0) && _endTime == TimeOfDay(hour: eh, minute: 0),
                  showCheckmark: false,
                  onSelected: (_) {
                    setState(() {
                      _startTime = TimeOfDay(hour: sh, minute: 0);
                      _endTime = TimeOfDay(hour: eh, minute: 0);
                    });
                    _scheduleDraftSave();
                  },
                  labelStyle: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                  selectedColor: AppColors.primaryLight,
                  backgroundColor: AppColors.bgCard,
                  side: WidgetStateBorderSide.resolveWith((st) => BorderSide(
                      color: st.contains(WidgetState.selected) ? AppColors.primary : AppColors.border, width: 1.5)),
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (!_timeNegotiable)
          Row(
            children: [
              Expanded(child: _TimeInputCard(label: '시작 시간', time: _startTime, onTap: _showTimeSheet)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('—', style: TextStyle(color: AppColors.textTertiary)),
              ),
              Expanded(child: _TimeInputCard(label: '종료 시간', time: _endTime, onTap: _showTimeSheet)),
            ],
          ),
        // 근무시간 요약 — 누를 수 없는 정보라 회색 면 (익일·총 시간을 짚는다)
        if (!_timeNegotiable && _startTime != null && _endTime != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.bgMuted,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Column(
              children: [
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: '총 근무시간  '),
                    TextSpan(
                      text: '${_workMins() ~/ 60}시간${_workMins() % 60 == 0 ? '' : ' ${_workMins() % 60}분'}',
                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                    ),
                  ]),
                  style: AppTextStyles.body1,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (_isShortTerm && _startDate != null) DateFormat('M월 d일(E)', 'ko_KR').format(_startDate!),
                    '${_fmt12(_startTime!)} ~ ${_toMin(_endTime!) <= _toMin(_startTime!) ? '다음 날 ' : ''}${_fmt12(_endTime!)}',
                  ].join(' '),
                  style: AppTextStyles.body2,
                ),
                if (_breakMinutes != null) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: AppColors.border),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _summaryCell('실제 근무', _hm(_workMins() - _breakMinutes!)),
                      _summaryCell('휴게시간', _breakMinutes == 0 ? '없음' : _hm(_breakMinutes!)),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('휴게시간', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in const [0, 30, 60, 90])
                if (m < _workMins())
                  ChoiceChip(
                    label: Text(m == 0 ? '없음' : _hm(m)),
                    selected: _breakMinutes == m,
                    showCheckmark: false,
                    // 다시 누르면 '안 정함'으로
                    onSelected: (_) => setState(() => _breakMinutes = _breakMinutes == m ? null : m),
                    labelStyle: AppTextStyles.body2.copyWith(
                      fontSize: AppFontSize.button,
                      color: _breakMinutes == m ? Colors.white : AppColors.textPrimary,
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.bgCard,
                    side: BorderSide(color: _breakMinutes == m ? AppColors.primary : AppColors.border),
                    shape: const StadiumBorder(),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  static String _hm(int mins) =>
      mins % 60 == 0 ? '${mins ~/ 60}시간' : mins < 60 ? '$mins분' : '${mins ~/ 60}시간 ${mins % 60}분';

  Widget _summaryCell(String label, String value) => Expanded(
    child: Column(
      children: [
        Text(label, style: AppTextStyles.body2),
        const SizedBox(height: 2),
        Text(value, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700)),
      ],
    ),
  );

  static String _fmt12(TimeOfDay t) =>
      '${t.period == DayPeriod.am ? '오전' : '오후'} ${t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _showTimeSheet() async {
    final start = _startTime ?? TimeOfDay.now();
    final r = await pickTimeRangeSheet(
      context,
      start: start,
      end: _endTime ?? start.replacing(hour: (start.hour + 1) % 24),
    );
    if (r == null || !mounted) return;
    setState(() {
      _startTime = r.$1;
      _endTime = r.$2;
    });
    _validatePay();
  }

  // Q5: 급여
  Widget _buildQ5() {
    final fmt = NumberFormat('#,###');
    final payTypes =
        _isShortTerm
            ? ['시급', '일급', '주급', '협의']
            : ['시급', '월급', '일급', '주급', '협의'];
    final isNegotiable = isNegotiablePayType(_payType);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 급여 유형: 한 줄 칸 나누기 (알약 Wrap은 Container alignment 때문에 한 줄씩 꽉 찼다)
        AppSegment<String>(
          items: [for (final t in payTypes) (t, t)],
          value: _payType,
          onChanged: (t) {
            // 단위만 바꾼다 — '월급 금액 아닌가요?'를 보고 단위를 고치면 금액을 다시 쳐야 했다
            setState(() => _payType = t);
            _validatePay();
          },
        ),
        const SizedBox(height: 12),

        // ── 직접 입력 필드
        if (isNegotiable)
          // 12-14 제품(1500): 급여 협의 공고 56%가 지원 0명 — 막지 않고 한 줄만
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('공고엔 \'급여 협의\'로 보여요. 정산 방식은 공고 내용에 적어 주세요.', style: AppTextStyles.body2),
            const SizedBox(height: 2),
            Text('급여를 적은 공고가 지원을 더 받아요.', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          ])
        else
          TextField(
            controller: _payCtrl,
            keyboardType: TextInputType.number,
            style: AppTextStyles.h2.copyWith(fontWeight: FontWeight.w600),
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              const CommaNumberInputFormatter(),
            ],
            decoration: InputDecoration(
              hintText:
                  _payType == '월급'
                      ? '예) 2,500,000'
                      : _payType == '주급'
                      ? '예) 412,800'
                      : _payType == '시급'
                      ? '예) ${NumberFormat('#,###').format(minWagePerHour)}'
                      : '예) 100,000',
              suffixText: _payType == '시급' ? '원/시간' : '원',
              // 최저시급은 위 부제에 이미 있다 — 여기선 부제에 없는 것만
              helperText:
                  _hourlyFromDaily != null
                      ? '시급으로 ${fmt.format(_hourlyFromDaily)}원'
                      : _payType == '월급'
                      ? '월급은 최저 ${fmt.format(_minMonthlyPay())}원 이상${_minMonthlyPay() == minWagePerHour * 209 ? ' (주 40시간 기준)' : ' (고른 요일·시간 기준)'}'
                      : null,
              helperStyle: AppTextStyles.body2,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onChanged: (v) {
              final n = v.replaceAll(RegExp(r'[^0-9]'), '');
              setState(() => _pay = n.isEmpty ? 0 : int.parse(n));
              _validatePay();
            },
          ),
        if (_payWarning != null) ...[
          const SizedBox(height: 8),
          Text(_payWarning!, style: AppTextStyles.body2.copyWith(color: AppColors.error, fontWeight: FontWeight.w600)),
        ],

        // ── 급여 단위 되묻기 (입력 자리에서)
        if (_payUnitMsg case final msg? when _payUnitAckFor != '$_payType:$_pay') ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: AppColors.warningLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(msg, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
                ),
                AppTextLink(
                  '맞아요',
                  onPressed: () => setState(() => _payUnitAckFor = '$_payType:$_pay'),
                ),
              ],
            ),
          ),
        ],

        // ── 같은 업종 급여 리포트 (SQL 통계 + Gemini 요약). 보조 행동이라 글자 링크 하나 — 'AI'를 앞세우지 않는다
        if (_category.isNotEmpty) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: AppTextLink(
              '이 업종 다른 공고는 얼마 주나요? >',
              onPressed: () async {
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
                    builder:
                        (_) => WageReportScreen(
                          category: _category,
                          locationCity: _locationCity.isNotEmpty ? _locationCity : null,
                          payType: _payType,
                          currentPay: _pay > 0 ? _pay : null,
                          hours: (_workMins() / 60).round().clamp(1, 24),
                        ),
                  ),
                );
              },
            ),
          ),
        ],

        // ── 당일지급 토글 (월급 제외)
        if (_pay > 0 &&
            _payWarning == null &&
            _payType != '월급' &&
            !isNegotiablePayType(_payType)) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('당일 지급', style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('일 끝나면 그날 바로 줘요', style: AppTextStyles.body2),
                  ],
                ),
              ),
              Switch.adaptive(
                value: _isSameDayPay,
                activeTrackColor: AppColors.primary,
                onChanged: (v) => setState(() => _isSameDayPay = v),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// 일급을 근무시간으로 나눈 시급 — 시간이 정해진 일급일 때만
  int? get _hourlyFromDaily =>
      _payType == '일급' && _pay > 0 && !_timeNegotiable && _startTime != null && _endTime != null && _workMins() > 0
          ? (_pay * 60 / (_workMins() - (_breakMinutes ?? 0)).clamp(1, 1440)).round()
          : null;

  // Q6: 공고 내용
  Widget _buildQ6() {
    final total = _images.length + _imageUrls.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 공고문 대신 쓰기 — 칸 위 글자 링크 하나 (보조 행동, 급구 시안)
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text('상세 내용',
                  style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            ),
            if (!_isAIGenerating && _aiQuotaLoaded && _aiQuotaRemaining > 0)
              Text('이번 달 $_aiQuotaRemaining회', style: AppTextStyles.body2),
            AppTextLink(
              _isAIGenerating ? '아리가 쓰는 중…' : '아리가 대신 써 주기', // 아리 표시로 통일(12-08 E)
              onPressed:
                  _isAIGenerating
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
        const SizedBox(height: 4),
        Container(
          // 여러 줄 글은 밑줄 대신 흰 칸 + 얇은 테두리(회색 덩어리 빼기, 12-07)
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: TextField(
            controller: _descCtrl,
            maxLines: null,
            minLines: 5,
            keyboardType: TextInputType.multiline,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontSize: AppFontSize.buttonLg, color: AppColors.textPrimary, height: 1.6),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              hintText: '근무 내용, 환경, 혜택 등을 자유롭게 적어주세요',
              hintStyle: const TextStyle(
                fontSize: AppFontSize.body2,
                color: AppColors.textSecondary,
                height: 1.6,
              ),
            ),
            onChanged: (v) {
              setState(() => _description = v);
              _scheduleDraftSave();
            },
          ),
        ),

        if (_descAutoFilled) ...[
          const SizedBox(height: 6),
          const Text('빈칸으로 둔 줄은 빼고 올라가요', style: AppTextStyles.caption),
        ],
        // ── 장기 공고 전용 필드 ──────────────────────────
        if (!_isShortTerm) ...[
          const SizedBox(height: 20),
          // 상시모집 토글
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '상시모집',
                      style: TextStyle(
                        fontSize: AppFontSize.body2,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '종료일 없이 계속 모집합니다',
                      style: TextStyle(fontSize: AppFontSize.caption, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Semantics(
                toggled: _isAlwaysOpen,
                label: '상시모집, 종료일 없이 계속 모집',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _isAlwaysOpen = !_isAlwaysOpen),
                  child: AnimatedContainer(
                    duration: AppMotion.fast,
                    width: 46,
                    height: 26,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                      color: _isAlwaysOpen ? AppColors.primary : AppColors.border,
                    ),
                    child: AnimatedAlign(
                      duration: AppMotion.fast,
                      alignment:
                          _isAlwaysOpen
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.all(3),
                        width: 20,
                        height: 20,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 자격요건
          const Text(
            '자격요건 (선택)',
            style: TextStyle(
              fontSize: AppFontSize.body2,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bgMuted,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: TextField(
              controller: _requiredCertsCtrl,
              onChanged: (_) => _scheduleDraftSave(),
              style: const TextStyle(
                fontSize: AppFontSize.button,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '예) 건설업 이수증, 현장 경력 1개월',
                hintStyle: TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // 복리후생
          const Text(
            '복리후생 (선택)',
            style: TextStyle(
              fontSize: AppFontSize.body2,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bgMuted,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: TextField(
              controller: _welfareCtrl,
              onChanged: (_) => _scheduleDraftSave(),
              style: const TextStyle(
                fontSize: AppFontSize.button,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '예) 4대보험, 안전장구류 지급, 식대 별도',
                hintStyle: TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary),
              ),
            ),
          ),
        ],

        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              Expanded(child: Text('모집 인원', style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: '한 명 줄이기',
                onPressed: _headcount > 1 ? () => setState(() => _headcount--) : null,
                icon: const Icon(Icons.remove_rounded, size: 20),
                style: IconButton.styleFrom(side: const BorderSide(color: AppColors.border)),
              ),
              SizedBox(
                width: 56,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$_headcount', style: const TextStyle(color: AppColors.primary)),
                    const TextSpan(text: '명'),
                  ]),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h3.copyWith(fontSize: AppFontSize.titleLg),
                ),
              ),
              IconButton(
                tooltip: '한 명 늘리기',
                onPressed: _headcount < 99 ? () => setState(() => _headcount++) : null,
                icon: const Icon(Icons.add_rounded, size: 20),
                style: IconButton.styleFrom(side: const BorderSide(color: AppColors.border)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: '매장 사진 '),
            TextSpan(text: '(선택)', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
          ]),
          style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 80,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Semantics(
                button: true,
                label: '사진 추가',
                child: GestureDetector(
                  onTap: _pickImages,
                  child: Container(
                    width: 80,
                    height: 80,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: AppColors.bgMuted,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.photo_camera_outlined, color: AppColors.textSecondary, size: 24),
                        const SizedBox(height: 4),
                        Text('$total / $_kMaxImages', style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.meta)),
                      ],
                    ),
                  ),
                ),
              ),
              ..._imageUrls.asMap().entries.map(
                (e) => _ImgThumb(
                  Image.network(
                    e.value,
                    width: 80,
                    height: 80,
                    cacheWidth: 240,
                    fit: BoxFit.cover,
                  ),
                  () => setState(() {
                    _deleteImageUrls.add(_imageUrls[e.key]);
                    _imageUrls.removeAt(e.key);
                  }),
                ),
              ),
              ..._images.asMap().entries.map(
                (e) => _ImgThumb(
                  Image.file(e.value, width: 80, height: 80, fit: BoxFit.cover),
                  () => setState(() => _images.removeAt(e.key)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        // 사장님 41%가 채팅에 번호를 직접 적었다(30일) — 전화로 받고 싶은 사장님은 켜고, 지원 기록은 남긴다
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('전화로도 지원 받기', style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('알바생이 사장님 휴대폰으로 바로 전화해요 · 전화한 알바생도 지원자 목록에 남아요', style: AppTextStyles.body2),
                ],
              ),
            ),
            Switch.adaptive(
              value: _allowPhoneApply,
              activeTrackColor: AppColors.primary,
              onChanged: (v) {
                setState(() => _allowPhoneApply = v);
                _scheduleDraftSave();
              },
            ),
          ],
        ),
        const SizedBox(height: 20),
        _ExternalApplyOption(
          enabled: _externalApplyEnabled,
          controller: _externalApplyUrlCtrl,
          onChanged: (enabled) {
            setState(() => _externalApplyEnabled = enabled);
            _scheduleDraftSave();
          },
          onUrlChanged: (_) => _scheduleDraftSave(),
        ),
        const SizedBox(height: 20),
        _LaborNotice(),
      ],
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
class _NextBtn extends StatelessWidget {
  final VoidCallback? onTap;
  final String label;
  const _NextBtn({required this.onTap, this.label = '다음'});
  // 모양은 테마 주 버튼 — 비활성은 회색, 못 넘어가는 이유는 버튼 위 안내 한 줄
  @override
  Widget build(BuildContext context) => AppPrimaryButton(onPressed: onTap, label: label, height: 54);
}

class _TimeInputCard extends StatelessWidget {
  final String label;
  final TimeOfDay? time;
  final VoidCallback onTap;

  const _TimeInputCard({required this.label, required this.time, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = time;
    final value = t == null ? null : '${t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod}:${t.minute.toString().padLeft(2, '0')}';
    return Semantics(
      button: true,
      label: t != null ? '$label ${t.hour}시 ${t.minute}분, 변경하려면 두 번 탭' : '$label 입력',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          decoration: _underlineBox,
          child: Row(
            children: [
              if (t != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Text(t.period == DayPeriod.am ? '오전' : '오후',
                      style: AppTextStyles.body2.copyWith(
                          fontSize: AppFontSize.meta, fontWeight: FontWeight.w600, color: AppColors.primary)),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  value ?? label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body1.copyWith(
                    fontSize: t != null ? AppFontSize.title : AppFontSize.body1,
                    color: t != null ? AppColors.textPrimary : AppColors.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallToggle extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SmallToggle(this.label, this.selected, this.onTap);
  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryLight : AppColors.bgMuted,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: selected ? AppColors.primary : Colors.transparent),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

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

class _ExternalApplyOption extends StatelessWidget {
  final bool enabled;
  final TextEditingController controller;
  final ValueChanged<bool> onChanged;
  final ValueChanged<String> onUrlChanged;

  const _ExternalApplyOption({
    required this.enabled,
    required this.controller,
    required this.onChanged,
    required this.onUrlChanged,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.fast,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: enabled ? AppColors.primaryLight : AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: enabled ? AppColors.primary : Colors.transparent, width: 1.5),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => onChanged(!enabled),
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Row(
              children: [
                Icon(
                  enabled
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  color: enabled ? AppColors.primary : AppColors.textSecondary,
                  size: 22,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '별도 페이지로 지원을 받을래요',
                        style: TextStyle(
                          fontSize: AppFontSize.button,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        '유료 공고에서만 쓸 수 있어요',
                        style: TextStyle(fontSize: AppFontSize.caption, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (enabled) ...[
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              onChanged: onUrlChanged,
              style: const TextStyle(
                fontSize: AppFontSize.body2,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'https://example.com/apply',
                hintStyle: const TextStyle(
                  fontSize: AppFontSize.body2,
                  color: AppColors.textTertiary,
                ),
                prefixIcon: const Icon(
                  Icons.link_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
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
          label: '공고 등록 시 알바 준수사항에 동의합니다, 자세히 보기',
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
                      '공고 등록 시 알바 준수사항에 동의합니다',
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
            leading: const Icon(Icons.gavel_rounded, size: 16, color: AppColors.primary),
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
            leading: const Icon(Icons.schedule_rounded, size: 16, color: AppColors.primary),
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
              color: AppColors.primary,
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
  /// 맨 위에 붙는 공고 요약
  final Widget? header;
  final Widget? aiReplyCard;
  final Widget? phoneInterviewCard;
  /// 근무 시작(KST 벽시계). 무료 공개가 이보다 늦으면 미리 알려준다. 장기 공고는 null
  final DateTime? workStartKst;
  final DateTime? workEndKst;
  final VoidCallback onEditSchedule;
  /// 제목 아래 근무 한 줄('12월 6일 (토) 10:00 근무')
  final String? workLabel;
  /// 서버가 FREE_LIMIT_REACHED로 막아 다시 연 경우 — 조회값과 상관없이 2a/2b로
  final bool forceFreeExhausted;
  final void Function(String event, Map<String, dynamic> props) track;
  final void Function(String reason, Map<String, dynamic> extra) trackFail;
  final String? initialChoice;
  const _PublishSheet({
    this.initialChoice,
    this.header,
    this.aiReplyCard,
    this.phoneInterviewCard,
    this.workStartKst,
    required this.workEndKst,
    required this.onEditSchedule,
    this.workLabel,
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
  bool _passCountFailed = false;
  BillingSummary? _summary;
  // 늦게 확인된 결제(iOS 지난 거래·PortOne 늦은 paid)가 지급되면 가진 이용권을 다시 읽는다
  late final PlanCheckout _checkout = PlanCheckout(source: 'publish_sheet', onRecovered: () {
    if (mounted) _loadCounts();
  });
  bool _paying = false;
  bool _acted = false;
  bool _viewTracked = false;

  /// free · instant · instant_7d · urgent · sub_many · sub_fast. 조회가 끝나야 정해진다
  String? _choice;

  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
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

  // 구독 상품 — 구독 중이면 두 번째는 못 산다. 외부 신청 공고는 무료 게시가 안 되니 9,900은 빼고
  // 안드로이드는 같은 구독을 다시 사면 30일 연장(서버) — 그것만 보인다
  bool _canSub(String plan) => _summary?.canBuySubscription(plan, isIos: Platform.isIOS) ?? false;
  bool _isExt(String plan) => _summary?.isExtension(plan, isIos: Platform.isIOS) ?? false;
  PlanProduct? get _many =>
      !_canSub('many') || widget.externalApplyEnabled ? null : _summary?.subscriptionFor('many');
  PlanProduct? get _fast => _canSub('fast') ? _summary?.subscriptionFor('fast') : null;
  String get _extNote {
    final end = _summary?.subscription?.periodEnd?.toLocal();
    return end == null ? '지금 구독 끝에서 30일 늘어나요' : '지금 구독 끝(${end.month}월 ${end.day}일)에서 30일 늘어나요';
  }

  Future<void> _loadCounts() async {
    setState(() {
      _passCountLoading = true;
      _passCountFailed = false;
    });
    final passFuture = widget.fetchPassCounts();
    final summaryFuture = BillingService.fetchSummary();
    final r = await passFuture;
    final s = await summaryFuture;
    if (!mounted) return;
    setState(() {
      _summary = s;
      _passCountLoading = false;
      if (r == null) {
        _passCountFailed = true;
      } else {
        _paidPassCount = r.instant;
        _sevenDayPassCount = r.instant7;
        _urgentPassCount = r.urgent;
      }
      var pick = publishDefaultChoice(
        state: _state,
        workSoon: _workSoon,
        hasSubscription: _hasSubscription,
        canInstantWithoutPay: _paidOk,
      );
      if (widget.initialChoice == 'instant') pick = 'instant';
      if (widget.initialChoice == 'free' && !_freeExhausted && !widget.externalApplyEnabled) pick = 'free';
      if (pick == 'free' && widget.externalApplyEnabled) pick = 'instant'; // 외부 신청 연결은 무료로 못 올린다
      if (pick == 'sub_many' && _many == null) pick = _fast != null && _workSoon ? 'sub_fast' : 'instant';
      if (pick == 'sub_fast' && _fast == null) pick = 'instant';
      // 다시 읽은 뒤 고른 구독을 더는 살 수 없으면(서버가 다른 구독을 늘려 줌 등) 처음 고를 것으로
      if (_choice == null || (_choice == 'sub_many' && _many == null) || (_choice == 'sub_fast' && _fast == null)) {
        _choice = pick;
      }
    });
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
      !_isScheduled ||
      (_scheduledDate != null &&
          _scheduledTime != null &&
          DateTime(_scheduledDate!.year, _scheduledDate!.month, _scheduledDate!.day, _scheduledTime!.hour, _scheduledTime!.minute)
              .isAfter(DateTime.now()));

  DateTime? get _reservedAt {
    if (!_isScheduled || _scheduledDate == null || _scheduledTime == null) return null;
    return DateTime(
      _scheduledDate!.year, _scheduledDate!.month, _scheduledDate!.day,
      _scheduledTime!.hour, _scheduledTime!.minute,
    );
  }

  String? get _timingError {
    final canReserve = (_choice == 'instant' && _paidOk) || _choice == 'instant_7d';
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
    _acted = true;
    widget.onPaidSubmit(_reservedAt, passType);
  }

  /// 시트 안에서 결제 → 지급 확인 뒤 [then]으로 바로 올린다. 취소·실패면 시트에 그대로 남아 다른 방법을 고를 수 있다.
  Future<void> _pay(PlanProduct p, VoidCallback then) async {
    if (_paying) return;
    if (PlanCheckout.isPending(p.id)) {
      await showAppSheet(context, title: pendingPurchaseLabel, message: notPaidYetMessage);
      return;
    }
    setState(() => _paying = true);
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
      if (r == CheckoutResult.fail) _loadCounts();
    }
  }

  void _submitFree() {
    _acted = true;
    widget.onFreeSubmit();
  }

  String get _subNote => Platform.isIOS
      ? '매월 자동 결제 · 언제든 App Store에서 해지할 수 있어요'
      : '30일 이용 · 자동으로 다시 결제되지 않아요';

  static const _refundNote = kPassRefundLine;

  /// 하단 버튼 — 버튼 글자는 행동, 무엇이 나가는지는 버튼 위 한 줄(note).
  ({String label, String? note, VoidCallback? onTap, bool loading}) get _cta {
    final s = _summary;
    if (s == null || _passCountLoading || _choice == null) {
      return (label: '올리기', note: null, onTap: null, loading: true);
    }
    if (_paying) return (label: '결제 중', note: null, onTap: null, loading: true);
    final timingError = _timingError;
    if (timingError != null) {
      return (label: '근무 일정 수정하기', note: timingError, onTap: widget.onEditSchedule, loading: false);
    }
    if (_passCountFailed && (_choice == 'instant' || _choice == 'instant_7d' || _choice == 'urgent')) {
      return (label: '다시 확인하기', note: '가진 이용권을 확인하지 못했어요', onTap: _loadCounts, loading: false);
    }
    switch (_choice) {
      case 'free':
        // 외부 신청 연결 공고는 무료로 못 올린다 — 눌러서 시트가 닫힌 뒤 오류를 보게 하지 않고 여기서 막는다
        return (label: '무료로 올리기', note: null, onTap: widget.externalApplyEnabled ? null : _submitFree, loading: false);
      case 'urgent':
        return (
          label: '긴급 호출로 올리기',
          note: _urgentPassCount == -1 ? '구독 혜택으로 올려요' : '긴급 호출 이용권 $_urgentPassCount장 중 1장을 써요',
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
          note: '7일권 $_sevenDayPassCount장 중 1장을 써요',
          onTap: () => _exec('instant_7d'),
          loading: false,
        );
      case 'sub_many':
        final p = _many!;
        return (
          label: _isExt('many') ? '${_checkout.priceLabel(p)} 결제하고 30일 연장' : '월 ${_checkout.priceLabel(p)}으로 계속 올리기',
          note: _isExt('many') ? _extNote : _subNote,
          onTap: () => _pay(p, _submitFree),
          loading: false,
        );
      case 'sub_fast':
        final p = _fast!;
        return (
          label: _isExt('fast') ? '${_checkout.priceLabel(p)} 결제하고 30일 연장' : '월 ${_checkout.priceLabel(p)}으로 바로 공개',
          note: _isExt('fast') ? _extNote : _subNote,
          onTap: () => _pay(p, () => widget.onPaidSubmit(null, 'instant')),
          loading: false,
        );
      default: // instant
        if (!_paidOk) {
          return (
            label: '${_checkout.priceLabel(s.pass)} 결제하고 바로 공개',
            note: _refundNote,
            onTap: () => _pay(s.pass, () => widget.onPaidSubmit(null, 'instant')),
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
          note: _unlimitedInstant ? '구독 혜택으로 올려요' : _refundNote,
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
    final cta = _cta;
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
        child: AppSelectCard(
          selected: on,
          onTap: () {
            if (_choice != value) widget.track('job_post_publish_choice', {'from': _choice, 'to': value});
            setState(() => _choice = value);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(
                  on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  size: 22,
                  color: on ? AppColors.primary : AppColors.textDisabled,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700)),
                          if (badge != null) TossBadge(badge),
                        ],
                      ),
                      for (final l in lines) ...[
                        const SizedBox(height: 2),
                        Text(l, style: AppTextStyles.body2),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  price,
                  style: AppTextStyles.body1.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary, // 내는 돈은 검정 — 초록은 '받는 돈' 색(12-15 디자인 점검)
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final options = <Widget>[];
    if (s != null && _choice != null) {
      final soonWord = widget.workStartKst == null ? null : workDayWord(widget.workStartKst!, now);
      final freeAt = freePublishAt(now);
      final late = widget.workStartKst == null ? null : freeAt.difference(widget.workStartKst!);
      final instant = option(
        value: 'instant',
        title: '지금 공개',
        lines: const ['지금 바로 공개 · 최대 3일 맨 위 · 근무일까지(최대 7일) 노출'],
        price: _passCountFailed
            ? '확인 실패'
            : _unlimitedInstant
            ? '구독 혜택'
            : _paidOk
            ? '이용권 $_paidPassCount장'
            : _checkout.priceLabel(s.pass),
        money: !_paidOk,
        badge: !exhausted && _workSoon && soonWord != null ? '$soonWord 근무라 추천' : null,
      );
      if (!exhausted) {
        options.add(option(
          value: 'free',
          title: '무료',
          price: '0원',
          money: false,
          lines: [
            late != null && !late.isNegative
                ? '${kstWhenLabel(freeAt, now)} 공개 · 근무 시작보다 ${durationWords(late)} 늦어요'
                : '${kstWhenLabel(freeAt, now)} 공개',
            s.freeUnlimited
                ? '구독 · 횟수 제한 없음 · 3일 노출'
                : s.freeLimit != null && s.freeUsed != null
                ? '이번 달 ${s.freeUsed! + 1}/${s.freeLimit}건 · 3일 노출'
                : '3일 노출',
          ],
        ));
        options.add(instant);
      } else {
        // 12-15 대표: 무료를 다 쓰면 바로 공개 한 번(8,900원)이 주력 — 맨 위·골라 둔 채로, 구독은 아래에 배지 없이
        final many = _many, fast = _fast;
        options.add(instant);
        if (many != null) {
          options.add(SubscriptionExposure(
            key: const ValueKey('many'),
            onView: () => widget.track('subscription_offer_view', {
              'plan': 'many', 'source': 'publish_sheet', 'state': _state,
              'phone_offer': many.phoneTerms != null,
            }),
            child: option(
              value: 'sub_many',
              title: many.name,
              price: '월 ${_checkout.priceLabel(many)}',
              lines: [
                '12시간 뒤 공개 · 게시 횟수 제한 없음',
                if (many.phoneTerms != null) many.phoneTerms!,
              ],
            ),
          ));
        }
        if (fast != null) {
          options.add(SubscriptionExposure(
            key: const ValueKey('fast'),
            onView: () => widget.track('subscription_offer_view', {
              'plan': 'fast', 'source': 'publish_sheet', 'state': _state,
            }),
            child: option(
              value: 'sub_fast',
              title: fast.name,
              price: '월 ${_checkout.priceLabel(fast)}',
              lines: ['바로 공개 횟수 제한 없음', if (s.fastCompareLine != null) s.fastCompareLine!],
            ),
          ));
        }
      }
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
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.bgCard,
        side: BorderSide(color: on ? AppColors.primary : AppColors.border),
        shape: const StadiumBorder(),
      ),
    );

    final freeOnly = _choice == 'free' || _choice == 'sub_many';
    return PopScope(
      // 결제 중에는 닫히지 않게 — 닫히면 결제 결과를 받을 곳이 없다
      canPop: !_paying,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    exhausted ? '이번 달 무료 ${s?.freeLimit ?? 3}건을 다 썼어요' : '어떻게 올릴까요?',
                    style: AppTextStyles.h1.copyWith(fontWeight: FontWeight.w700, height: 1.4),
                  ),
                  if (widget.workLabel != null || exhausted) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (widget.workLabel != null) widget.workLabel!,
                        if (exhausted) '무료는 다음 달 1일에 다시 생겨요',
                      ].join(' · '),
                      style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary),
                    ),
                  ],
                  const SizedBox(height: 6),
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
                          const TextSpan(text: '\n근처 알바생이 적어 바로 공개해도 지원이 늦을 수 있어요. 무료 등록이나 공고 대행부터 써 보세요.'),
                      ]),
                      style: AppTextStyles.body2,
                    ),
                  if (s == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: AppSkeletonList(rows: 2),
                    )
                  else ...[
                    ...options,
                    if (!exhausted && !_hasSubscription && _many != null)
                      SubscriptionExposure(
                        onView: () => widget.track('subscription_offer_view', {
                          'plan': 'many', 'source': 'post_job_publish', 'state': _state,
                          'phone_offer': _many?.phoneTerms != null,
                        }),
                        child: AppRow(
                          title: '구독 혜택 보기 · 월 ${_checkout.priceLabel(_many!)}',
                          subtitle: _many!.phoneTerms ?? '12시간 뒤 공개 · 게시 횟수 제한 없음',
                          chevron: true,
                          onTap: () async {
                            widget.track('subscription_offer_tap', {'source': 'post_job_publish'});
                            await Navigator.pushNamed(context, '/subscribe', arguments: 'post_job_publish');
                            if (mounted) _loadCounts();
                          },
                        ),
                      ),
                    if (exhausted && _hasSubscription && _many == null && _fast == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text('다른 구독은 지금 구독이 끝난 뒤 바꿀 수 있어요', style: AppTextStyles.body2),
                      ),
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
                  // 12-15 대표: 공개 방법을 고른 뒤에 미리보기 — 돈 드는 선택이 먼저 보이게
                  if (widget.header != null) ...[
                    const SizedBox(height: 28),
                    Text('이렇게 올라가요', style: AppTextStyles.h3),
                    const SizedBox(height: 12),
                    widget.header!,
                  ],
                  if (widget.nationwideHint) ...[
                    const SizedBox(height: 12),
                    Material(
                      color: AppColors.bgMuted,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: SwitchListTile.adaptive(
                        value: widget.nationwideOn,
                        onChanged: widget.onNationwideChanged,
                        activeTrackColor: AppColors.primary,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                        title: Text('전국에 노출하기', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                        subtitle: const Text('숙식·셔틀을 제공하는 공고라 거리와 상관없이 보여드려요', style: AppTextStyles.caption),
                      ),
                    ),
                  ],
                  if (widget.aiReplyCard != null)
                    // 무료로 바꿨다 돌아와도 고른 질문이 남게 상태 유지
                    widget.aiReplyCard!,
                  if (widget.externalApplyEnabled && !freeOnly) ...[
                    const SizedBox(height: 12),
                    const Text('알바생은 공고를 본 뒤 외부 신청 페이지로 이동해요', style: AppTextStyles.caption),
                  ],
                  if (widget.externalApplyEnabled && freeOnly) ...[
                    const SizedBox(height: 12),
                    Text('외부 신청 연결은 바로 공개 공고에서만 쓸 수 있어요', style: AppTextStyles.caption.copyWith(color: AppColors.error)),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, pad + 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (cta.note != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(cta.note!, textAlign: TextAlign.center, style: AppTextStyles.body2),
                  ),
                // 무료 게시를 다 써서 여기서 바로 구독할 때도 약관·개인정보 링크(애플 3.1.2(c), 12-16 반려)
                if (_choice == 'sub_many' || _choice == 'sub_fast') const SubscriptionLegalLinks(),
                if (widget.phoneInterviewCard != null) widget.phoneInterviewCard!,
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
                    _cta.onTap?.call();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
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

/// 게시 시트의 AI 응대 카드. 시트는 별도 라우트라 부모 setState로 다시 그려지지 않아 상태를 여기서 들고 onChanged로 올린다.
/// AI 유료 시작 전인지(서버 lib/aiEntitlement PAYWALL_FROM 2027-01-15 00:00 KST와 같게). 문구만 — 실제 판단은 서버
bool aiFreeNow() => DateTime.now().toUtc().isBefore(DateTime.utc(2027, 1, 14, 15));

class _AiReplyCard extends StatefulWidget {
  final List<String> missing;
  final Map<String, dynamic> initial;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final VoidCallback onFill;
  const _AiReplyCard({required this.missing, required this.initial, required this.onChanged, required this.onFill});
  @override
  State<_AiReplyCard> createState() => _AiReplyCardState();
}

class _AiReplyCardState extends State<_AiReplyCard> {
  late bool _on = widget.initial['enabled'] == true;
  late final Set<String> _checks = {...(widget.initial['checks'] as List).cast<String>(), 'date'};
  late final _customCtrl = TextEditingController(text: '${widget.initial['custom'] ?? ''}');
  late bool _adultOnly = widget.initial['adultOnly'] == true;

  void _emit() => widget.onChanged({
    'enabled': _on,
    'checks': _checks.toList(),
    'custom': _customCtrl.text.trim(),
    'adultOnly': _adultOnly,
  });

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.missing.isEmpty;
    final on = ready && _on;
    Widget pill(String label, bool sel, VoidCallback? onTap) => ChoiceChip(
      label: Text(label),
      selected: sel,
      showCheckmark: false,
      onSelected: onTap == null ? null : (_) => onTap(),
      labelStyle: AppTextStyles.body2.copyWith(
        fontSize: AppFontSize.button,
        fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
        color: sel ? Colors.white : AppColors.textPrimary,
      ),
      selectedColor: AppColors.primary,
      disabledColor: AppColors.primary, // '근무 날짜'는 늘 켜짐
      backgroundColor: AppColors.bgCard,
      side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
      shape: const StadiumBorder(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 20),
        const Text('지원자 응대', style: AppTextStyles.h3),
        const SizedBox(height: 4),
        Text(aiFreeNow() ? '1월 14일까지 모든 공고 무료예요' : '바로 공개·구독 공고에서 쓸 수 있어요', style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button)),
        const SizedBox(height: 12),
        AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: on ? AppColors.primary : AppColors.border, width: on ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI가 먼저 물어봐 드려요',
                            style: AppTextStyles.body1.copyWith(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text('지원하면 바로 아래 조건을 묻고, 답을 정리해 알려 드려요. 번호는 사장님이 보낼 때만 나가요.',
                            style: AppTextStyles.body2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch.adaptive(
                    value: on,
                    activeTrackColor: AppColors.primary,
                    onChanged: ready ? (v) async { if (v && (!await ensureAiConsent(context) || !mounted)) return; setState(() => _on = v); _emit(); } : null, // 켤 때 외부 AI 동의(12-08)
                  ),
                ],
              ),
              if (!ready) ...[
                const SizedBox(height: 12),
                Text('이것만 채우면 켤 수 있어요',
                    style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                for (final m in widget.missing) Text('· $m', style: AppTextStyles.body2),
                AppTextLink('채우러 가기', onPressed: widget.onFill),
              ],
              if (on) ...[
                const SizedBox(height: 14),
                const Divider(height: 1, color: AppColors.borderSub),
                const SizedBox(height: 14),
                Text('물어볼 것', style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button, color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    pill('근무 날짜 가능', true, null),
                    for (final c in const [('experience', '비슷한 경험'), ('vehicle', '차량 있음')])
                      pill(c.$2, _checks.contains(c.$1), () {
                        setState(() => _checks.contains(c.$1) ? _checks.remove(c.$1) : _checks.add(c.$1));
                        _emit();
                      }),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _customCtrl,
                  maxLength: 100,
                  onChanged: (_) => _emit(),
                  decoration: const InputDecoration(hintText: '직접 질문 (예: 보건증 있으세요?)', counterText: '', isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('성인만 받기', style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
                          Text('만 18세 미만 지원자에겐 정중히 안내해요', style: AppTextStyles.body2),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _adultOnly,
                      activeTrackColor: AppColors.primary,
                      onChanged: (v) { setState(() => _adultOnly = v); _emit(); },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 밑줄 한 줄 칸(주소 검색·시간·공개 날짜) — 입력칸 밑줄과 같은 선
const _underlineBox = BoxDecoration(
  border: Border(bottom: BorderSide(color: AppColors.border, width: 1.5)),
);
