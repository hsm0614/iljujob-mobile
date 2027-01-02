import 'package:iljujob/utils/profile_completeness.dart';
import '../../ari/ari_ask_sheet.dart' show showAriAskSheet;
import 'dart:convert';
import 'package:iljujob/presentation/screens/worker_screen/apply_sheet.dart';
import 'posting_calendar.dart';
import 'package:iljujob/presentation/screens/worker_screen/quick_resume_sheet.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/widget/job_description_text.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:iljujob/data/services/chat_service.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/presentation/chat/chat_room_screen.dart';
import '../../phone_interview/phone_interview.dart' show PhoneInterviewWhenSheet, callTimeText;
import 'package:iljujob/presentation/screens/client_screen/client_profile_screen.dart';
import '../../../data/models/job.dart';
import '../../../config/constants.dart';
import 'package:intl/intl.dart';
import '../full_image_view_screen.dart';
import 'package:iljujob/presentation/screens/full_map_screen.dart';
import '../client_screen/client_job_list_screen.dart';
// Platform 사용을 위해 필요
import 'package:kakao_maps_flutter/kakao_maps_flutter.dart' as km;
import '../../../core/suspension.dart';
import '../../../core/suspension_guard.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart'; // Clipboard
import 'package:url_launcher/url_launcher.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/data/services/log_service.dart';
import 'package:iljujob/data/services/job_service.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/widget/ad_banner_widget.dart';
import 'package:iljujob/widget/push_permission.dart';
import 'package:iljujob/widget/job_list_tile.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'ai_interview_prep_sheet.dart';
import 'contact_sheet.dart';
import 'recent_jobs_screen.dart';
import 'package:iljujob/utils/pay_display.dart';
import '../../../config/messages.dart';

const kBrand = AppColors.primaryDark;

class JobDetailScreen extends StatefulWidget {
  final Job job;

  /// 공고 id → 사장님이 퍼뜨린 링크의 src(owner_share_kakao …, #462). 앱이 켜져 있는 동안만.
  /// ponytail: 메모리만 — 링크→설치→첫 실행 경로는 #463 Play referrer가 맡는다
  static final Map<String, String> linkSrc = {};

  /// 목록의 '지원하기'로 열렸으면 true — 상세가 다 뜬 뒤 상세의 지원 흐름을 그대로 탄다
  /// (로그인·마감·차단·정지·외부 신청 판단을 한 곳에서만 한다)
  final bool autoApply;

  /// 어디서 열렸나(12-14 노출 분석 1508): push·list·search·share·ari·other. 서버 job_view_events
  final String source;

  /// 푸시로 열렸으면 FCM data의 campaign
  final String? campaign;

  const JobDetailScreen({
    super.key,
    required this.job,
    this.autoApply = false,
    this.source = 'other',
    this.campaign,
  });

  /// 비로그인 '지원하기' → 가입 후 돌아올 공고 id (HomeScreen 이 읽고 지운다)
  static const pendingApplyJobKey = 'pending_apply_job_id';

  @override
  State<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends State<JobDetailScreen> {
  SuspensionState? _suspension; // /me에서 가져온 정지 상태
  bool hasApplied = false;
  bool _phoneInterviewEnabled = false;
  bool _chatOnly = false;
  bool _phoneRequested = false;
  Map<String, dynamic>? _phoneInterview;

  /// 지원 처리 중 — 버튼은 처리 중 모양, 두 번 눌러도 요청은 한 번 (12-14 움직임 규칙)
  bool _applying = false;
  bool isBookmarked = false;
  int applicantCount = 0;
  int viewCount = 0;
  int bookmarkCount = 0;
  bool isLoading = true;
  // 사진 세로/가로 비(높이÷너비). 세로로 긴 전단은 위 띠에서 잘리던 것을 '하는 일' 아래에 통째로(12-21 대표 시안)
  final Map<String, double> _imageAspect = {};
  Map<String, dynamic>? clientProfile;
  String? userType;
  int? myUserId;
  bool isBlocked = false;
  double? _distanceMeters;
  // 리팩 1단계 행동 유도(12-14): 사장님 첫 답 중간값(분, 서버가 답 절반 이상·3건 이상일 때만) · 지원 직후 비슷한 공고
  int? _ownerReplyMin;
  List<Job> _similarJobs = const [];
  // 근무지가 여러 곳이면 내 위치에서 가장 가까운 곳 — 목록과 같은 지점(교차 검토 #6)
  JobLocation? _site;
  String? _nearStationName;
  int? _nearStationWalkMin;

  // 근처 다른 공고(#443). 푸시로 공고 하나만 본 신규 알바생은 지원 9%, 다른 공고도 본 사람은 47%(#442)
  List<Job> _nearbyJobs = [];
  double _nearbyLat = 0, _nearbyLng = 0;
  bool _nearbyViewLogged = false;

  Future<void> _loadSuspension() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getInt('userId');
      if (id == null) throw Exception('no userId');

      // /api/public/suspension 은 서버에 없다(404 → 늘 '정상') — 로그인 정보 API가 정지 상태를 같이 준다
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/user/me'),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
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
        });
        return;
      }
    } catch (_) {}

    // 기본 정상
    setState(() {
      _suspension = const SuspensionState(
        suspendedType: null,
        suspendedUntil: null,
        suspendedReason: null,
      );
    });
  }

  String _getWorkingPeriodText(Job job) {
    if (job.postingDays case final schedule?) return schedule.workerLabel;
    // 단기는 날짜가 먼저 — 요일부터 보면 11/7~8 공고가 '주말'로만 보였다(내 공고 카드와 같은 표기)
    final text =
        job.jobType == 'long'
            ? formatWeekdays(job.weekdays)
            : formatWorkDays(job.startDate, job.endDate, job.weekdays);
    return text ?? '근무 기간 미정';
  }

  /// 내 공고를 보는 사장님 — 읽기보다 관리 화면
  bool get _isOwner => userType == 'client' && widget.job.clientId == myUserId;

  /// 근무 마지막 날이 지나서야 공개되는 공고(내 공고 카드와 같은 기준)
  bool get _publishTooLate {
    final j = widget.job;
    return j.isScheduled &&
        j.publishAt != null &&
        j.endDate != null &&
        !j.publishAt!.isBefore(j.endDate!.add(const Duration(days: 1)));
  }

  Future<void> _loadBookmarked() async {
    final userId = (await SharedPreferences.getInstance()).getInt('userId');
    if (userId == null) return;
    try {
      final jobs = await JobService.fetchBookmarkedJobs(userId);
      final mine = jobs.any((j) => '${j.id}' == '${widget.job.id}');
      if (mounted) setState(() => isBookmarked = mine);
    } catch (_) {}
  }

  /// 홈 목록 하트와 같은 API. 화면 먼저 바꾸고 실패하면 되돌린다
  Future<void> _toggleBookmark() async {
    final userId = (await SharedPreferences.getInstance()).getInt('userId');
    if (userId == null || !mounted) return;
    final was = isBookmarked;
    setState(() => isBookmarked = !was);
    try {
      final resp = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/bookmark/${was ? 'remove' : 'add'}'),
        body: {'worker_id': userId, 'job_id': '${widget.job.id}'},
      );
      // '이미 북마크됨' · '북마크 내역 없음'은 서버가 이미 원하는 상태
      final ok =
          resp.statusCode == 200 ||
          resp.body.contains('이미 북마크됨') ||
          resp.body.contains('북마크 내역 없음');
      if (!ok) throw Exception(resp.statusCode);
      if (!was) {
        final jobId = int.tryParse('${widget.job.id}');
        if (jobId != null) {
          LogService.instance.logEvent(
            eventType: LogService.bookmark,
            jobId: jobId,
          );
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => isBookmarked = was);
      _showSnack('관심 공고 저장에 실패했어요. 잠시 후 다시 시도해주세요.');
    }
  }

  void _openInterviewPrep() {
    final payInt =
        int.tryParse(widget.job.pay.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => AiInterviewPrepSheet(
            jobTitle: widget.job.title,
            category: widget.job.category,
            location: widget.job.location,
            payType: widget.job.payType,
            pay: payInt,
          ),
    );
  }

  bool _shouldShowReportButton() {
    // 클라이언트이고 내 공고라면 신고 버튼 숨김
    if (userType == 'client' && widget.job.clientId == myUserId) {
      return false;
    }
    return true;
  }

  // 예약(공개 전)·기한 만료도 지원을 받지 않는다 — 서버는 410으로 거절하는데 버튼이 살아 있었다(#1632). 410을 받으면 그 자리에서 막는다
  bool _gone = false;
  bool get _expired => widget.job.expiresAt != null && widget.job.expiresAt!.isBefore(DateTime.now().toUtc());
  bool get _notOpenYet => widget.job.isScheduled && !widget.job.isTest;
  bool get isClosed =>
      widget.job.status == 'closed' || widget.job.status == 'deleted' || _expired || _gone || _notOpenYet;
  String get _closedLabel {
    if (!_notOpenYet) return '마감된 공고';
    final t = widget.job.publishAt!.toLocal();
    return '${t.month}월 ${t.day}일 ${t.hour}시 공개 예정';
  }
  Map<String, dynamic>? reviewSummary;

  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('job_detail');
    RecentJobs.add(widget.job.id);
    _loadUserType();
    _initializePage();
    _incrementViewCount();
    _loadReviewSummary();

    // 공고 상세를 본 사람의 82%가 지원하지 않는데, 그 중 몇 명이 애초에
    // 지원 버튼을 누를 수 없는 상태(마감·기지원·차단·정지)였는지 알 수가 없었다.
    // 세 로드가 끝나야 버튼 상태가 정해지므로 그 뒤에 찍는다.
    Future.wait([
      _checkAlreadyApplied(),
      _checkBlockStatus(),
      _loadSuspension(),
      _loadBookmarked(),
    ]).whenComplete(() {
      _logDetailView();
      if (widget.autoApply) _autoApplyFromList();
    });

    // 알림 권한은 여기서 묻지 않는다 — 상세 2초 뒤 시트가 지원 버튼을 가렸다(#410).
    // 구직자 홈 첫 진입과 지원 직후(maybeShowFirstApplyPushPrimer)에서 묻는다.
    _loadLocationContext();
    _loadOwnerReplySpeed();
    _phoneInterviewEnabled = widget.job.phoneInterview;
    _loadNearbyJobs();
    _resolveImageAspects();
    final jobId = int.tryParse(widget.job.id.toString());
    if (jobId != null) {
      LogService.instance.logEvent(
        eventType: LogService.view, // ← view 로 수정
        jobId: jobId,
      );
    }
  }

  String _formatCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }

  String _shortLocationText() {
    final city = widget.job.locationCity.trim();
    if (city.isNotEmpty) return city;

    final location = widget.job.location.trim();
    if (location.isEmpty) return '위치 확인';
    return location.split(RegExp(r'\s+')).take(2).join(' ');
  }

  /// '인천 남동구 석남로 12 · 9.4km'. 거리만으론 어디인지 모른다 (2026-10 실기기)
  String _distanceOrLocationText() {
    final m = _distanceMeters;
    final place =
        widget.job.location.trim().isNotEmpty
            ? widget.job.location.trim()
            : _shortLocationText();
    if (m == null) return place;
    final dist =
        m >= 1000
            ? '${(m / 1000).toStringAsFixed(1)}km'
            : '${m.toStringAsFixed(0)}m';
    return '$place · $dist';
  }

  @override
  void dispose() {
    super.dispose();
  }

  List<String> get _imageUrlsFull =>
      widget.job.imageUrls.map((u) => u.startsWith('http') ? u : '$baseUrl$u').toList();

  /// 세로가 가로의 1.4배 넘는 그림 = 전단·공고문 — 화면 폭 그대로 보여 준다
  bool _isPoster(String url) => (_imageAspect[url] ?? 0) >= 1.4;

  // 띠·본문 그림과 같은 cacheWidth 1200으로 읽어 두 번 받지 않는다
  void _resolveImageAspects() => _imageUrlsFull.forEach(_resolveImage);

  void _resolveImage(String url) {
    final stream = _jobImage(url).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      stream.removeListener(listener);
      if (!mounted || info.image.width == 0) return;
      setState(() {
        _imageAspect[url] = info.image.height / info.image.width;
        _imageFailed.remove(url);
      });
    }, onError: (_, __) {
      stream.removeListener(listener);
      if (mounted) setState(() => _imageFailed.add(url));
    });
    stream.addListener(listener);
  }

  /// 받지 못한 그림 — 빈 회색 칸 대신 다시 불러오기를 준다
  final Set<String> _imageFailed = {};

  Future<void> _retryImage(String url) async {
    await _jobImage(url).evict();
    if (!mounted) return;
    setState(() => _imageFailed.remove(url));
    _resolveImage(url);
  }

  void _openImage(String url) {
    final all = _imageUrlsFull;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FullImageGalleryScreen(urls: all, initialIndex: all.indexOf(url)),
      ),
    );
  }

  String _getCompanyName() {
    // 회사명 → (없으면) 담당자명 → (없으면) 목록에서 온 company → 최후 문구.
    // 담당자명은 가입 필수라 프로필만 로드되면 '회사 정보 없음'은 거의 안 뜬다.
    if (clientProfile != null) {
      final company = clientProfile!['company_name']?.toString().trim() ?? '';
      if (company.isNotEmpty) return company;

      final manager = clientProfile!['manager_name']?.toString().trim() ?? '';
      if (manager.isNotEmpty) return manager;
    }

    if (widget.job.company != null && widget.job.company!.trim().isNotEmpty) {
      return widget.job.company!;
    }

    return '회사 이름 미등록'; // 긴 문장이 잘려 '찾을 수 없…'으로 보였다(12-05)
  }

  // 세 요청을 차례로 기다리던 동안(시간 제한 없음) 화면 전체가 빈 틀이었다(#410).
  // 동시에 보내고 3초까지만 기다린다. 늦게 온 값은 도착할 때 채워진다.
  Future<void> _initializePage() async {
    await Future.wait([
      _fetchApplicantCount(),
      _fetchClientProfile(),
      _fetchCounts(),
    ]).timeout(const Duration(seconds: 3), onTimeout: () => const []);
    if (mounted) setState(() => isLoading = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  Future<void> _loadLocationContext() async {
    final lat = double.tryParse(widget.job.lat.toString()) ?? 0;
    final lng = double.tryParse(widget.job.lng.toString()) ?? 0;
    if (lat == 0 || lng == 0) return;

    try {
      // 1) 내 위치 -> 거리 계산
      // (권한/서비스 문제 있으면 실패해도 그냥 넘어가면 됨)
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.low,
        timeLimit: const Duration(seconds: 3),
      );
      final site =
          widget.job.geoPoints.length > 1
              ? widget.job.nearestFrom(pos.latitude, pos.longitude)
              : null;
      final meters = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        site?.lat ?? lat,
        site?.lng ?? lng,
      );
      setState(() {
        _distanceMeters = meters;
        _site = site;
      });

      // 2) (선택/강추) 서버에서 “가까운 지하철역” 조회해서 가져오기
      // - 앱에 카카오 로컬 REST 키 박지 말고 서버에서 처리!
      final res = await http.get(
        Uri.parse(
          '$baseUrl/api/geo/nearby-station?lat=${site?.lat ?? lat}&lng=${site?.lng ?? lng}',
        ),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final name = (data['name'] ?? '').toString();
        final distM = (data['distanceM'] ?? 0).toDouble();
        if (name.trim().isNotEmpty) {
          setState(() {
            _nearStationName = name.trim();
            // 도보 1분=80m 정도(대략치, 과장 방지)
            _nearStationWalkMin = (distM / 80).ceil().clamp(1, 60);
          });
        }
      }
    } catch (_) {
      // 실패해도 UI는 계속 돌아가게
    } finally {
      if (mounted) setState(() {}); // 가까운 역 정보 반영
    }
  }

  /// 가까운 순 모집 중 공고 5개. 중심: 일하고 싶은 위치 → 마지막 내 위치 → 이 공고 위치
  Future<void> _loadNearbyJobs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString('userType') != 'worker') return;
      double lat = prefs.getDouble('currentLatitude') ?? 0;
      double lng = prefs.getDouble('currentLongitude') ?? 0;
      final raw = prefs.getString(
        'work_location',
      ); // 홈과 같은 키 {"lat","lng","label"}
      if (raw != null) {
        final d = jsonDecode(raw) as Map<String, dynamic>;
        lat = (d['lat'] as num?)?.toDouble() ?? lat;
        lng = (d['lng'] as num?)?.toDouble() ?? lng;
      }
      if (lat == 0 || lng == 0) {
        lat = widget.job.lat;
        lng = widget.job.lng;
      }
      if (lat == 0 || lng == 0) return;

      final jobs = await JobService.fetchJobs(lat: lat, lng: lng, radiusKm: 30);
      final nowUtc = DateTime.now().toUtc();
      double dist(Job j) => j.distanceKmFrom(lat, lng) ?? double.infinity;
      final near =
          jobs
              .where(
                (j) =>
                    j.id != widget.job.id &&
                    !j.isNationwide &&
                    j.status != 'closed' &&
                    j.status != 'deleted' &&
                    (j.expiresAt == null || j.expiresAt!.isAfter(nowUtc)) &&
                    (j.publishAt == null || !j.publishAt!.isAfter(nowUtc)) &&
                    dist(j).isFinite,
              )
              .toList()
            ..sort((a, b) => dist(a).compareTo(dist(b)));
      if (!mounted) return;
      setState(() {
        _nearbyJobs = near.take(5).toList();
        _nearbyLat = lat;
        _nearbyLng = lng;
      });
    } catch (_) {
      // 못 불러오면 섹션만 안 보인다
    }
  }

  Widget _buildNearbyJobs() {
    return VisibilityDetector(
      key: const Key('job_detail_nearby_more'),
      onVisibilityChanged: (info) {
        if (_nearbyViewLogged || info.visibleFraction < 0.3) return;
        _nearbyViewLogged = true;
        ScreenAnalyticsService.instance.logEvent(
          'nearby_more_view',
          params: {'jobId': widget.job.id, 'count': _nearbyJobs.length},
        );
      },
      child: Container(
        color: AppColors.bgCard,
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('근처 다른 공고', style: AppTextStyles.h3),
            ),
            const SizedBox(height: 4),
            for (final (i, job) in _nearbyJobs.indexed)
              Builder(
                builder: (context) {
                  final km = job.distanceKmFrom(_nearbyLat, _nearbyLng)!;
                  final place =
                      (job.company ?? '').trim().isNotEmpty
                          ? job.company!.trim()
                          : job.location
                              .split(RegExp(r'\s+'))
                              .take(3)
                              .join(' ');
                  final raw =
                      job.imageUrls.isEmpty ? null : job.imageUrls.first;
                  return JobListTile(
                    pay: formatJobPay(job.pay, job.payType),
                    payType: job.payType,
                    negotiablePay: isNegotiablePayType(job.payType),
                    title: job.title,
                    schedule: job.workingHours,
                    location:
                        '$place · ${km < 10 ? km.toStringAsFixed(1) : km.toStringAsFixed(0)}km',
                    category: job.category,
                    imageUrl:
                        raw == null
                            ? null
                            : (raw.startsWith('http') ? raw : '$baseUrl$raw'),
                    divider: i < _nearbyJobs.length - 1,
                    onTap: () {
                      ScreenAnalyticsService.instance.logEvent(
                        'nearby_more_tap',
                        params: {
                          'jobId': job.id,
                          'position': i + 1,
                          'from_job_id': widget.job.id,
                        },
                      );
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => JobDetailScreen(job: job),
                        ),
                      );
                    },
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _copyAddress(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showSnack('주소가 복사됐어요');
  }

  Future<void> _openKakaoDirections(
    double lat,
    double lng, {
    String name = '근무지',
  }) async {
    // 앱 스킴 -> 실패하면 웹 fallback
    final app = Uri.parse('kakaomap://look?p=$lat,$lng');
    final web = Uri.parse('https://map.kakao.com/link/map/$name,$lat,$lng');
    if (await canLaunchUrl(app)) {
      await launchUrl(app);
    } else {
      await launchUrl(web, mode: LaunchMode.externalApplication);
    }
  }

  /// 상세 진입 시 지원 버튼이 실제로 눌릴 수 있는 상태였는지 기록한다.
  /// `_buildApplyBar` 의 `isButtonDisabled` 와 같은 조건을 쓴다 — 어긋나면 지표가 거짓말이 된다.
  void _logDetailView() {
    if (!mounted) return;
    final isSuspended = _suspension?.isSuspended ?? false;
    final hasExternalApply = widget.job.hasExternalApply;

    final String buttonState;
    if (isClosed) {
      buttonState = 'closed';
    } else if (hasExternalApply) {
      buttonState = 'external';
    } else if (hasApplied) {
      buttonState = 'already_applied';
    } else if (isBlocked) {
      buttonState = 'blocked';
    } else if (isSuspended) {
      buttonState = 'suspended';
    } else {
      buttonState = 'enabled';
    }

    ScreenAnalyticsService.instance.logEvent(
      'worker_job_detail_view',
      params: {
        'job_id': widget.job.id,
        'category': widget.job.category,
        'button_state': buttonState,
      },
    );
  }

  Future<void> _checkBlockStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId') ?? 0;

    final res = await http.get(
      Uri.parse(
        '$baseUrl/api/user-block/job/${widget.job.id}/block-status?userId=$userId',
      ),
    );

    if (res.statusCode == 200) {
      final data = jsonDecode(res.body);
      setState(() {
        isBlocked = data['isBlocked'] == true;
      });
    }
  }

  Future<void> _loadUserType() async {
    final prefs = await SharedPreferences.getInstance();

    final userId = prefs.getInt('userId'); // 👈 오해 없도록 명확하게
    final userTypeFromPrefs = prefs.getString('userType');

    setState(() {
      myUserId = userId;
      userType = userTypeFromPrefs;
    });
  }

  Future<void> _loadOwnerReplySpeed() async {
    try {
      final r = await http.get(Uri.parse('$baseUrl/api/job/${widget.job.id}'));
      if (r.statusCode != 200 || !mounted) return;
      final data = jsonDecode(r.body) as Map;
      final v = data['owner_reply_minutes'];
      setState(() {
        if (v is num) _ownerReplyMin = v.toInt();
        _phoneInterviewEnabled = data['phone_interview'] == true;
      });
    } catch (_) {}
  }

  Future<void> _loadSimilarJobs() async {
    try {
      final r = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/${widget.job.id}/similar'),
      );
      if (r.statusCode != 200 || !mounted) return;
      final list =
          (jsonDecode(r.body) as List)
              .whereType<Map<String, dynamic>>()
              .map(Job.fromJson)
              .toList();
      setState(() => _similarJobs = list);
    } catch (_) {}
  }

  /// '보통 40분 안에' — 하루 넘게 걸리는 가게는 이유가 아니라 보이지 않는다
  String? get _replyText {
    final m = _ownerReplyMin;
    if (m == null || m > 24 * 60) return null;
    if (m < 60)
      return '이 사장님은 보통 ${m < 10 ? 10 : (m / 10).ceil() * 10}분 안에 답해요';
    return '이 사장님은 보통 ${(m / 60).ceil()}시간 안에 답해요';
  }

  /// 지원 버튼 위 '여기 지원하면' — 있는 정보만, 두 줄 이상일 때만
  Widget _buildApplyReasons() {
    if (_isOwner || userType != 'worker' || hasApplied || isClosed)
      return const SizedBox.shrink();
    final m = _distanceMeters;
    final exp = widget.job.expiresAt;
    final days =
        exp == null
            ? null
            : exp.difference(DateTime.now().toUtc()).inHours / 24;
    final lines = <(IconData, String)>[
      if (_replyText case final t?) (Icons.bolt_rounded, t),
      if (m != null && m <= 10000)
        (
          Icons.place_outlined,
          '지금 위치에서 ${m >= 1000 ? '${(m / 1000).toStringAsFixed(1)}km' : '${m.round()}m'}',
        ),
      if (days != null && days > 0 && days <= 14)
        (
          Icons.hourglass_bottom_rounded,
          days < 1 ? '오늘 모집 마감' : '모집 ${days.ceil()}일 남음',
        ),
    ];
    if (lines.length < 2) return const SizedBox.shrink();
    // 머리 카드(흰 면) 바로 아래에 이어 붙인다 — 회색 띠 위에 뜨지 않게 흰 면으로 감싼다
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          color: AppColors.bgSoft,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '여기 지원하면',
              style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final (icon, text) in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: AppColors.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(text, style: AppTextStyles.body1)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 지원 직후 — 비슷한 공고 최대 2개(서버가 이미 지원한 곳은 뺀다)
  Widget _buildSimilarAfterApply() {
    if (!hasApplied || _similarJobs.isEmpty) return const SizedBox.shrink();
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text('비슷한 공고도 같이 넣어 볼까요?', style: AppTextStyles.h3),
          ),
          for (final (i, job) in _similarJobs.indexed)
            JobListTile(
              pay: formatJobPay(job.pay, job.payType),
              payType: job.payType,
              negotiablePay: isNegotiablePayType(job.payType),
              title: job.title,
              schedule: job.workingHours,
              location:
                  (job.company ?? '').trim().isNotEmpty
                      ? job.company!.trim()
                      : job.location.split(RegExp(r'\s+')).take(3).join(' '),
              category: job.category,
              divider: i < _similarJobs.length - 1,
              onTap: () {
                ScreenAnalyticsService.instance.logEvent(
                  'similar_after_apply_tap',
                  params: {'jobId': job.id, 'from_job_id': widget.job.id},
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => JobDetailScreen(job: job)),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _fetchApplicantCount() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/job/${widget.job.id}/applicant-count'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (mounted) setState(() => applicantCount = data['count']);
      }
    } catch (e) {
      print('❌ 지원자 수 조회 오류: $e');
    }
  }

  Future<void> _checkAlreadyApplied() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId'); // 🔥 userPhone 말고 userId!
    final jobId = int.tryParse(widget.job.id.toString());

    if (userId == null || jobId == null) return;

    try {
      final response = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/job/check-applied'),
        body: {'workerId': userId, 'jobId': jobId},
      );

      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          hasApplied = data['applied'];
          _notAppliedBefore = !hasApplied;
        });
        if (hasApplied) _loadPhoneInterview();
      }
    } catch (e) {
      debugPrint('❌ 지원 여부 확인 실패: $e');
    }
  }

  Future<Map<String, dynamic>?> _loadPhoneInterview({
    bool retry = false,
  }) async {
    Future<Map<String, dynamic>?> fetch() async {
      final response = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/phone-interviews/by-job/${widget.job.id}'),
      );
      if (response.statusCode != 200) return null;
      final interview = (jsonDecode(response.body) as Map)['interview'];
      return interview is Map ? Map<String, dynamic>.from(interview) : null;
    }

    try {
      var interview = await fetch();
      if (interview == null && retry) {
        await Future.delayed(const Duration(seconds: 1));
        interview = await fetch();
      }
      if (mounted) setState(() => _phoneInterview = interview);
      return interview;
    } catch (_) {
      return null;
    }
  }

  Future<void> _showPhoneInterviewWhen() async {
    final interview = await _loadPhoneInterview(retry: true);
    if (!mounted || interview == null || interview['status'] != 'queued')
      return;
    final id = interview['id'];
    final scheduledAt = DateTime.tryParse('${interview['scheduledAt'] ?? ''}');
    var sending = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (sheetContext) => StatefulBuilder(
            builder: (sheetContext, setSheet) {
              Future<void> choose(String choice) async {
                if (sending) return;
                setSheet(() => sending = true);
                try {
                  final response = await AuthenticatedHttpClient.postJson(
                    Uri.parse('$baseUrl/api/phone-interviews/$id/when'),
                    body: {'when': choice},
                  );
                  if (response.statusCode != 200) {
                    if (mounted)
                      _showSnack(
                        response.statusCode == 409
                            ? '이미 진행 중이거나 끝난 면접이에요.'
                            : '시간을 바꾸지 못했어요. 다시 시도해 주세요.',
                      );
                    return;
                  }
                  ClientTrackingService.instance.track(
                    'phone_interview_when',
                    properties: {'choice': choice},
                  );
                  // 접수 완료 창이 예약 재조회보다 빨리 열려도 바꾼 방식으로 안내한다.
                  if (choice == 'chat' && mounted) {
                    setState(() {
                      _chatOnly = true;
                      _phoneInterview = null;
                    });
                  }
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  _loadPhoneInterview();
                } catch (_) {
                  if (mounted) _showSnack('시간을 바꾸지 못했어요. 다시 시도해 주세요.');
                } finally {
                  if (sheetContext.mounted) setSheet(() => sending = false);
                }
              }

              return PhoneInterviewWhenSheet(
                scheduledAt: scheduledAt,
                sending: sending,
                onChoose: choose,
              );
            },
          ),
    );
  }

  Future<void> _fetchClientProfile() async {
    if (widget.job.clientId == null) return;

    try {
      // 인증 불필요 경로(getClientProfile). 예전 /api/client/profile은
      // verifyToken이 걸려 구직자 토큰 만료/게스트면 401 → 회사명이 안 떴다.
      final url = Uri.parse('$baseUrl/api/job/profile/${widget.job.clientId}');
      final res = await http.get(url);
      if (res.statusCode == 200) {
        if (mounted) setState(() => clientProfile = jsonDecode(res.body));
      } else {
        print('❌ 클라이언트 프로필 응답 실패: ${res.statusCode}');
      }
    } catch (e) {
      print('❌ 클라이언트 프로필 불러오기 실패: $e');
    }
  }

  Future<void> _loadReviewSummary() async {
    final clientId = widget.job.clientId;
    if (clientId == null) {
      print('❌ clientId가 null임');
      return;
    }

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/review/summary?clientId=$clientId'),
      );

      if (response.statusCode == 200) {
        setState(() {
          reviewSummary = jsonDecode(response.body);
        });
      } else {
        print('❌ review summary 응답 오류: ${response.statusCode}');
      }
    } catch (e) {
      print('❌ 리뷰 요약 불러오기 실패: $e');
    }
  }

  Future<void> _fetchCounts() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/job/${widget.job.id}/counts'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (mounted)
          setState(() {
            viewCount = data['views'] ?? 0;
            bookmarkCount = data['bookmarks'] ?? 0;
          });
      } else {
        print('❌ 카운트 불러오기 실패: ${response.body}');
      }
    } catch (e) {
      print('❌ 카운트 네트워크 오류: $e');
    }
  }

  Future<void> _incrementViewCount() async {
    try {
      final response = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/job/${widget.job.id}/increment-view'),
        body: {'source': widget.source, 'campaign': widget.campaign},
      );
      if (response.statusCode != 200) {
        print('❌ 조회수 증가 실패: ${response.statusCode}');
      }
    } catch (e) {
      print('❌ 조회수 증가 중 예외 발생: $e');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// 상세 하단 버튼을 누른 것과 같은 판단. 지원할 수 없는 상태면 아무것도 하지 않고 상세에 머문다
  Future<void> _autoApplyFromList() async {
    if (!mounted) return;
    final type = (await SharedPreferences.getInstance()).getString('userType');
    if (!mounted) return;
    if (type == null) return _askSignupToApply();
    if (type != 'worker' || hasApplied || isClosed || isBlocked) return;
    if (_suspension?.isSuspended ?? false) return;
    if (widget.job.hasExternalApply) return _openExternalApplyPage();
    await _openApplySheet();
  }

  /// 지원 한 번(창 열기 ~ 끝)을 묶는 번호. 다시 보내기는 같은 번호로 남는다
  String _applyAttempt = '';

  bool _sheetUp = false;

  /// 보내기 전에 '지원 안 함'을 서버에서 확인했나. 확인을 못 했으면 나중에 보이는 지원이 새것인지 모른다
  bool _notAppliedBefore = false;

  /// 답을 못 받은 전송이 있었다 — 그 뒤 '이미 지원'(409)이면 그 전송이 접수된 것일 수 있다
  bool _unsureSent = false;

  /// 목록 지원 창에서 고른 내 정보 — 닫았다 다시 열어도 남고, 공고를 나가면 사라진다
  final Map<String, dynamic> _resumeChosen = {};

  void _logApply(String name, [Map<String, Object?> more = const {}]) =>
      ScreenAnalyticsService.instance.logEvent(
        name,
        params: {
          'job_id': widget.job.id,
          'category': widget.job.category,
          'source': widget.source,
          'entry': widget.autoApply ? 'list' : 'detail',
          ...more,
        },
        attemptId: _applyAttempt,
      );

  /// 목록에서 바로 누른 지원은 조건을 읽기 전이다 — 급여·일정·장소와 빈 이력서 칸을 한 창에서 보고 한 번에 보낸다.
  /// 닫으면 보내지 않고 이 상세에 남는다 (#2369)
  Future<void> _openApplySheet() async {
    if (_applying || hasApplied || _sheetUp) return;
    _sheetUp = true; // 창이 올라오기 전 두 번 눌러도 하나만
    _applyAttempt = const Uuid().v4();
    final job = widget.job;
    final pay =
        isNegotiablePayType(job.payType)
            ? '급여 협의'
            : '${job.payType} ${formatJobPay(job.pay, job.payType)}';
    final company = (job.company ?? '').trim();
    Future<_ApplyResult>? request;
    _logApply('worker_apply_sheet_open', {'sheet': 'confirm'});
    // 상세를 늦게 불러와도 창에 없던 전화 옵션으로 지원하지 않는다.
    final offeredPhone = _phoneInterviewEnabled;
    await showApplySheet(
      context,
      title: company.isEmpty ? job.title : '$company · ${job.title}',
      pay: job.isSameDayPay ? '$pay · 당일 지급' : pay,
      days: _getWorkingPeriodText(job),
      hours:
          job.workingHours.replaceAll('~', '').trim().isEmpty
              ? '시간 협의'
              : job.workingHours,
      place: _distanceOrLocationText(),
      phoneInterview: offeredPhone,
      schedule: job.postingDays,
      chatOnly: _chatOnly,
      onChatOnly: (value) {
        if (mounted) setState(() => _chatOnly = value);
      },
      profile: loadResumeProfile(),
      chosen: _resumeChosen,
      onOptionsOpen: () => _logApply('worker_apply_options_open'),
      onSend: () async {
        if (!mounted || _applying) return null;
        setState(() => _applying = true);
        final sent = request = _saveAndSend(requestPhone: offeredPhone && !_chatOnly);
        final result = await sent;
        if (!result.retry) return null;
        if (mounted) setState(() => _applying = false);
        return result.message;
      },
    );
    _sheetUp = false;
    if (!mounted) return;
    // 보내는 중에 창을 끌어내려 닫았으면 결과를 상세에서 알린다
    final closedWhileSending = _applying;
    final result = await request;
    if (!mounted) return;
    if (result == null || (result.retry && !closedWhileSending)) {
      _logApply('worker_apply_sheet_close', {
        'sheet': 'confirm',
        'stage': result == null ? 'before_send' : 'after_fail',
        'chosen': _resumeChosen.length,
      });
      if (result == null) _showSnack('아직 지원하지 않았어요. 지원하기를 다시 눌러 주세요.');
      return;
    }
    try {
      await _finishApply(result);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<_ApplyResult> _saveAndSend({required bool requestPhone}) async {
    if (!_startApply()) return const _ApplyResult();
    if (_resumeChosen.isNotEmpty) {
      try {
        await saveQuickResume(_resumeChosen);
      } catch (_) {} // 저장 실패가 지원을 막지 않는다
    }
    return _sendApply(chosen: _resumeChosen.length, requestPhone: requestPhone);
  }

  /// 지원 후 내 프로필 완성도 — 사장님이 보는 항목이라 지금 채울 이유가 가장 크다. 늦으면 건너뛴다
  Future<({int percent, String? next, bool hasPhoto})?> _myProfileCompleteness() async {
    try {
      final res = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/worker/profile'),
      ).timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      final raw = jsonDecode(res.body);
      final data =
          raw is Map && raw['data'] is Map ? raw['data'] as Map : raw as Map;
      final m = Map<String, dynamic>.from(data);
      final c = profileCompleteness(m);
      final img = '${m['profile_image_url'] ?? ''}'.trim();
      return (percent: c.percent, next: c.next, hasPhoto: img.isNotEmpty && img != 'null');
    } catch (_) {
      return null;
    }
  }

  Future<void> _busy(Future<void> Function() run) async {
    if (_applying) return;
    setState(() => _applying = true);
    try {
      await run();
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<void> _applyToJob() => _busy(_applyToJobRun);

  /// 상세를 읽고 누른 지원 — 확인 창을 더하지 않는다. 이력서에 빈칸이 있을 때만 한 번 묻는다
  Future<void> _applyToJobRun() async {
    _applyAttempt = const Uuid().v4();
    if (!_startApply()) return;

    // 0-1) 사장님이 먼저 보는 4가지 — 비어 있으면 한 번 묻는다. 시트를 닫으면 지원 취소
    final go = await ensureQuickResume(
      context,
      onShown: () => _logApply('worker_apply_sheet_open', {'sheet': 'resume'}),
      onOptionsOpen: () => _logApply('worker_apply_options_open', {'sheet': 'resume'}),
    );
    if (!go) {
      _logApply('worker_apply_sheet_close', {'sheet': 'resume', 'stage': 'before_send'});
      _showSnack('아직 지원하지 않았어요. 지원하기를 다시 눌러 주세요.');
      return;
    }
    if (!mounted) return;
    await _finishApply(await _sendApply());
  }

  /// 지원 의도를 남기고 정지 계정을 막는다. 보내도 되면 true
  bool _startApply() {
    // 퍼널: 지원 의도 → 성공/실패. 셋을 다 찍어야 어디서 깨지는지 보인다.
    _logApply('worker_apply_tap');
    // 정지(차단) 가드: _suspension이 없다면 기본값(정상)으로 판단
    final s =
        _suspension ??
        const SuspensionState(
          suspendedType: null,
          suspendedUntil: null,
          suspendedReason: null,
        );
    if (guardSuspended(context, s)) return true;
    _logApply('worker_apply_fail', {'reason': 'suspended'});
    return false; // 정지면 토스트 띄우고 중단
  }

  /// 지원 요청 한 번. 화면은 바꾸지 않고 결과만 준다
  Future<_ApplyResult> _sendApply({int chosen = 0, bool requestPhone = false}) async {
    _ApplyResult fail(String reason, String message, {int? status, bool retry = false}) {
      _logApply('worker_apply_fail', {'reason': reason, if (status != null) 'status': status});
      return _ApplyResult(status: status, message: message, retry: retry);
    }

    // 1) 기본 검증
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');
    if (workerId == null || widget.job.clientId == null || widget.job.id.toString().isEmpty) {
      return fail('login', Msg.loginRequired);
    }

    // 2) 요청
    _logApply('worker_apply_send', {'chosen': chosen});
    _phoneRequested = requestPhone && _phoneInterviewEnabled;
    final http.Response response;
    try {
      response = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/job/apply'),
        body: {
          'workerId': workerId,
          'jobId': widget.job.id, // int로 직접 전달
          // 지원 접수와 동시에 예약된다. 상세가 나중에 갱신돼도 안내하지 않은 전화는 걸지 않는다.
          'interviewMode': _phoneRequested ? 'phone' : 'chat',
          if (JobDetailScreen.linkSrc[widget.job.id] case final src?)
            'channel': src,
        },
      ).timeout(const Duration(seconds: 20));
    } on AuthSessionExpiredException {
      return fail('login', Msg.loginRequired);
    } catch (e) {
      debugPrint('❌ 지원 중 예외: $e');
      _unsureSent = true;
      // 답만 못 받았을 수 있다 — 접수됐는지 먼저 본다. 다시 보내도 서버가 사람·공고당 한 건만 받는다
      return switch (await _wasApplied(workerId)) {
        // 끝난 근무도 '지원돼 있음'이라, 전에 없던 것을 확인한 경우만 새 접수로 센다
        true => _notAppliedBefore ? _applied(recovered: true) : fail('duplicate', Msg.applyDuplicate, status: 409),
        false => fail('network', '아직 보내지 못했어요. 연결을 확인하고 다시 보내 주세요.', retry: true),
        null => fail('unknown', '접수됐는지 확인하지 못했어요. 다시 보내도 지원은 한 번만 접수돼요.', retry: true),
      };
    }

    final status = response.statusCode;
    if (status == 200) return _applied();
    String? why;
    try {
      why = (jsonDecode(response.body) as Map)['message']?.toString();
    } catch (_) {}
    if (why != null && why.isEmpty) why = null;
    if (status == 409) {
      // 서버는 새 접수 뒤 재시도·예전 지원·이미 끝난 근무에 모두 409를 준다. 취소했던 끝난 근무는 조회에 안 잡힌다
      if (_unsureSent && _notAppliedBefore && await _wasApplied(workerId) == true) {
        return _applied(recovered: true);
      }
      final done = why?.contains('완료') ?? false;
      return fail(done ? 'completed_before' : 'duplicate', done ? '이미 완료한 알바예요.' : Msg.applyDuplicate, status: status);
    }
    // 서버가 정지 계정으로 막을 경우(423 Locked 또는 403)
    if (status == 423 || status == 403) {
      return fail('blocked', why ?? '정지 상태에서는 지원할 수 없습니다.', status: status);
    }
    debugPrint('지원 실패: ${response.body}');
    if (status == 410) {
      return fail(
        'closed',
        _notOpenYet ? '아직 공개 전이라 지원할 수 없어요.' : '마감된 공고예요. 다른 공고를 찾아봐 주세요.',
        status: status,
      );
    }
    // 취소 한도 등은 서버가 이유를 준다 — '잠시 후 다시'로 덮었다(12-07 퍼널)
    if (status >= 400 && status < 500) {
      return fail('rejected', why ?? Msg.applyFailed, status: status);
    }
    return fail('server', Msg.applyFailed, status: status, retry: true);
  }

  _ApplyResult _applied({bool recovered = false}) {
    _logApply('worker_apply_complete', {if (recovered) 'recovered': 1});
    // ✅ apply 로그 추가
    final jobIdInt = int.tryParse(widget.job.id.toString());
    if (jobIdInt != null) {
      LogService.instance.logEvent(
        eventType: LogService.apply, // ← apply 로 수정
        jobId: jobIdInt,
      );
    }
    return const _ApplyResult(status: 200);
  }

  /// 이 공고에 지원돼 있나. 모르면 null
  Future<bool?> _wasApplied(int workerId) async {
    try {
      final res = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/job/check-applied'),
        body: {'workerId': workerId, 'jobId': int.tryParse(widget.job.id.toString())},
      ).timeout(const Duration(seconds: 5));
      return res.statusCode == 200 ? (jsonDecode(res.body) as Map)['applied'] == true : null;
    } catch (_) {
      return null;
    }
  }

  /// 결과를 상세에 알린다. 접수됐으면 채팅방·전화 면접·완료 안내까지
  Future<void> _finishApply(_ApplyResult result) async {
    if (!mounted) return;
    if (result.status != 200) {
      if (result.status == 409) setState(() => hasApplied = true);
      if (result.status == 410) setState(() => _gone = true);
      if (result.message case final message?) _showSnack(message);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId')!;
    final clientId = widget.job.clientId!;
    final String jobId = widget.job.id.toString();
    try {
      final profileRequest = _myProfileCompleteness();
      await _fetchApplicantCount();
      if (!mounted) return;
      setState(() => hasApplied = true);
      _loadSimilarJobs();

      final phoneConsent = _phoneRequested;
      final roomId = await startChatRoom(
        workerId,
        jobId,
        clientId,
        phoneInterviewConsent: phoneConsent,
      );
      if (roomId != null) {
        if (phoneConsent) await _showPhoneInterviewWhen();
        if (mounted) {
          try {
            await maybeShowFirstApplyPushPrimer(context);
          } catch (_) {
            // 권한 API 오류가 이미 성공한 지원을 실패로 보이게 하지 않는다.
          }
        }
        final profile = await profileRequest;
        if (!mounted) return;
        // 사진 없는 지원자 — 지원 직후 사진 한 장 권하기(12-21 대표: 모든 공고). 활동 알바생 3%만 사진이 있다
        final noPhoto = profile != null && !profile.hasPhoto;
        if (noPhoto) {
          ScreenAnalyticsService.instance.logEvent('worker_apply_photo_nudge', params: {'job_id': widget.job.id});
        }
        final choice = await showJobApplyDone(
          context,
          incomplete: profile?.next != null,
          noPhoto: noPhoto,
          chatInstead: _chatOnly || (phoneConsent && _phoneInterview?['status'] == 'skipped'),
          replyText: _replyText,
        );
        if (!mounted || choice == null) return;
        if (choice == 'secondary') {
          if (noPhoto) {
            ScreenAnalyticsService.instance.logEvent('worker_apply_photo_nudge_tap', params: {'job_id': widget.job.id});
          }
          Navigator.pushNamed(context, '/edit_profile_worker');
          return;
        }
        _openChat(roomId, workerId, clientId);
      } else {
        // 지원은 됐다 — 안내 시트가 없으니 지원 사실을 같이 알린다
        _showSnack('${Msg.applyDone} ${Msg.chatCreateFailed}');
      }
    } catch (e) {
      // 지원은 이미 접수됐다 — 실패로 보이게 하지 않는다
      debugPrint('❌ 지원 뒤 처리 중 예외: $e');
      _showSnack('${Msg.applyDone} ${Msg.chatCreateFailed}');
    }
  }

  Future<void> _openExternalApplyPage() async {
    final rawUrl = widget.job.externalApplyUrl?.trim();
    final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.trim().isEmpty) {
      _showSnack('외부 신청 페이지 주소가 올바르지 않아요.');
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      _showSnack('외부 신청 페이지를 열 수 없어요.');
    }
  }

  Future<void> _submitReport(
    String category,
    String detail,
    int jobId,
    int userId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final userPhone = prefs.getString('userPhone');
    final userType = prefs.getString('userType');

    try {
      final response = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/report/job'),
        body: {
          'jobId': jobId,
          'userId': userId,
          if (userType != null && userType.isNotEmpty) 'userType': userType,
          'userPhone': userPhone,
          'reasonCategory': category,
          'reasonDetail': detail,
        },
      );

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('신고를 접수했어요. 24시간 이내에 조치할게요.')),
        );
      } else {
        debugPrint('신고 전송 실패: ${response.body}');
        _showSnack(Msg.server);
      }
    } catch (e) {
      print('❌ 예외 발생: $e');
      _showSnack('신고를 접수하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
  }

  // 사장님이 켠 [전화로 지원](#270): 지원 기록을 먼저 남기고 — 서버는 그때만 번호를 준다 — 전화 앱을 연다.
  // 이미 지원했으면(409) 번호만 받아 다시 건다.
  Future<void> _phoneApply() => _busy(_phoneApplyRun);

  Future<void> _phoneApplyRun() async {
    final s =
        _suspension ??
        const SuspensionState(
          suspendedType: null,
          suspendedUntil: null,
          suspendedReason: null,
        );
    if (!guardSuspended(context, s)) return;
    if (!await ensureQuickResume(context) || !mounted) {
      if (mounted) _showSnack('아직 전화로 지원하지 않았어요.');
      return;
    }
    final params = {
      'job_id': widget.job.id,
      'category': widget.job.category,
      'channel': 'phone',
    };
    ScreenAnalyticsService.instance.logEvent(
      'worker_apply_tap',
      params: params,
    );
    final prefs = await SharedPreferences.getInstance();
    final workerId = prefs.getInt('userId');
    if (workerId == null) {
      _showSnack(Msg.loginRequired);
      return;
    }
    try {
      final res = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/job/apply'),
        body: {
          'workerId': workerId,
          'jobId': widget.job.id,
          'channel': 'phone',
          'interviewMode': 'chat', // 사장님께 직접 거는 전화와 아리 발신은 별개
        },
      );
      Map<String, dynamic> data = const {};
      try {
        data = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      } catch (_) {}
      final phone = (data['phone'] ?? '').toString();
      if ((res.statusCode == 200 || res.statusCode == 409) &&
          phone.isNotEmpty) {
        if (res.statusCode == 200) {
          ScreenAnalyticsService.instance.logEvent(
            'worker_apply_complete',
            params: params,
          );
          final jobIdInt = int.tryParse(widget.job.id.toString());
          if (jobIdInt != null)
            LogService.instance.logEvent(
              eventType: LogService.apply,
              jobId: jobIdInt,
            );
          await _fetchApplicantCount();
          if (mounted) setState(() => hasApplied = true);
        }
        // 묶음 2b: 서버가 전화 지원도 채팅방을 만들어 준다 — 통화 뒤 돌아오면 그 방(아리가 '전화로 지원했어요'를 남겨 둔다)
        final roomId = int.tryParse('${data['roomId'] ?? ''}');
        if (roomId != null && mounted)
          _openChat(roomId, workerId, widget.job.clientId);
        await _callAgencyPhone(phone);
        return;
      }
      ScreenAnalyticsService.instance.logEvent(
        'worker_apply_fail',
        params: {...params, 'status': res.statusCode},
      );
      _showSnack(data['message']?.toString() ?? Msg.applyFailed);
    } catch (_) {
      ScreenAnalyticsService.instance.logEvent(
        'worker_apply_fail',
        params: {...params, 'reason': 'network'},
      );
      _showSnack(Msg.network);
    }
  }

  void _openChat(int roomId, int workerId, Object? clientId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) => ChatRoomScreen(
              chatRoomId: roomId,
              jobInfo: {
                'title': widget.job.title,
                'pay': widget.job.pay,
                'posted_at':
                    widget.job.postedAtUtc?.toUtc().toIso8601String() ?? '',
                'publish_at':
                    widget.job.publishAt?.toUtc().toIso8601String() ?? '',
                'created_at':
                    widget.job.createdAt?.toUtc().toIso8601String() ?? '',
                'client_id': clientId,
                'worker_id': workerId,
                'client_company_name':
                    clientProfile?['company_name'] ??
                    widget.job.company ??
                    '기업',
                'client_thumbnail_url': clientProfile?['logo_url'] ?? '',
              },
            ),
      ),
    );
  }

  Future<void> _openAppliedChat() async {
    final workerId = myUserId;
    final clientId = widget.job.clientId;
    if (workerId == null || clientId == null) return;
    final roomId =
        widget.job.chatRoomId ??
        await startChatRoom(workerId, widget.job.id, clientId);
    if (!mounted) return;
    if (roomId == null) {
      _showSnack(Msg.chatCreateFailed);
      return;
    }
    _openChat(roomId, workerId, clientId);
  }

  Widget _buildPhoneInterviewAnswers() {
    final interview = _phoneInterview;
    if (!hasApplied ||
        interview == null ||
        !['done', 'partial'].contains(interview['status'])) {
      return const SizedBox.shrink();
    }
    const labels = {
      'date': '근무 날짜·시간',
      'experience': '경험',
      'vehicle': '차량·운전',
      'start': '시작 가능일',
      'custom': '사장님 질문',
    };
    final answers = (interview['answers'] as List?) ?? const [];
    return AppCard(
      children: [
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: const Text('사장님께 전해진 내 답', style: AppTextStyles.h3),
          children: [
            if ('${interview['line'] ?? ''}'.trim().isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Text('${interview['line']}', style: AppTextStyles.body1),
              ),
            for (final item in answers)
              if (item is Map && '${item['answer'] ?? ''}'.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 100,
                        child: Text(
                          labels[item['key']] ?? '${item['key']}',
                          style: AppTextStyles.body2,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${item['answer']}',
                          style: AppTextStyles.body1,
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 12),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '다르게 전해졌다면 채팅으로 바로잡아 주세요',
                style: AppTextStyles.caption,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: AppTextLink('채팅으로', onPressed: _openAppliedChat),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _callAgencyPhone(String phone) async {
    final uri = Uri.parse('tel:$phone');
    // canLaunchUrl은 iOS Info.plist에 tel이 없으면 false라 아이폰에서 전화가 안 걸렸다 — 바로 연다
    final ok = await launchUrl(uri).catchError((_) => false);
    if (!ok) _showSnack('전화 앱을 열 수 없어요');
  }

  // 전화로 연락해야 하는 공고(대행 · 전화 지원)의 [연락하기] 시트
  void _logContact(String name) => ScreenAnalyticsService.instance.logEvent(
    name,
    params: {'job_id': widget.job.id.toString()},
  );

  Future<String> _contactScript() async {
    final prefs = await SharedPreferences.getInstance();
    final name = (prefs.getString('userName') ?? '').trim();
    final j = widget.job;
    if (j.postingDays != null) {
      return '안녕하세요, ${name.isEmpty ? '' : '$name입니다. '}알바일주에서 ‘${j.title}’ 공고 보고 연락드려요. 지금도 모집 중인 날짜가 있을까요?';
    }
    final sd = j.startDate?.add(const Duration(hours: 9)); // KST 날짜
    final when = [
      if (sd != null) DateFormat('M월 d일').format(sd),
      if (!j.isTimeNegotiable && j.startTime.isNotEmpty) j.startTime,
    ].join(' ');
    // 말로 읽기 좋게: 앞의 [지역]·[모집] 꼬리표를 떼고 짧게
    var t = j.title.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim();
    if (t.isEmpty) t = j.title;
    if (t.length > 22) t = '${t.substring(0, 22).trim()}…';
    return '안녕하세요, ${name.isEmpty ? '' : '$name입니다. '}알바일주에서 \'$t\' 공고 보고 연락드려요.'
        '${when.isEmpty ? '' : ' $when 근무 가능합니다.'} 아직 구하시나요?';
  }

  // phone이 있으면(대행 공고) 바로 걸고 문자도 보낸다. 없으면(사장님 전화 지원) 지원 기록 후 걸어야 번호를 받으므로 기존 _phoneApply를 쓴다.
  Future<void> _openContactSheet(String? phone) async {
    final script = await _contactScript();
    if (!mounted) return;
    _logContact('contact_sheet_open');
    await showContactSheet(
      context,
      script: script,
      onCopy: () {
        _logContact('contact_copy');
        Clipboard.setData(ClipboardData(text: script));
        _showSnack('복사했어요');
      },
      onCall: () {
        _logContact('contact_call');
        if (phone == null) {
          _phoneApply();
          return;
        }
        final jobIdInt = int.tryParse(widget.job.id.toString());
        if (jobIdInt != null)
          LogService.instance.logEvent(
            eventType: LogService.call,
            jobId: jobIdInt,
          );
        ScreenAnalyticsService.instance.logEvent(
          'agency_call_click',
          params: {'job_id': widget.job.id.toString()},
        );
        _callAgencyPhone(phone);
      },
      onSms:
          phone == null
              ? null
              : () async {
                _logContact('contact_sms');
                final uri = Uri(
                  scheme: 'sms',
                  path: phone,
                  queryParameters: {'body': script},
                );
                final ok = await launchUrl(uri).catchError((_) => false);
                if (!ok) _showSnack('문자 앱을 열 수 없어요');
              },
    );
  }

  Widget _buildGuestApplyBar() {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(top: BorderSide(color: AppColors.borderSub)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: AppPrimaryButton(
            onPressed: isClosed ? null : _askSignupToApply,
            label: isClosed ? _closedLabel : '지원하기',
          ),
        ),
      ),
    );
  }

  Future<void> _askSignupToApply() async {
    final go = await showAppSheet(
      context,
      title: '가입하고 지원하기',
      message: '가입하면 이 공고로 바로 돌아와 지원할 수 있어요.',
      cancelLabel: '더 둘러보기',
      confirmLabel: '가입하기',
    );
    if (go != true || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      JobDetailScreen.pendingApplyJobKey,
      '${widget.job.id}',
    );
    if (!mounted) return;
    Navigator.pushNamed(context, '/signup-choice');
  }

  // 지원 버튼은 공고 본문 요청(isLoading)을 기다리지 않는다 — 쓰는 값이 지원·차단·정지 상태뿐(#410)
  Widget _buildApplyButton() {
    // 대행 공고도 앱 지원을 받는다. 예전엔 지원·채팅을 막고 전화/이메일만 보여줬는데
    // 그 경로는 플랫폼 밖이라 결과를 알 수 없었다. 막힘이 새서(AI 검색에 is_agency 누락)
    // 앱으로 들어온 지원 48건은 사장님 답장률 50%로 일반 공고(48.8%)와 같았다 —
    // 게스트 사장님도 알림톡 → 웹 보드로 받아 답한다(2026-09-21 실측).
    // 연락 방식은 둘로 나눈다 — '전화로 지원'(사장님 번호) · '앱으로 지원'(채팅).
    final isAgency = (widget.job.isAgency == true);
    final agencyPhone =
        widget.job.agencyPhone?.trim().replaceAll(RegExp(r'[^0-9+]'), '') ?? '';
    final agencyPhoneApply = isAgency && agencyPhone.isNotEmpty;
    // 사장님이 켠 전화 지원 — 번호는 지원 API가 준다. 이미 지원했어도 다시 걸 수 있게 hasApplied로는 막지 않는다
    final showPhoneApply = agencyPhoneApply || widget.job.allowPhoneApply;

    final isSuspended = _suspension?.isSuspended ?? false;
    final hasExternalApply = widget.job.hasExternalApply;
    final isButtonDisabled =
        isClosed ||
        (!hasExternalApply && (hasApplied || isBlocked || isSuspended));

    // 하단 고정 바: 흰 면 + 위 구분선. 주 버튼(파랑)은 하나만.
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(top: BorderSide(color: AppColors.borderSub)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 정상 상태 안내('채팅방이 바로 열려요')는 버튼 이름과 같은 말이라 뺐다.
              // 막힌 이유(마감·차단·정지·지원함)만 띠로 알린다.
              // 마감은 버튼('마감된 공고')이 이미 말한다 — 지원한 공고일 때만 띠로 채팅 안내
              if ((isButtonDisabled || hasExternalApply) &&
                  !(isClosed && !hasApplied)) ...[
                _buildApplyHint(isButtonDisabled: isButtonDisabled),
                const SizedBox(height: 8),
              ],
              // AI 응대가 켜진 공고 — 지원하면 무엇이 일어나는지 미리 (시안)
              if (widget.job.aiReplyOn &&
                  !_phoneInterviewEnabled &&
                  !isButtonDisabled &&
                  !hasExternalApply) ...[
                Text(
                  '지원하면 AI가 바로 근무 가능한지 물어봐요',
                  style: AppTextStyles.body2.copyWith(
                    color: AppColors.textBody,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (_phoneInterviewEnabled &&
                  !isButtonDisabled &&
                  !hasExternalApply)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(_chatOnly ? '지원 후 채팅으로 연락해요.' : '아리 전화면접 · 지원 전에 채팅으로 바꿀 수 있어요.',
                    style: AppTextStyles.body2),
                ),
              Row(
                children: [
                  if (showPhoneApply)
                    Expanded(
                      child: AppGrayButton(
                        height: 52,
                        onPressed:
                            (isClosed || isBlocked || _applying || isSuspended)
                                ? null
                                : () => _openContactSheet(
                                  agencyPhoneApply ? agencyPhone : null,
                                ),
                        label: '연락하기',
                        icon: Icons.call_outlined,
                      ),
                    )
                  else
                    // 관심 — 홈 목록의 하트와 같은 저장 (당근식: 지원 버튼 왼쪽)
                    SizedBox(
                      height: 52,
                      width: 52,
                      child: IconButton(
                        style: IconButton.styleFrom(
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                        ),
                        onPressed: _toggleBookmark,
                        tooltip: isBookmarked ? '관심 해제' : '관심 공고 저장',
                        icon: Icon(
                          isBookmarked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 26,
                          color:
                              isBookmarked
                                  ? AppColors.badgeNew
                                  : AppColors.textTertiary,
                        ),
                      ),
                    ),
                  const SizedBox(width: 10),
                  // 지원하기 버튼
                  Expanded(
                    child: AppPrimaryButton(
                      loading: _applying,
                      onPressed:
                          hasApplied && !hasExternalApply
                              ? () => _busy(_openAppliedChat)
                              : isButtonDisabled
                              ? null
                              : hasExternalApply
                              ? _openExternalApplyPage
                              : _phoneInterviewEnabled || widget.autoApply || widget.job.postingDays != null
                              ? _openApplySheet
                              : _applyToJob,
                      label:
                          (hasApplied && !hasExternalApply
                              ? '채팅 열기'
                              : isClosed
                              ? _closedLabel
                              : hasExternalApply
                              ? ((widget.job.externalApplyLabel
                                          ?.trim()
                                          .isNotEmpty ??
                                      false)
                                  ? widget.job.externalApplyLabel!.trim()
                                  : '자세히 보고 신청하기')
                              : isBlocked
                              ? '차단된 기업'
                              : isSuspended
                              ? '정지된 계정'
                              : isAgency
                              ? '앱으로 지원'
                              : '지원하기'),
                    ),
                  ),
                ],
              ),
              if (hasExternalApply) ...[
                const SizedBox(height: 8),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 14,
                      color: AppColors.textSecondary,
                    ),
                    SizedBox(width: 4),
                    Text(
                      '외부 페이지로 이동합니다',
                      style: TextStyle(
                        fontSize: AppFontSize.meta,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildApplyHint({required bool isButtonDisabled}) {
    String text;
    IconData icon;

    if (widget.job.hasExternalApply && !isClosed) {
      text = '공고 내용을 확인한 뒤 별도 신청 페이지에서 진행해요.';
      icon = Icons.open_in_new_rounded;
    } else if (hasApplied && _phoneInterview?['status'] == 'queued') {
      final when = callTimeText(_phoneInterview?['scheduledAt']);
      text = '아리(AI)가 $when 전화해요. 070 번호로 오면 받아 주세요.';
      icon = Icons.call_outlined;
    } else if (hasApplied) {
      text = '지원했어요. 사장님 답은 채팅으로 와요.';
      icon = Icons.check_circle_rounded;
    } else if (isClosed) {
      text = _notOpenYet ? '아직 공개 전 공고라 지원할 수 없어요.' : '마감된 공고라 새 지원을 받을 수 없어요.';
      icon = Icons.lock_clock_rounded;
    } else if (isBlocked) {
      text = '차단한 기업의 공고라 지원할 수 없어요.';
      icon = Icons.block_rounded;
    } else if (_suspension?.isSuspended ?? false) {
      text = '계정 상태 확인이 필요해 지원할 수 없어요.';
      icon = Icons.info_outline_rounded;
    } else {
      text = '지원하면 사장님과 대화할 채팅방이 바로 열려요.';
      icon = Icons.chat_bubble_outline_rounded;
    }
    return _applyHintBox(text, icon);
  }

  Widget _applyHintBox(String text, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.bgMuted, // 안내 문구는 누를 수 없다 — 파랑 금지
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              keepWords(text),
              style: TextStyle(
                fontSize: AppFontSize.body2,
                height: 1.25,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showReportDialog() async {
    final r = await showReportSheet(
      context,
      title: '이 공고를 신고할까요?',
      reasons: const [
        '사기 또는 허위 공고',
        '불법 또는 음란성 콘텐츠',
        '중복/도배/광고성',
        '연락 불가/잠수',
        '기타',
      ],
    );
    if (r == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    final jobId = int.tryParse(widget.job.id.toString());
    if (userId == null || jobId == null) {
      _showSnack(Msg.loginRequired);
      return;
    }
    await _submitReport(r.reason, r.detail, jobId, userId);
  }

  Widget _buildReviewSummary() {
    // 후기 0건이면 막대 3개가 전부 0 — 숨기는 게 '0'을 보여주는 것보다 낫다
    if (reviewSummary == null ||
        ((reviewSummary!['total'] as num?) ?? 0) == 0) {
      return const SizedBox.shrink();
    }

    final tags = reviewSummary!['tags'] as Map<String, dynamic>;
    final satisfaction = reviewSummary!['satisfaction'] as Map<String, dynamic>;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Divider(height: 1),
        const SizedBox(height: 12),
        const Text('근무 후기', style: AppTextStyles.h3),
        const SizedBox(height: 10),

        // 🔹 태그 시각화
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              tags.entries.take(5).map((entry) {
                return Chip(
                  label: Text('${entry.key} (${entry.value})'),
                  backgroundColor: AppColors.border,
                  labelStyle: const TextStyle(fontSize: AppFontSize.body2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                );
              }).toList(),
        ),

        const SizedBox(height: 16),
        const Text('지원자 만족도', style: TextStyle(fontWeight: FontWeight.w600)),

        const SizedBox(height: 6),
        _buildProgressRow(
          '추천해요',
          satisfaction['recommend'],
          AppColors.badgeUrgent,
        ),
        const SizedBox(height: 6),
        _buildProgressRow('만족해요', satisfaction['okay'], AppColors.textTertiary),
        const SizedBox(height: 6),
        _buildProgressRow('아쉬워요', satisfaction['bad'], AppColors.textDisabled),
      ],
    );
  }

  Widget _buildProgressRow(String label, int count, Color color) {
    final int total = (reviewSummary?['total'] ?? 0) as int;
    // 0으로 나눔 방지 + [0,1] 클램프
    final double percent = (total > 0) ? (count / total).clamp(0.0, 1.0) : 0.0;

    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: const TextStyle(fontSize: AppFontSize.button),
          ),
        ),
        Expanded(
          child: LinearProgressIndicator(
            value: percent,
            color: color,
            backgroundColor: AppColors.border,
            minHeight: 10,
          ),
        ),
        const SizedBox(width: 8),
        Text('$count명', style: const TextStyle(fontSize: AppFontSize.body2)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final postedUtc =
        widget
            .job
            .postedAtUtc; // == widget.job.publishAt ?? widget.job.createdAt
    final postedLabel = widget.job.isScheduled ? '게시 예정' : '게시일';

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('공고 상세'),
        centerTitle: false,
        actions: [
          if (_shouldShowReportButton())
            IconButton(
              tooltip: '신고',
              icon: const Icon(
                Icons.flag_outlined,
                color: AppColors.textSecondary,
              ),
              onPressed: () => _showReportDialog(),
            ),
        ],
      ),
      body:
          isLoading
              ? const AppSkeletonList(rows: 4)
              : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  // 섹션은 화면 끝까지 흰 면, 사이는 8px 회색 띠 (리디자인 2026-10)
                  // 급여·날짜·시간·동네가 첫 화면에 — 사진이 위면 상세 조회자 10.5%만 지원했다(12-15)
                  _buildHeaderCard(postedLabel, postedUtc),
                  // 크기를 알기 전엔 띠에 두고, 전단으로 판정되면 접는다(대부분 화면이 뜨기 전에 판정)
                  AnimatedSize(
                    duration: AppMotion.fast,
                    child: Builder(builder: (_) {
                      final top = _imageUrlsFull.where((u) => !_isPoster(u)).toList();
                      return top.isEmpty
                          ? const SizedBox(width: double.infinity)
                          : _ImagesCarousel(
                            urls: top,
                            aspects: _imageAspect,
                            failed: _imageFailed,
                            onOpen: _openImage,
                            onRetry: _retryImage,
                          );
                    }),
                  ),
                  if (userType == 'worker') _buildPhoneInterviewAnswers(),
                  _buildApplyReasons(),
                  _buildSimilarAfterApply(),
                  const SizedBox(height: 8),
                  _buildJobCoreSection(),
                  if (widget.job.lat != 0 && widget.job.lng != 0) ...[
                    const SizedBox(height: 8),
                    Container(
                      color: AppColors.bgCard,
                      padding: const EdgeInsets.all(20),
                      child: _buildLocationSection(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  // 알바생에게 열람·저장 수는 지원 판단에 쓸모가 없었다(12-05 디자인 점수) — 사장님에게만
                  if (_isOwner) _buildOwnerStatsLine(),
                  const SizedBox(height: 8),
                  _buildClientSection(),
                  // 면접 준비는 근무 조건을 다 읽은 뒤에 — 설명 바로 아래선 읽는 흐름을 끊었다
                  if (userType == 'worker') ...[
                    const SizedBox(height: 8),
                    _buildInterviewPrepRow(),
                  ],
                  // 근처 다른 공고(#443) — 이 공고 하나만 보고 떠나지 않게
                  if (userType == 'worker' && _nearbyJobs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _buildNearbyJobs(),
                  ],
                  // 🔹 광고 배너 (원더 제휴) — 내 공고 관리 화면 끝을 광고로 맺지 않는다
                  if (!_isOwner) ...[
                    const SizedBox(height: 16),
                    const AdBannerWidget(
                      placement: 'app_job_detail',
                      margin: EdgeInsets.symmetric(horizontal: 16),
                    ),
                  ],
                ],
              ),
      // 구직자: 지원 버튼. 비로그인: 같은 자리에 지원하기 → 가입 후 이 공고로 돌아온다.
      // (예전엔 비로그인이면 버튼이 아예 없어 둘러보던 신규 구직자가 지원할 길이 없었다)
      bottomNavigationBar:
          _isOwner && !isLoading
              ? _buildOwnerBar()
              : userType == 'worker'
              ? _buildApplyButton()
              : userType == null && !isLoading
              ? _buildGuestApplyBar()
              : null,
    );
  }

  /// 상단 요약. 급구식 순서: 뱃지 → 제목 → **급여(가장 크게)** → 일정·시간·거리·지원자 줄.
  /// 예전엔 색 아이콘 2×2 타일(JobMetaSection)과 아래 '근무 정보'가 같은 값을 두 번 보여줬다.
  Widget _buildHeaderCard(String postedLabel, DateTime? postedUtc) {
    final job = widget.job;
    final negotiable = isNegotiablePayType(job.payType);
    final hours =
        job.workingHours.replaceAll('~', '').trim().isEmpty
            ? null
            : job.workingHours;
    final badges = <Widget>[
      if (_isOwner)
        isClosed
            ? const JobSignalBadge(label: '마감')
            : _publishTooLate
            ? const JobSignalBadge(
              label: '공개 전에 근무가 끝나요',
              signal: JobSignal.time,
            )
            : job.isScheduled
            ? const JobSignalBadge(label: '공개 대기')
            : const JobSignalBadge(label: '모집중', signal: JobSignal.trust),
      if (job.isUrgent)
        const JobSignalBadge(
          label: '긴급',
          signal: JobSignal.time,
          icon: Icons.bolt_rounded,
        ),
      if (job.isSameDayPay == true)
        const JobSignalBadge(label: '당일지급', signal: JobSignal.money),
      if (job.isCertifiedCompany)
        const JobSignalBadge(label: '인증업체', signal: JobSignal.trust),
      if (job.category.trim().isNotEmpty) JobSignalBadge(label: job.category),
    ];
    // 목록과 같은 값만 — 예전엔 회사명이 없으면 담당자 실명이 떠서 목록(주소)과 달랐다
    final company = (job.company ?? '').trim();
    final requirements = formatRequirements(job.requiredCerts);

    return Container(
      width: double.infinity,
      color: AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (badges.isNotEmpty) ...[
            Wrap(spacing: 6, runSpacing: 6, children: badges),
            const SizedBox(height: 10),
          ],
          if (company.isNotEmpty) ...[
            Text(
              company,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body2,
            ),
            const SizedBox(height: 4),
          ],
          Text(
            job.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.h2,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatJobPay(job.pay, job.payType),
                style:
                    negotiable
                        ? AppTextStyles.h3.copyWith(
                          color: AppColors.textSecondary,
                        )
                        : AppTextStyles.jobPayDisplay,
              ),
              if (!negotiable && job.payType.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(job.payType, style: AppTextStyles.jobPayUnit),
              ],
            ],
          ),
          if (_hourlyLine(job) case final line?) ...[
            const SizedBox(height: 2),
            Text(
              line,
              style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
            ),
          ],
          const SizedBox(height: 18),
          // 핵심 네 줄 — 작업 지시서처럼 라벨·값 장부. 2×2 회색 칸은 값이 '송도…'로 잘렸다(S22 실측 11-15)
          const Divider(height: 1, thickness: 1, color: AppColors.border),
          _factCell('근무일', keepDates(_getWorkingPeriodText(job)), schedule: job.postingDays),
          _factCell('시간', hours ?? '협의'),
          _factCell('위치', _distanceOrLocationText()),
          _factCell(
            '모집',
            job.headcountPerDay != null ? '하루 ${job.headcountPerDay}명' : job.headcount != null ? '${job.headcount}명' : '인원 협의',
            sub: applicantCount > 0 ? '지원 $applicantCount명' : '첫 지원 가능',
            last: true,
          ),
          // 사장님 본인 공고: 급여·시간을 보는 이 자리에서 아리에게 바로 맡긴다(12-24 #2134 Codex 관문1·2)
          if (_isOwner && !isClosed) ...[
            const SizedBox(height: 4),
            AppTextLink('시급·시간 바꾸기 · 아리가 해 줘요', icon: Icons.edit_outlined,
                onPressed: () => showAriAskSheet(context,
                    first: "'${job.title}' 공고(공고 ${job.id}) 시급이나 근무 시간을 바꾸고 싶어")),
          ],
          if (_replyTimeText() case final t? when !_isOwner) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  // 누를 수 없는 안내라 파랑 대신 중립(CTA Blue — 12-15 디자인 점검). 연파랑 바탕은 강조 박스로 허용
                  const Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: '이 사장님은 보통 '),
                          TextSpan(
                            text: t,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const TextSpan(text: ' 안에 답장해요'),
                        ],
                      ),
                      style: AppTextStyles.body2.copyWith(
                        fontSize: AppFontSize.button,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          // 전단에만 적힌 조건이 많다 — 사진·설명 아래까지 내려가지 않고 바로 읽게
          if (_imageUrlsFull.where(_isPoster).firstOrNull case final poster?) ...[
            const SizedBox(height: 4),
            Transform.translate(
              offset: const Offset(-8, 0), // AppTextLink 안쪽 여백만큼 — 글줄을 맞춘다
              child: AppTextLink('모집 안내문 보기', icon: Icons.description_outlined, onPressed: () => _openImage(poster)),
            ),
          ],
          // 지원 조건(이수증·검진 등)은 긴 설명 속에 묻혀 지원 뒤에야 알게 됐다 — 지원 버튼 전에 보이게
          if (requirements != null) ...[
            const SizedBox(height: 12),
            _factRow(Icons.assignment_outlined, '지원 조건 · $requirements'),
          ],
          const SizedBox(height: 10),
          if (postedUtc != null)
            Text(
              widget.job.isScheduled
                  ? '$postedLabel ${DateFormat('M월 d일 HH:mm').format(postedUtc.toLocal())}'
                  : '${formatPostedAgo(postedUtc)} 등록',
              style: AppTextStyles.caption,
            ),
        ],
      ),
    );
  }

  Widget _factCell(String label, String value, {PostingDays? schedule, String? sub, bool last = false}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: AppColors.borderSub))),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 56, child: Text(label, style: AppTextStyles.body2.copyWith(height: 1.55))),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: value),
                    if (sub != null)
                      TextSpan(
                        text: '  ·  $sub',
                        style: const TextStyle(fontWeight: FontWeight.w400, color: AppColors.textSecondary),
                      ),
                  ],
                ),
                style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600, height: 1.4),
              ),
              if (schedule != null && schedule.days.length > 3) PostingCalendarLink(schedule),
            ],
          ),
        ),
      ],
    ),
  );

  /// 사장님 답장 중앙값(서버 reply_median_min). 하루 넘으면 안 보인다 — '보통 3일'은 지원을 막기만 한다
  String? _replyTimeText() {
    final m = (clientProfile?['reply_median_min'] as num?)?.toInt();
    if (m == null || m > 24 * 60) return null;
    if (m < 10) return '10분';
    if (m < 60) return '${((m + 9) ~/ 10) * 10}분';
    return '${(m + 59) ~/ 60}시간';
  }

  /// 일급이면 시급으로 환산 (휴게 빼고). 시간을 모르면 null
  String? _hourlyLine(Job job) {
    if (job.payType != '일급' || job.isTimeNegotiable) return null;
    final pay = int.tryParse(job.pay.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    int? toMin(String? t) {
      final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch((t ?? '').trim());
      return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
    }

    final s = toMin(job.startTime), e = toMin(job.endTime);
    if (pay <= 0 || s == null || e == null) return null;
    var mins = e - s;
    if (mins <= 0) mins += 24 * 60;
    final brk = job.breakMinutes ?? 0;
    final work = mins - brk;
    if (work <= 0) return null;
    final hourly = NumberFormat('#,###').format((pay * 60 / work).round());
    return brk > 0
        ? '시급으로 $hourly원 · 휴게 ${_breakText(brk)} 빼고 ${_breakText(work)}'
        : '시급으로 $hourly원';
  }

  Widget _factRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.textTertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobCoreSection() {
    final isAgency = (widget.job.isAgency == true);
    final description =
        widget.job.description?.trim().isNotEmpty == true
            ? widget.job.description!.trim()
            : isAgency
            ? '상세 설명이 많이 적혀 있지 않아요.\n아래에서 전화로 지원하거나 앱으로 지원할 수 있어요.'
            : '상세 설명이 많이 적혀 있지 않아요.\n궁금한 점은 채팅으로 바로 물어보면 좋아요';

    return Container(
      padding: const EdgeInsets.all(20),
      color: AppColors.bgCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('하는 일', style: AppTextStyles.h3),
          const SizedBox(height: 10),
          // 사장님 원문을 소제목·목록·문단으로 나눠 보여 준다 (글자는 그대로)
          JobDescriptionText(description),
          ..._buildPosters(),
        ],
      ),
    );
  }

  /// 전단·공고문 그림 — 자르지 않고 화면 폭 그대로, 누르면 크게(알바몬 상세요강처럼)
  List<Widget> _buildPosters() {
    final posters = _imageUrlsFull.where(_isPoster).toList();
    if (posters.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      const Divider(height: 1, thickness: 1, color: AppColors.borderSub),
      const SizedBox(height: 6),
      Row(
        children: [
          const Expanded(child: Text('모집 안내문', style: AppTextStyles.h3)),
          AppTextLink('크게 보기', icon: Icons.fullscreen_rounded, onPressed: () => _openImage(posters.first)),
        ],
      ),
      for (final (i, url) in posters.indexed) ...[
        SizedBox(height: i == 0 ? 6 : 14),
        Semantics(
          button: true,
          label: '모집 안내문 크게 보기',
          child: GestureDetector(
            onTap: () => _openImage(url),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Image(
                image: _jobImage(url),
                width: double.infinity,
                fit: BoxFit.fitWidth,
                frameBuilder: appImageFrame,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _buildInterviewPrepRow() {
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: InkWell(
        onTap: _openInterviewPrep,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.bgMuted,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.primaryDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI로 면접 준비하기',
                  style: AppTextStyles.body2.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 사장님: 읽은 뒤 바로 할 일 — 예전엔 하단 버튼이 없어 뒤로 가서 ⋯ 메뉴를 찾아야 했다
  Widget _buildOwnerBar() {
    final job = widget.job;
    return AppBottomBar(
      child: Row(
        children: [
          if (!isClosed) ...[
            Expanded(
              child: AppGrayButton(
                height: 52,
                onPressed:
                    () => Navigator.pushNamed(
                      context,
                      '/edit_job',
                      arguments: job.id,
                    ),
                label: '공고 수정',
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 2,
            child: AppPrimaryButton(
              label: applicantCount > 0 ? '지원자 $applicantCount명 보기' : '지원자 보기',
              onPressed:
                  () => Navigator.pushNamed(
                    context,
                    '/applicants',
                    arguments: job.id,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerStatsLine() {
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          const Text('공고 반응', style: AppTextStyles.body2),
          const Spacer(),
          Text(
            '열람 ${_formatCount(viewCount)} · 저장 ${_formatCount(bookmarkCount)} · 지원 $applicantCount',
            style: AppTextStyles.body2.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  static String _breakText(int m) =>
      m % 60 == 0
          ? '${m ~/ 60}시간'
          : m < 60
          ? '$m분'
          : '${m ~/ 60}시간 ${m % 60}분';

  Widget _buildLocationSection() {
    final lat = _site?.lat ?? double.tryParse(widget.job.lat.toString()) ?? 0;
    final lng = _site?.lng ?? double.tryParse(widget.job.lng.toString()) ?? 0;
    final address = (_site?.address ?? widget.job.location).toString().trim();

    String stationText() {
      if (_nearStationName == null || _nearStationName!.isEmpty) return '';
      final w = _nearStationWalkMin;
      if (w == null) return '가까운 ${_nearStationName!}';
      return '가까운 ${_nearStationName!}역 도보 $w분';
    }

    final coordText = '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
    final copyText = address.isNotEmpty ? address : coordText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('근무 위치', style: AppTextStyles.h3),
        const SizedBox(height: 6),
        Text(
          address.isNotEmpty ? address : '위치: $coordText',
          style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
        ),
        if (widget.job.locationDetail != null)
          Text(widget.job.locationDetail!, style: AppTextStyles.body1),
        const SizedBox(height: 4),

        // 거리는 맨 위 요약에 이미 있다 — 여기선 거기 없는 '가까운 역'만 (2026-10 평가: 거리 3번 반복)
        if (stationText().isNotEmpty)
          Text(
            stationText(),
            style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
          ),

        // 근무지가 여러 곳인 공고. 아래 지도·길찾기·주소복사는 전부 대표 근무지
        // 기준이라, 나머지를 안 보여주면 구직자가 다른 지점으로 갈 수 있다.
        if (widget.job.locations.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '이 공고는 근무지가 ${widget.job.geoPoints.length}곳이에요',
                  style: const TextStyle(
                    fontSize: AppFontSize.button,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final loc in widget.job.geoPoints)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.place_outlined,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            loc.address,
                            style: const TextStyle(
                              fontSize: AppFontSize.body2,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Text(
                  '어느 지점인지는 사장님과 대화하면서 정해요.',
                  style: TextStyle(
                    fontSize: AppFontSize.caption,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 10),

        // ✅ 지도(기존 풀맵 이동 유지)
        GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder:
                    (_) => FullMapScreen(
                      lat: lat,
                      lng: lng,
                      address: address.isNotEmpty ? address : null,
                    ),
              ),
            );
          },
          child: Container(
            height:
                _isOwner ? 120 : 200, // 사장님은 자기 근무지 — 지원 현황보다 앞서 크게 보일 이유가 없다
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.textDisabled),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: km.KakaoMap(
                    initialPosition: km.LatLng(latitude: lat, longitude: lng),
                    initialLevel: 17,
                  ),
                ),
                const Align(
                  alignment: Alignment.center,
                  child: IgnorePointer(
                    child: Icon(
                      Icons.location_pin,
                      size: 32,
                      color: AppColors.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // 주소가 '울산광역시'처럼 시 단위뿐이면 핀·길찾기가 정확한 출근지처럼 보였다 → 버튼 대신 안내(12-05 디자인 점수)
        if (address.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).length <=
            2)
          const Text(
            '대략적인 위치예요. 정확한 근무지는 사장님께 채팅으로 물어보세요.',
            style: AppTextStyles.body2,
          )
        else ...[
          // ✅ 액션 버튼들 (길찾기 / 주소복사)
          Row(
            children: [
              Expanded(
                child: AppGrayButton(
                  onPressed:
                      () => _openKakaoDirections(
                        lat,
                        lng,
                        name: widget.job.title,
                      ),
                  label: '길찾기',
                  icon: Icons.directions_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppGrayButton(
                  onPressed: () => _copyAddress(copyText),
                  label: '주소 복사',
                  icon: Icons.copy_rounded,
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),
          const Text(
            '정확한 위치는 사장님과 대화하면서 한 번 더 확인해보는 게 좋아요',
            style: AppTextStyles.caption,
          ),
        ],
      ],
    );
  }

  Widget _buildClientSection() {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap:
          userType == 'worker' && widget.job.clientId != null
              ? () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder:
                        (context) =>
                            ClientProfileScreen(clientId: widget.job.clientId!),
                  ),
                );
              }
              : null,
      child: Container(
        decoration: BoxDecoration(color: Colors.white),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ===== 상단 프로필 헤더 =====
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 로고(원형 테두리)
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.border, width: 2),
                  ),
                  child: CircleAvatar(
                    radius: 26,
                    backgroundColor: AppColors.bgMuted,
                    backgroundImage:
                        clientProfile != null &&
                                clientProfile!['logo_url'] != null
                            ? NetworkImage(clientProfile!['logo_url'])
                            : null,
                    child:
                        (clientProfile == null ||
                                clientProfile!['logo_url'] == null)
                            ? const Icon(
                              Icons.business,
                              color: AppColors.textTertiary,
                            )
                            : null,
                  ),
                ),
                const SizedBox(width: 14),
                // 회사명/설명/배지
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 회사명
                      Text(
                        _getCompanyName(),
                        style: AppTextStyles.h3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      // 배지 + 설명 한 줄
                      Row(
                        children: [
                          if (widget.job.isCertifiedCompany == true) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 0,
                              ),
                              child: const JobSignalBadge(
                                label: '인증업체',
                                signal: JobSignal.trust,
                                icon: Icons.verified,
                                pill: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              clientProfile?['description'] ??
                                  widget.job.locationCity,
                              style: const TextStyle(
                                fontSize: AppFontSize.body2,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // 액션 (워커만)
                if (userType == 'worker') ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.bgPage,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.textDisabled),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Text(
                          '사업자 정보',
                          style: TextStyle(
                            fontSize: AppFontSize.meta,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(width: 6),
                        Icon(
                          Icons.arrow_forward_ios,
                          size: 12,
                          color: AppColors.textTertiary,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),

            const SizedBox(height: 16),
            const Divider(height: 1),

            if (((clientProfile?['worked_with_count'] as num?) ?? 0) > 0) ...[
              const SizedBox(height: 12),
              Text(
                '알바일주에서 ${clientProfile!['worked_with_count']}명과 함께 일했어요',
                style: AppTextStyles.body2.copyWith(
                  fontSize: AppFontSize.button,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
            // 이 회사의 다른 공고. 예전 '등록한 공고 0 · 채용 확정 0' 타일은 서버가 숫자를 안 줘 늘 0이었다
            if (((clientProfile?['job_count'] as num?) ?? 0) > 1 &&
                userType == 'worker' &&
                widget.job.clientId != null) ...[
              const SizedBox(height: 4),
              InkWell(
                onTap:
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder:
                            (_) => ClientJobListScreen(
                              clientId: widget.job.clientId!,
                            ),
                      ),
                    ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Text(
                        '이 회사 공고 ${clientProfile!['job_count']}개 보기',
                        style: AppTextStyles.body1.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            // 리뷰 요약 섹션 (후기 없으면 구분선까지 숨김)
            _buildReviewSummary(),
          ],
        ),
      ),
    );
  }
}

// 크기를 재는 쪽과 그리는 쪽이 같은 그림을 써 두 번 받지 않는다
ImageProvider _jobImage(String url) => ResizeImage.resizeIfNeeded(1200, null, NetworkImage(url));

class _ImagesCarousel extends StatefulWidget {
  final List<String> urls; // 띠에 보일 사진(전단 제외)
  final Map<String, double> aspects;
  final Set<String> failed;
  final void Function(String url) onOpen, onRetry;

  const _ImagesCarousel({
    required this.urls,
    required this.aspects,
    required this.failed,
    required this.onOpen,
    required this.onRetry,
  });

  @override
  State<_ImagesCarousel> createState() => _ImagesCarouselState();
}

class _ImagesCarouselState extends State<_ImagesCarousel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SizedBox(
        height: 200,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Stack(
            children: [
              PageView.builder(
                itemCount: urls.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _photo(urls[i]),
              ),
              if (urls.length > 1)
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: IgnorePointer(
                    child: _chip(
                      Text(
                        '${_page.clamp(0, urls.length - 1) + 1} / ${urls.length}',
                        style: AppTextStyles.caption.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photo(String url) {
    if (widget.failed.contains(url)) {
      return ColoredBox(
        color: AppColors.bgMuted,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('사진을 불러오지 못했어요', style: AppTextStyles.body2),
            AppTextLink('다시 불러오기', onPressed: () => widget.onRetry(url)),
          ],
        ),
      );
    }
    return Semantics(
      button: true,
      label: '사진 크게 보기',
      child: GestureDetector(
        onTap: () => widget.onOpen(url),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: AppColors.bgMuted,
              child: Image(
                image: _jobImage(url),
                // 정사각에 가까운 그림은 글자가 든 안내문일 수 있다 — 위아래를 자르지 않는다
                fit: (widget.aspects[url] ?? 0) >= 0.9 ? BoxFit.contain : BoxFit.cover,
                frameBuilder: appImageFrame,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: _chip(const Icon(Icons.fullscreen_rounded, size: 20, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _chip(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(AppRadius.sm)),
    child: child,
  );
}

class MapWithSafeMarker extends StatefulWidget {
  final double lat, lng;
  const MapWithSafeMarker({super.key, required this.lat, required this.lng});
  @override
  State<MapWithSafeMarker> createState() => _MapWithSafeMarkerState();
}

class _MapWithSafeMarkerState extends State<MapWithSafeMarker> {
  km.KakaoMapController? _c;
  bool _done = false;

  Future<void> _place() async {
    if (_c == null || _done) return;

    // 1) 프레임이 실제로 붙을 때까지 대기
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // 사이즈 0이면 또 대기
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    final pos = km.LatLng(latitude: widget.lat, longitude: widget.lng);

    // setPoiVisible은 실패해도 무시 — 루프 밖에서 단 1회 호출
    try {
      await _c!.setPoiVisible(isVisible: true);
    } catch (_) {}

    // 2) 최대 10회, 100ms 간격 재시도
    Exception? last;
    for (var i = 0; i < 10; i++) {
      try {
        await _c!.moveCamera(
          cameraUpdate: km.CameraUpdate.fromLatLng(pos),
          animation: const km.CameraAnimation(
            duration: 200,
            autoElevation: true,
            isConsecutive: false,
          ),
        );

        await _c!.addMarker(
          markerOption: km.MarkerOption(id: 'one_pin', latLng: pos),
        );

        // (시각 확인용) 인포윈도우
        await _c!.addInfoWindow(
          infoWindowOption: km.InfoWindowOption(
            id: 'iw_one_pin',
            latLng: pos,
            title: '여기',
          ),
        );

        _done = true;
        return;
      } catch (e) {
        last = e is Exception ? e : Exception(e.toString());
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    debugPrint('[KAKAO] still failing: $last');
  }

  @override
  Widget build(BuildContext context) {
    final pos = km.LatLng(latitude: widget.lat, longitude: widget.lng);
    return SizedBox(
      height: 200, // 0이 아니게 확실히 고정
      child: km.KakaoMap(
        initialPosition: pos,
        initialLevel: 17,
        onMapCreated: (c) {
          _c = c;
          WidgetsBinding.instance.addPostFrameCallback((_) => _place());
        },
      ),
    );
  }
}

/// 지원 요청 한 번의 결과. [message]는 접수되지 않은 이유, [retry]는 그대로 다시 보내도 되는 실패
class _ApplyResult {
  final int? status;
  final String? message;
  final bool retry;
  const _ApplyResult({this.status, this.message, this.retry = false});
}

Future<String?> showJobApplyDone(
  BuildContext context, {
  required bool incomplete,
  bool noPhoto = false,
  bool chatInstead = false,
  String? replyText,
}) => showAppSuccess(
  context,
  // 윙크 일주이 톡 (12-07 알바생 순간들) · 답 예상 한 줄(12-14 리팩 1단계)
  title: '사장님께 전했어요!',
  message: [
    if (chatInstead) '이번엔 전화 없이 채팅으로 이어가요.'
    else if (replyText != null) '$replyText.\n답이 오면 바로 알려 드릴게요.'
    else '답이 오면 바로 알려 드릴게요.',
    '채용이 확정되면 내 근무에 표시돼요.', // 접수와 채용 확정은 다르다(#2369)
    if (noPhoto) '사진을 넣으면 사장님이 나를 알아보기 쉬워요.',
  ].join('\n'),
  mood: IljuiMood.wink,
  motion: IljuiMotion.pop,
  primaryLabel: '사장님에게 메시지 보내기',
  secondaryLabel: noPhoto ? '사진 넣기' : incomplete ? '내 프로필 채우기' : null,
);
