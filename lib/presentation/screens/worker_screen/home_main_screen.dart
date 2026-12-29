import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:geocoding/geocoding.dart';
import 'package:kpostal/kpostal.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/models/job.dart';
import '../../../data/services/job_service.dart';
import 'job_detail_screen.dart';
import 'recent_jobs_screen.dart';
import 'notification_inbox_screen.dart';
import 'package:iljujob/config/constants.dart';
import 'dart:convert';
import 'package:iljujob/data/models/ad_banner.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'package:iljujob/data/services/log_service.dart';
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/data/services/ai_labor_service.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/whats_new_card.dart';
import 'package:iljujob/presentation/ari/ari_owner_screens.dart';
import 'package:iljujob/widget/job_list_tile.dart';
import 'package:iljujob/widget/ad_banner_widget.dart';
import 'package:iljujob/data/services/ad_banner_service.dart';
import 'package:iljujob/utils/desired_work_match.dart';
import 'package:iljujob/utils/home_job_search.dart';
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/data/models/partner_recruit_post.dart';
import 'package:iljujob/presentation/screens/worker_screen/partner_recruit_detail_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/standard_recruit_detail_screen.dart';
import 'package:iljujob/data/services/notificaion_service.dart';
import 'package:iljujob/main.dart'; // sendFcmTokenUnified
import 'package:iljujob/widget/push_permission.dart';
import 'home_nudges.dart';
import 'home_search_sheet.dart';
import 'package:iljujob/data/services/ai_consent.dart';

class HomeMainScreen extends StatefulWidget {

  const HomeMainScreen({super.key});

  @override
  State<HomeMainScreen> createState() => _HomeMainScreenState();
}

final _reNonDigit = RegExp(r'[^0-9]');
final _reWhitespace = RegExp(r'\s+');

class _HomeMainScreenState extends State<HomeMainScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _shimmerCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300), // 빛줄기 주기라 토큰 대신 그대로
  )..repeat(); // 왼쪽 → 오른쪽으로 한 방향 흐름
  String? _workerGender;

  List<Job> allJobs = [];
  List<Job> filteredJobs = [];
  List<String> bookmarkedJobIds = [];
  List<int> appliedJobIds = [];
  // 기본 추천순: 가까운 것 + 최근 것을 섞는다 (최신순이면 '내 주변'에 27km 공고가 맨 위로 왔다)
  String sortType = '추천순';
  double currentLatitude = 0.0;
  double currentLongitude = 0.0;
  double selectedDistance = 30;
  bool _firstHomeNearby = false;
  List<String> _desiredWorks = const []; // 프로필 desired_work. 비회원은 빈 값
  bool _firstHomeNearbyLogged = false;
  // 가입 직후 첫 홈인지 읽기 전엔 '새로 생겼어요'를 띄우지 않는다 — 떴다 사라지며 조회만 찍힌다(#443)
  bool _firstHomeRead = false;
  int _itemsToShow = 10;
  bool isLoading = true;
  bool _loadFailed = false; // 못 불러온 것과 공고가 없는 것은 다르다
  // ── 필터 규칙 (2026-10) ────────────────────────────────────
  // 기본값 = 조건 없음 + 추천순. 정렬은 목록 제목 오른쪽 한 곳에서만 바꾼다.
  // 필터는 실제 공고 값으로 정확히 걸리는 것만: 급여 유형·업종·당일지급·시급 공고의 최소 시급.
  // 근무일은 '공고가 있는 날'만 개수와 함께 고르게 한다(12-25 시안) — 빈 날을 골라 목록이 비던 게 10-26에 뺀 이유
  HomeFilter _filter = const HomeFilter();
  int get _sheetFilterCount => _filter.pay.length + _filter.category.length + (_filter.minWage > 0 ? 1 : 0);
  bool get _hasConditions => _filter.parts.isNotEmpty;

  /// 검색·조건 바꾸기는 모두 여기로. 정렬은 그대로 둔다
  void _setFilter(HomeFilter f) {
    setState(() => _filter = f);
    _applyFiltersThrottled();
  }

  final ScrollController _scrollController = ScrollController();
  bool _loadingMore = false;
  bool isAvailableToday = false;
  bool _savingAvailability = false;
  bool _availabilityEdited = false;
  bool _isGuest = true;
  bool _guestChecked = false; // _isGuest 기본값이 true라 로그인한 사람에게 가입 띠가 번쩍이지 않게
  int _jobsReqSeq = 0;
  bool _isLoadingJobs = false;
  bool _distanceExpanded = false;

  // 목록 보기 방식: 'near'(내 주변, 기본) · 'region'(지역) · 'nationwide'(전국).
  // 반경만 있을 땐 노출 중인 공고가 전국 17건인데(2026-09-21) 대전 구직자는 0건,
  // 부산은 2건만 봤다. 푸시·긴급호출은 계속 거리 기준이고 목록만 넓힌다.
  String _scope = 'near';
  String? _regionSido;
  // 내 위치의 시·군·구 이름('인천 연수구'). '내 주변' 보기의 앱바 제목에만 쓴다
  String? _myRegionLabel;
  String? _regionSigungu;
  static const _kScopeKey = 'job_list_scope';
  static const _kRegionSidoKey = 'job_list_region_sido';
  static const _kRegionSigunguKey = 'job_list_region_sigungu';
  bool get _isNearScope => _scope == 'near';

  bool _withinSelectedDistance(Job job) {
    if (_firstHomeNearby) {
      if (job.isNationwide) return false;
      final km = job.distanceKmFrom(currentLatitude, currentLongitude);
      return km != null && km <= selectedDistance;
    }
    return job.withinRadiusKm(currentLatitude, currentLongitude, selectedDistance);
  }

  // 알바생 홈 시안(2026-11): 내 주변이 적거나 없을 때 '조금 먼 공고'와 '최근 7일 근처 공고 수'.
  // 전국 모집 중 공고가 12개(11-01)라 대부분 0~2개를 본다 — 빈 화면 대신 다음 행동을 준다
  List<Job> _fartherJobs = [];
  // 30km 밖 공고가 남았을 때 '전국 공고 N개 보기' 한 줄의 N(모집 중 전체). 0이면 줄을 안 그린다
  int _nationwideCount = 0;

  // 빈 화면 이벤트는 build 안에서 찍혀 다시 그릴 때마다 쌓였다(30일 283명에게 5,090회, 11-23) → 홈 화면당 원인별 1회
  final Set<String> _emptyLogged = {};
  void _logEmptyOnce(String cause, bool noLocation) {
    if (!_emptyLogged.add(cause)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ScreenAnalyticsService.instance.logEvent(
        'worker_empty_jobs_shown',
        params: {'cause': cause, 'no_location': noLocation},
      );
    });
  }
  // 내 주변 빈 화면을 새 모양으로 그릴 때 — 검색·조건 때문이거나 위치를 모르면 기존 빈 화면
  bool get _nearEmptyCase =>
      _isNearScope && !_hasConditions && currentLatitude != 0.0 && currentLongitude != 0.0;
  int? _recentNearbyCount;

  bool _genderHintDismissed = false;
  static const _kGenderHintKey = 'gender_hint_dismissed';

  // 카드별 닫기 상태. 다른 광고주의 카드까지 숨기지 않는다.
  List<AdBanner> _jobAds = [];

  /// 어드민 '광고 배너(제휴)'의 `app_partner_recruit` 행이 활성인지.
  /// 계약 종료·사고 시 앱 배포 없이 즉시 내리기 위한 스위치.
  /// 기본 false — 서버 확인 전이나 조회 실패 시엔 노출하지 않는다(안전한 기본값).
  // 공고형 광고(어드민 '앱·공고형 광고'). 여럿이면 접속마다 하나를 고른다
  AdBanner? _jobAd;
  static const _kPartnerCardHiddenUntilKey = 'partner_card_hidden_until_';
  static const _partnerCardHideDays = 7;

  // 근무지가 여러 곳이면 가장 가까운 곳까지의 거리. 필터가 '고양으로 통과'시킨
  // 공고에 대표좌표(수원) 거리를 표시하면 목록과 카드가 서로 다른 말을 한다.
  double? _distanceKmFromUser(Job job) {
    if (currentLatitude == 0.0 || currentLongitude == 0.0) return null;
    return job.distanceKmFrom(currentLatitude, currentLongitude);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenAnalyticsService.instance.logScreenView('worker_home');
    // 알림 권한은 첫 공고 상세 뒤에 묻는다(widget/push_permission.dart).
    _loadGenderHintDismissed();
    _loadPartnerAdActive();
    _loadAvailableTodayStatus();
    _loadWorkerProfileBrief();
    _loadJobAlertsState();
    // _initGps(공고 로드 뒤)보다 먼저 — 첫 홈엔 '새로 생겼어요'를 빼고 근처 공고부터(#443)
    SharedPreferences.getInstance().then((p) async {
      final guestFirst = await _isGuestFirstVisit(p);
      if (!mounted) return;
      setState(() {
        if (p.getBool('worker_first_home_nearby') ?? false) _firstHomeNearby = true;
        if (guestFirst) _firstHomeNearby = true;
        _firstHomeRead = true;
      });
    });
    _loadBookmarks()
        .then((_) async {
          await _init();
          await _loadJobsWithAppliedStatus();
          if (mounted) setState(() => isLoading = false);
        })
        .catchError((e) async {
          await _init();
          await _loadJobsWithAppliedStatus();
          if (mounted) setState(() => isLoading = false);
        });

    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels >= pos.maxScrollExtent - 200) {
        _loadMoreItems();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shimmerCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadGenderHintDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _genderHintDismissed = prefs.getBool(_kGenderHintKey) ?? false;
    });
  }

  Future<void> _dismissGenderHint() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kGenderHintKey, true);
    if (!mounted) return;
    setState(() => _genderHintDismissed = true);
  }

  /// 어드민 토글·노출기간을 서버에서 확인한다.
  /// `GET /api/banners?placement=`는 is_active=1 + start_at/end_at 범위만 돌려주므로
  /// 행이 하나라도 오면 활성, 비었으면 비활성이다.
  Future<void> _loadPartnerAdActive() async {
    final rows = await AdBannerService.instance.fetchBanners(
      'app_partner_recruit',
    );
    if (!mounted || rows.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final available = rows.where((ad) => now >= (prefs.getInt('$_kPartnerCardHiddenUntilKey${ad.id}') ?? 0)).toList();
    if (!mounted) return;
    // ponytail: 무작위 = 기대값으로 균등 노출. 광고주별 노출 보장(가중치)이 필요해지면 sort_order 가중
    setState(() { _jobAds = available; _jobAd = available.isEmpty ? null : available[Random().nextInt(available.length)]; });
  }

  Future<void> _dismissPartnerCard() async {
    final hidden = _jobAd;
    if (hidden == null) return;
    final prefs = await SharedPreferences.getInstance();
    final until = DateTime.now().add(
      const Duration(days: _partnerCardHideDays),
    );
    await prefs.setInt(
      '$_kPartnerCardHiddenUntilKey${hidden.id}',
      until.millisecondsSinceEpoch,
    );
    if (!mounted) return;
    setState(() {
      _jobAds = _jobAds.where((ad) => ad.id != hidden.id).toList();
      _jobAd = _jobAds.isEmpty ? null : _jobAds[Random().nextInt(_jobAds.length)];
    });
  }

  bool _isApplying = false;

  void _applyFiltersThrottled() {
    if (_isApplying) return;
    _isApplying = true;
    try {
      _applyFilters();
    } finally {
      _isApplying = false;
    }
  }

  Future<void> _loadWorkerProfileBrief() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final workerId = prefs.getInt('userId');
      if (workerId == null || await _isGuestPrefs(prefs)) return;
      final res = await http.get(
        Uri.parse('$baseUrl/api/worker/profile?id=$workerId'),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final gender = data['gender'];
        if (!mounted) return;
        setState(() {
          _desiredWorks = '${data['desired_work'] ?? ''}'
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          _workerGender =
              (gender is String && gender.trim().isNotEmpty) ? gender : null;
        });
        // 공고가 먼저 와 있었다면 희망 업종 가산이 빠진 채 정렬됐다 — 한 번 다시 정렬
        if (_desiredWorks.isNotEmpty && allJobs.isNotEmpty) _applyFilters();
      }
    } catch (e) {
      debugPrint('_loadWorkerProfileBrief 오류: $e');
    }
  }

  Future<void> _loadJobsWithAppliedStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    // 비회원도 공고는 불러온다 — 예전엔 userId가 없으면 여기서 끝나 '가입 없이 보기'가 늘 빈 화면이었다(12-01)
    if (userId != null) await fetchAppliedJobs(userId);
    await _loadJobs();
  }

  // main.dart 의 sendFcmTokenUnified 로 위임 (iOS APNS 대기·응답 확인·재시도 포함)
  Future<void> retryFcmTokenSend() => sendFcmTokenUnified();

  // 일하고 싶은 위치(직접 고른 주소). 있으면 GPS 대신 '내 주변'의 중심 — 위치 권한이 없어도 된다
  static const _kWorkLocKey =
      'work_location'; // {"lat":..,"lng":..,"label":".."}

  Future<void> _init() async {
    await _initGps();
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        _kWorkLocKey,
      );
      if (raw == null) return;
      final d = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        currentLatitude = (d['lat'] as num).toDouble();
        currentLongitude = (d['lng'] as num).toDouble();
        _myRegionLabel = d['label'] as String?;
      });
    } catch (_) {}
  }

  static const _kGuestFirstHomeKey = 'guest_first_home_done';
  /// 비회원 = 사용자 번호가 없거나 토큰이 비었음(_loadBookmarks와 같은 기준)
  Future<bool> _isGuestPrefs(SharedPreferences p) async =>
      p.getInt('userId') == null || (await AuthenticatedHttpClient.accessToken()).isEmpty;

  Future<bool> _isGuestFirstVisit(SharedPreferences p) async =>
      !(p.getBool(_kGuestFirstHomeKey) ?? false) && await _isGuestPrefs(p);

  Future<void> _initGps() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('worker_first_home_nearby') ?? false) {
      _firstHomeNearby = true;
      selectedDistance = 30; // 30km로 받아 와서 _loadJobs에서 5→10→30 중 고른다
      await prefs.remove('worker_first_home_nearby');
    } else if (await _isGuestFirstVisit(prefs)) {
      // 비회원 첫 방문도 같은 반경 고르기 — 한 번만
      _firstHomeNearby = true;
      selectedDistance = 30;
      await prefs.setBool(_kGuestFirstHomeKey, true);
    }
    // 기본은 '내 주변'. 앱바에는 내 위치의 시·군·구 이름을 보여준다(아래 위치 확인 뒤)
    // 앱을 켤 때는 늘 내 위치부터. '전국'은 빈 화면·목록 끝에서 한 번 넓혀 보는 것이라 기억하지 않는다
    // (예전엔 한 번 누르면 영구 기본값이 돼 '디폴트가 전국'으로 보였다 — 2026-10-24 대표 폰 실측)
    final saved = prefs.getString(_kScopeKey);
    _scope = _firstHomeNearby ? 'near' : (saved == 'region' ? 'region' : 'near');
    _regionSido = prefs.getString(_kRegionSidoKey);
    _regionSigungu = prefs.getString(_kRegionSigunguKey);
    if (_scope == 'region' && (_regionSido ?? '').isEmpty) _scope = 'near';
    double lat = prefs.getDouble('currentLatitude') ?? 0.0;
    double lng = prefs.getDouble('currentLongitude') ?? 0.0;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            currentLatitude = 0.0;
            currentLongitude = 0.0;
          });
        }
        return;
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        // OS 팝업 앞에 이유 한 장 — 홈에 들어오자마자 설명 없이 팝업이 떴다(S22 11-15)
        // 12-15 애플 반려(5.1.1(iv)): 버튼은 '계속'만, 닫아도 OS 팝업으로 간다 — '위치 허용'·'나중에' 금지
        if (mounted) {
          await showAppSheet(
            context,
            title: '내 주변 공고를 보여 드릴게요',
            message: '집에서 가까운 일을 거리순으로 보여 드리고, 근처 사장님이 급하게 사람을 찾을 때 연락받을 수 있어요.',
            confirmLabel: '계속',
          );
        }
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            currentLatitude = 0.0;
            currentLongitude = 0.0;
          });
        }
        return;
      }

      final last = await Geolocator.getLastKnownPosition();
      if ((lat == 0.0 && lng == 0.0) && last != null) {
        lat = last.latitude;
        lng = last.longitude;
      }

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
        ).timeout(const Duration(seconds: 5));
      } on TimeoutException {}

      final finalLat = pos?.latitude ?? lat;
      final finalLng = pos?.longitude ?? lng;

      if (mounted) {
        setState(() {
          currentLatitude = finalLat;
          currentLongitude = finalLng;
        });
      }

      if (finalLat != 0.0 && finalLng != 0.0) {
        if (prefs.getString(_kWorkLocKey) == null) {
          _loadMyRegionLabel(finalLat, finalLng); // 기다리지 않는다 — 제목만 바뀐다
        }
        sendLocationToServer(finalLat, finalLng);
        await prefs.setDouble('currentLatitude', finalLat);
        await prefs.setDouble('currentLongitude', finalLng);
      }
    } catch (e) {
      debugPrint('위치 오류: $e');
      if (mounted) {
        setState(() {
          currentLatitude = 0.0;
          currentLongitude = 0.0;
        });
      }
    }
  }

  /// 현재 좌표 → '인천 연수구'. 1순위 서버(카카오), 실패하면 기기 geocoder(시·도만).
  /// iOS geocoder는 광역시의 구를 주지 않는다(인천광역시/동춘동만 옴).
  Future<void> _loadMyRegionLabel(double lat, double lng) async {
    String? label;
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/job/my-region?lat=$lat&lng=$lng'))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        label = [d['sido'], d['sigungu']].whereType<String>().join(' ');
      }
    } catch (_) {}
    if ((label ?? '').isEmpty) {
      try {
        final marks = await placemarkFromCoordinates(lat, lng);
        // '인천광역시' → '인천' (서버 표기와 맞춘다)
        label =
            marks.isEmpty
                ? null
                : marks.first.administrativeArea?.replaceAll(
                  RegExp(r'(특별자치시|특별자치도|광역시|특별시|도)$'),
                  '',
                );
      } catch (_) {}
    }
    if (!mounted || (label ?? '').isEmpty) return;
    setState(() => _myRegionLabel = label);
  }

  List<String> _parseBookmarksResponse(String body) {
    final ids = <String>[];
    dynamic json;
    try {
      json = jsonDecode(body);
    } catch (e) {
      return ids;
    }

    void pickFromList(List list) {
      for (final e in list) {
        if (e is Map) {
          final jobId =
              (e['job_id'] ?? e['jobId'] ?? e['job'] ?? e['id'])?.toString();
          if (jobId != null && jobId.isNotEmpty) ids.add(jobId);
        }
      }
    }

    if (json is List) {
      pickFromList(json);
    } else if (json is Map) {
      final list =
          (json['data'] ??
              json['bookmarks'] ??
              json['items'] ??
              json['results']);
      if (list is List) pickFromList(list);
    }
    return ids;
  }

  Future<void> _loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    final token = await AuthenticatedHttpClient.accessToken();
    final guest = userId == null || token.isEmpty;
    if (mounted) setState(() { _isGuest = guest; _guestChecked = true; });
    if (guest) return;

    final url1 = Uri.parse('$baseUrl/api/bookmark/list?userId=$userId');
    try {
      // 토큰을 실어 보낸다 — 토큰 없이 userId만으로 부르면 서버가 남의 관심 목록도 내준다(12-15 점검)
      final resp = await AuthenticatedHttpClient.get(url1);
      if (resp.statusCode == 200) {
        final ids = _parseBookmarksResponse(resp.body);
        if (!mounted) return;
        setState(() => bookmarkedJobIds = ids.toSet().toList());
        return;
      }
      final url2 = Uri.parse('$baseUrl/api/bookmark/list?workerId=$userId');
      final resp2 = await AuthenticatedHttpClient.get(url2);
      if (resp2.statusCode == 200) {
        final ids = _parseBookmarksResponse(resp2.body);
        if (!mounted) return;
        setState(() => bookmarkedJobIds = ids.toSet().toList());
      }
    } catch (e, st) {
      debugPrint('loadBookmarks exception: $e\n$st');
    }
  }

  Future<void> _openJobDetail(Job job, {bool autoApply = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JobDetailScreen(job: job, autoApply: autoApply,
            source: _filter.query.trim().isEmpty ? 'list' : 'search'),
      ),
    );
    // 상세에서 지원·관심 저장했을 수 있다 — 돌아오면 '지원 완료'·하트를 맞춘다
    final userId = (await SharedPreferences.getInstance()).getInt('userId');
    if (userId == null || !mounted) return;
    await Future.wait([fetchAppliedJobs(userId), _loadBookmarks()]);
    if (mounted) setState(() {});
  }

  /// 화면은 먼저 바꾸고, 저장이 실패하면 되돌리고 알린다 (예전엔 실패해도 켜진 것처럼 보였다)
  Future<void> setAvailableToday(bool available) async {
    if (_savingAvailability) return;
    setState(() {
      _savingAvailability = true;
      _availabilityEdited = true;
      isAvailableToday = available;
    });
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    var ok = false;
    if (userId != null) {
      try {
        final res = await AuthenticatedHttpClient.patchJson(
          Uri.parse('$baseUrl/api/worker/available-today'),
          body: {'userId': userId, 'availableToday': available},
        ).timeout(const Duration(seconds: 8));
        ok = res.statusCode == 200;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _savingAvailability = false;
      if (!ok) isAvailableToday = !available;
    });
    if (ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          userId == null
              ? '로그인하면 오늘 근무 가능 상태를 켤 수 있어요.'
              : '저장하지 못했어요. 잠시 후 다시 눌러주세요.',
        ),
      ),
    );
  }

  Future<void> _loadAvailableTodayStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    if (userId == null) return;
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/api/worker/available-status?userId=$userId'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (!mounted || _availabilityEdited) return;
        setState(() {
          isAvailableToday = data['availableToday'] ?? false;
        });
      }
    } catch (e) {
      debugPrint('네트워크 오류: $e');
    }
  }

  Future<void> sendLocationToServer(double lat, double lng) async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    if (userId == null) return;
    try {
      await AuthenticatedHttpClient.patchJson(
        Uri.parse('$baseUrl/api/worker/update-location'),
        body: {'userId': userId, 'lat': lat, 'lng': lng},
      );
    } catch (e) {
      debugPrint('위치 저장 예외: $e');
    }
  }

  PreferredSizeWidget _guestSignupBar() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(56),
      child: Container(
        color: AppColors.primaryLight,
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '가입하면 우리 동네 새 공고를 바로 알려 드려요',
                style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFFEE500),
                foregroundColor: const Color(0xFF191919),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 40),
              ),
              onPressed: () {
                ScreenAnalyticsService.instance.logEvent('guest_signup_bar_tap', params: {'where': 'worker_home'});
                // 가입 화면에서 둘러보기로 들어왔으면 돌아가 카카오 가입을 바로 띄운다. 아니면 가입 화면으로
                final nav = Navigator.of(context);
                if (nav.canPop()) {
                  nav.pop('kakao');
                } else {
                  nav.pushNamed('/signup-choice');
                }
              },
              child: const Text('카카오로 3초 가입', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleBookmark(String jobId) async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId');
    final token = await AuthenticatedHttpClient.accessToken();
    if (userId == null || token.isEmpty) {
      if (!mounted) return;
      final join = await showAppSheet(
        context,
        title: '관심 공고 저장하기',
        message: '가입하면 마음에 드는 공고를 저장할 수 있어요.',
        cancelLabel: '계속 둘러보기',
        confirmLabel: '가입하기',
      );
      if (join == true && mounted) {
        Navigator.pushNamed(context, '/signup-choice');
      }
      return;
    }

    final wasBookmarked = bookmarkedJobIds.contains(jobId);
    final endpoint = wasBookmarked ? 'remove' : 'add';
    final url = Uri.parse('$baseUrl/api/bookmark/$endpoint');

    try {
      final resp = await AuthenticatedHttpClient.postJson(
        url,
        body: {'worker_id': userId, 'job_id': jobId},
      );

      if (resp.statusCode == 200) {
        if (!mounted) return;
        setState(() {
          if (wasBookmarked) {
            bookmarkedJobIds.remove(jobId);
          } else {
            bookmarkedJobIds.add(jobId);
          }
        });
        if (!wasBookmarked) {
          final jobIdInt = int.tryParse(jobId);
          if (jobIdInt != null) {
            LogService.instance.logEvent(
              eventType: LogService.bookmark,
              jobId: jobIdInt,
            );
          }
        }
        return;
      }

      if (resp.body.contains('이미 북마크됨')) {
        if (!mounted) return;
        setState(() {
          if (!bookmarkedJobIds.contains(jobId)) bookmarkedJobIds.add(jobId);
        });
        await _loadBookmarks();
        return;
      }

      if (resp.body.contains('북마크 내역 없음') || resp.body.contains('존재하지')) {
        if (!mounted) return;
        setState(() {
          bookmarkedJobIds.remove(jobId);
        });
        await _loadBookmarks();
        return;
      }

      await _loadBookmarks();
    } catch (e, st) {
      debugPrint('toggle exception: $e\n$st');
      await _loadBookmarks();
    }
  }

  Future<void> fetchAppliedJobs(int userId) async {
    try {
      // 토큰을 실어야 서버가 query 의 workerId 대신 본인 것만 돌려준다.
      final response = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/apply/my-jobs?workerId=$userId'),
      );
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        final List<int> ids = [];
        for (final item in data) {
          final isCanceled = (item['is_canceled_by_worker'] ?? 0) == 1;
          if (isCanceled) continue;
          final dynamic rawJobId = item['job_id'] ?? item['id'];
          if (rawJobId == null) continue;
          final int? parsed = int.tryParse(rawJobId.toString());
          if (parsed != null) ids.add(parsed);
        }
        if (!mounted) return;
        setState(() {
          appliedJobIds = ids;
        });
      }
    } catch (e) {
      debugPrint('네트워크 오류: $e');
    }
  }

  Future<void> _loadJobs() async {
    if (_isLoadingJobs) return;
    _isLoadingJobs = true;
    final req = ++_jobsReqSeq;

    try {
      final hasLocation = currentLatitude != 0.0 && currentLongitude != 0.0;
      final jobs = await JobService.fetchJobs(
        clientId: null,
        lat: hasLocation ? currentLatitude : null,
        lng: hasLocation ? currentLongitude : null,
        radiusKm: selectedDistance,
        scope: _scope,
        sido: _regionSido,
        sigungu: _regionSigungu,
      );
      if (req != _jobsReqSeq || !mounted) return;

      final prefs = await SharedPreferences.getInstance();
      final workerId = prefs.getInt('userId');
      final userType = prefs.getString('userType');

      Map<String, Map<String, dynamic>> scoreMap = {};

      if (workerId != null && userType == 'worker') {
        try {
          final aiRes = await AuthenticatedHttpClient.get(
            Uri.parse(
              '$baseUrl/api/rank/jobs?workerId=$workerId&lat=$currentLatitude&lng=$currentLongitude&limit=100',
            ),
          ).timeout(const Duration(seconds: 6));

          if (aiRes.statusCode == 200) {
            final data = jsonDecode(aiRes.body);
            final items = (data['items'] ?? data) as List? ?? [];
            for (final item in items) {
              final jobId = (item['jobId'] ?? item['job_id'])?.toString();
              if (jobId == null) continue;
              scoreMap[jobId] = {
                'score': (item['score'] as num?)?.toDouble(),
                'reasons':
                    (item['reasons'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                    <String>[],
              };
            }
          }
        } catch (e) {
          debugPrint('AI 매칭 로드 실패 (무시): $e');
        }
      }

      final enrichedJobs =
          jobs.map((j) {
            final ai = scoreMap[j.id];
            if (ai == null) return j;
            return j.copyWith(
              matchScore: ai['score'] as double?,
              matchReasons: ai['reasons'] as List<String>,
            );
          }).toList();

      if (req != _jobsReqSeq || !mounted) return;

      final nowUtc = DateTime.now().toUtc();

      bool isPinnedActive(Job j) =>
          j.pinnedUntil != null && j.pinnedUntil!.isAfter(nowUtc);
      bool isFutureScheduled(Job j) =>
          j.publishAt != null && j.publishAt!.isAfter(nowUtc);
      bool isExpired(Job j) =>
          j.expiresAt != null && !j.expiresAt!.isAfter(nowUtc);

      final validJobs = <Job>[];
      for (final j in enrichedJobs) {
        if (j.status == 'closed' || j.status == 'deleted') continue;
        if (isExpired(j)) continue;
        if (isFutureScheduled(j)) continue;
        validJobs.add(j);
      }

      // 첫 홈: 5km 고정이면 신규 82%가 '공고가 없어요'를 봤다(12-01) → 공고 3개 이상 나오는 가장 작은 반경
      if (_firstHomeNearby && hasLocation && !_firstHomeNearbyLogged) {
        selectedDistance = pickFirstHomeRadius(validJobs, currentLatitude, currentLongitude, nowUtc);
      }

      List<Job> filtered = validJobs;
      if (_isNearScope && currentLatitude != 0.0 && currentLongitude != 0.0) {
        // 근무지가 여러 곳인 공고는 하나만 반경 안이어도 통과한다.
        // 전국 공고·좌표 없는 공고도 여기서 버리지 않는다 — Job.withinRadiusKm이
        // 목록·필터 양쪽에서 같은 판단을 하도록 모아뒀다.
        filtered =
            validJobs
                .where(_withinSelectedDistance)
                .toList();
      }

      int idAsInt(String s) => int.tryParse(s) ?? 0;
      filtered.sort((a, b) {
        final apin = isPinnedActive(a), bpin = isPinnedActive(b);
        if (apin != bpin) return bpin ? 1 : -1;
        if (apin && bpin) {
          final cp = b.pinnedUntil!.compareTo(a.pinnedUntil!);
          if (cp != 0) return cp;
        }
        final ap =
            a.publishAt ??
            a.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        final bp =
            b.publishAt ??
            b.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
        final cd = bp.compareTo(ap);
        if (cd != 0) return cd;
        return idAsInt(b.id).compareTo(idAsInt(a.id));
      });

      if (req != _jobsReqSeq || !mounted) return;
      allJobs = validJobs;
      _loadFailed = false;
      // 정렬·당일지급·급여형 칩이 첫 로드에도 먹도록 같은 필터를 탄다
      _applyFilters();
      if (_firstHomeNearby && hasLocation && !_firstHomeNearbyLogged) {
        _firstHomeNearbyLogged = true;
        ScreenAnalyticsService.instance.logEvent(
          'worker_first_home_nearby_shown',
          params: {'count': filteredJobs.length, 'radius_km': selectedDistance.toInt(), 'soon_count': pickSoonNearbyJobs(filteredJobs, currentLatitude, currentLongitude, nowUtc).length},
        );
      }
      if (_isNearScope && hasLocation && filtered.length < 8) {
        final farther = _loadFarther(req, filtered.map((j) => j.id).toSet(), countRecent: filtered.isEmpty);
        // 첫 홈이 비면 '가장 가까운 공고'가 뜰 때까지 기다린다 — '공고가 없어요'가 잠깐 보였다 사라지지 않게
        if (_firstHomeNearby && filtered.isEmpty) {
          await farther;
        } else {
          unawaited(farther);
        }
      } else if (mounted) {
        setState(() {
          _fartherJobs = [];
          _nationwideCount = 0;
          _recentNearbyCount = null;
        });
      }
    } catch (e) {
      debugPrint('_loadJobs 오류: $e');
      if (mounted && req == _jobsReqSeq) {
        setState(() => _loadFailed = true);
        if (allJobs.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('새 공고를 불러오지 못했어요. 조금 전 목록이에요.')),
          );
        }
      }
    } finally {
      if (req == _jobsReqSeq) _isLoadingJobs = false;
    }
  }

  /// 반경 밖~30km 모집 중 공고를 가까운 순으로 5개(30km 안이 비면 가장 가까운 5개) + (비었으면) 최근 7일 근처 공고 수
  Future<void> _loadFarther(int req, Set<String> nearIds, {required bool countRecent}) async {
    try {
      final all = await JobService.fetchJobs(
        clientId: null,
        lat: currentLatitude,
        lng: currentLongitude,
        scope: 'nationwide',
      );
      final nowUtc = DateTime.now().toUtc();
      double dist(Job j) => j.distanceKmFrom(currentLatitude, currentLongitude) ?? double.infinity;
      final farther = all
          .where((j) =>
              !nearIds.contains(j.id) &&
              j.status != 'closed' &&
              (j.expiresAt == null || j.expiresAt!.isAfter(nowUtc)) &&
              (j.publishAt == null || !j.publishAt!.isAfter(nowUtc)))
          .toList()
        ..sort((a, b) => dist(a).compareTo(dist(b)));
      int? recent;
      if (countRecent) {
        final res = await http.get(Uri.parse(
          '$baseUrl/api/job/recent-nearby-count?lat=$currentLatitude&lng=$currentLongitude&radiusKm=${selectedDistance.toStringAsFixed(0)}',
        )).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) recent = (jsonDecode(res.body)['count'] as num?)?.toInt();
      }
      if (req != _jobsReqSeq || !mounted) return;
      // 30km까지만 '조금 먼 공고'로 — 그 밖은 '전국 공고 N개 보기' 한 줄(12-01)
      final within30 = farther.where((j) => dist(j) <= 30).toList();
      final shown = (within30.isEmpty ? farther : within30).take(5).toList();
      setState(() {
        _fartherJobs = shown;
        _nationwideCount = farther.length > shown.length ? nearIds.length + farther.length : 0;
        _recentNearbyCount = recent;
      });
    } catch (e) {
      debugPrint('조금 먼 공고 로드 실패 (무시): $e');
    }
  }

  void _loadMoreItems() {
    // 스크롤 리스너는 매 프레임 돈다. 가드가 없으면 하단 200px 안에 들어간
    // 순간부터 초당 수십 번 호출돼 홈 전체가 그만큼 리빌드되고,
    // _itemsToShow 도 10이 아니라 수백씩 뛴다. 한 프레임에 한 번만 허용한다.
    if (_loadingMore) return;
    if (_itemsToShow < filteredJobs.length) {
      _loadingMore = true;
      setState(() {
        _itemsToShow += 10;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadingMore = false);
    }
  }

  /// 검색·조건·정렬 전 목록: 노출 중 + (내 주변이면) 반경 안.
  /// 시트의 '공고 N개 보기'와 0건 안내도 이 목록에서 센다.
  List<Job> _baseJobs() {
    final nowUtc = DateTime.now().toUtc();
    List<Job> tempJobs = List.from(allJobs);
    tempJobs =
        tempJobs.where((job) {
          final publishAt = job.publishAt ?? job.createdAt ?? nowUtc;
          final isFuture = publishAt.isAfter(nowUtc);
          final notExpired =
              (job.expiresAt == null) || job.expiresAt!.isAfter(nowUtc);
          return !isFuture && notExpired;
        }).toList();

    if (_isNearScope && currentLatitude != 0.0 && currentLongitude != 0.0) {
      tempJobs =
          tempJobs
              .where(_withinSelectedDistance)
              .toList();
    }

    return tempJobs;
  }

  /// 추천순에서 같은 회사 공고가 연달아 붙지 않게, 바로 뒤의 다른 회사 공고를 한 칸 당긴다.
  /// 상단 고정 공고는 순서를 건드리지 않는다. 회사가 하나뿐인 구간은 그대로.
  /// ponytail: 한 번 훑는 탐욕 방식(O(n²) 최악) — 목록이 50개라 충분, 수백 개면 회사별 라운드로빈으로
  static void _spreadSameCompany(List<Job> jobs) {
    String key(Job j) =>
        (j.company ?? '').trim().isEmpty ? 'c${j.clientId}' : j.company!.trim();
    final now = DateTime.now().toUtc();
    bool pinned(Job j) => j.pinnedUntil != null && j.pinnedUntil!.isAfter(now);
    for (var i = 1; i < jobs.length; i++) {
      if (pinned(jobs[i]) || key(jobs[i]) != key(jobs[i - 1])) continue;
      final k = jobs.indexWhere(
        (j) => !pinned(j) && key(j) != key(jobs[i - 1]),
        i + 1,
      );
      if (k == -1) break;
      jobs.insert(i, jobs.removeAt(k));
    }
  }

  /// 조건에 맞는 공고를 지금 정렬대로. 홈 목록과 검색 시트 미리보기가 같이 쓴다
  List<Job> _resultsFor(HomeFilter filter) {
    final nowUtc = DateTime.now().toUtc();

    bool isPinned(Job j) =>
        j.pinnedUntil != null && j.pinnedUntil!.isAfter(nowUtc);

    // 급여 정렬용 시급 환산.
    // 예전엔 문자열의 숫자만 비교해서 월급 390만원이 시급 11,000원보다
    // 항상 위로 왔다 — 급여순 정렬이 사실상 '월급 공고 먼저'였다.
    int hourlyPayValue(Job j) {
      final n = int.tryParse(j.pay.replaceAll(_reNonDigit, '')) ?? 0;
      if (n <= 0) return 0;
      switch (j.payType) {
        case '일급':
          return n ~/ 8; // 1일 8시간
        case '주급':
          return n ~/ 40; // 주 5일 x 8시간
        case '월급':
          return n ~/ 209; // 법정 월 소정근로시간
        default:
          return n; // 시급
      }
    }

    final List<Job> tempJobs = _baseJobs().where(filter.matches).toList();

    int cmpPinned(Job a, Job b) {
      // 상단 노출은 상품명이 아니라 실제 pinned_until 만 따른다.
      // 긴급호출도 3일이 지나면 일반 정렬로 돌아가야 한다.
      final ap = isPinned(a), bp = isPinned(b);
      if (ap != bp) return bp ? 1 : -1;
      if (ap && bp) return b.pinnedUntil!.compareTo(a.pinnedUntil!);
      return 0;
    }

    switch (sortType) {
      case '추천순':
        // 점수 = 거리(km) + 게시 후 경과일 × 2. 1.5km·3일 = 7.5, 27km·오늘 = 27
        double score(Job j) {
          final d =
              j.distanceKmFrom(currentLatitude, currentLongitude) ??
              selectedDistance;
          final at = j.publishAt ?? j.createdAt ?? nowUtc;
          final boost = matchesDesiredWork(j.desiredCategoryText, _desiredWorks) ? kDesiredBoostKm : 0.0;
          return d + nowUtc.difference(at).inHours / 12 - boost;
        }
        tempJobs.sort((a, b) {
          final c = cmpPinned(a, b);
          if (c != 0) return c;
          return score(a).compareTo(score(b));
        });
        _spreadSameCompany(tempJobs);
        break;
      case '거리순':
        // 좌표 없는 공고는 거리를 알 수 없으므로 항상 뒤로
        double distOf(Job j) =>
            j.distanceKmFrom(currentLatitude, currentLongitude) ??
            double.infinity;
        tempJobs.sort((a, b) {
          final c = cmpPinned(a, b);
          if (c != 0) return c;
          return distOf(a).compareTo(distOf(b));
        });
        break;
      case '급여 높은 순':
        tempJobs.sort((a, b) {
          final c = cmpPinned(a, b);
          if (c != 0) return c;
          return hourlyPayValue(b).compareTo(hourlyPayValue(a));
        });
        break;
      case '최신순':
      default:
        tempJobs.sort((a, b) {
          final c = cmpPinned(a, b);
          if (c != 0) return c;
          final aDate =
              a.publishAt ??
              a.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          final bDate =
              b.publishAt ??
              b.createdAt ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          return bDate.compareTo(aDate);
        });
    }

    return tempJobs;
  }

  void _applyFilters() {
    final jobs = _resultsFor(_filter);
    setState(() {
      filteredJobs = jobs;
      _itemsToShow = 10;
    });
  }

  /// 필터 시트에서 건 조건을 하나씩. ✕로 그 조건만 푼다.
  /// (검색어·근무일·당일지급은 바로 위 검색창과 칩에 켜진 상태로 보여 여기 넣지 않는다)
  List<Widget> get _activeFilterChips => [
    for (final t in _filter.pay)
      HomeFilterTag(t, onRemove: () => _setFilter(_filter.copyWith(pay: {..._filter.pay}..remove(t)))),
    for (final c in _filter.category)
      HomeFilterTag(c, onRemove: () => _setFilter(_filter.copyWith(category: {..._filter.category}..remove(c)))),
    if (_filter.minWage > 0)
      HomeFilterTag(wageLabel(_filter.minWage), onRemove: () => _setFilter(_filter.copyWith(minWage: 0))),
  ];

  /// 필터 시트. 고르는 동안 아래 버튼이 '공고 N개 보기'로 결과를 미리 보여준다.
  /// 닫으면(✕·바깥 탭) 적용 전 상태 그대로, 시트 안 '초기화'는 이 시트의 조건만 비운다.
  void _openFilterSheet() {
    final base = _baseJobs();
    var draft = _filter;
    final waysKey = GlobalKey();

    // 선택지는 지금 목록에 실제 있는 값만 (없는 업종을 고르면 늘 0개였다)
    const payOrder = ['시급', '일급', '주급', '월급'];
    final payOptions =
        payOrder.where((t) => _filter.pay.contains(t) || base.any((j) => j.payType == t)).toList();
    final catCount = <String, int>{};
    for (final j in base) {
      for (final c in j.categoryTerms) {
        catCount[c] = (catCount[c] ?? 0) + 1;
      }
    }
    var expandedRoles = false;
    final catOptions =
        (catCount.keys.toList()
              ..sort((a, b) => catCount[b]!.compareTo(catCount[a]!)))
            .take(16)
            .toList();
    // 이미 골라둔 업종이 상위 16개 밖이면 같이 보여준다
    for (final c in _filter.category) {
      if (!catOptions.contains(c)) catOptions.add(c);
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final n = draft.count(base);
          final ways = n == 0 ? waysOut(base, draft) : const <WayOut>[];
          void apply(HomeFilter f) {
            Navigator.pop(ctx);
            _setFilter(f);
          }

          // 고른 칩 = 파랑 채움, 안 고른 칩 = 회색 면·숫자 옅게(DESIGN '작은 칩은 파랑 채움', 시안 #719)
          // [next]는 이 칩을 눌렀을 때의 조건, [count]는 이 값 하나만 골랐을 때의 공고 수
          Widget option(String label, bool on, HomeFilter next, int count) => Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? AppColors.primaryDark : AppColors.bgMuted,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => setS(() => draft = next),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          style: AppTextStyles.body2.copyWith(
                            fontSize: AppFontSize.button,
                            color: on ? Colors.white : AppColors.textPrimary,
                            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$count',
                        style: AppTextStyles.body2.copyWith(
                          color: on ? Colors.white.withValues(alpha: 0.8) : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          Set<String> flip(Set<String> set, String v) =>
              set.contains(v) ? ({...set}..remove(v)) : {...set, v};
          Widget section(String title, List<Widget> options, {String? hint}) => Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildFilterSectionTitle(title),
                    if (hint != null) Text(hint, style: AppTextStyles.body2),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: options),
              ],
            ),
          );

          return AppSheetFrame(
            title: '필터',
            bodyPadding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                section('업종', hint: '여러 개 선택 가능', [
                  for (final c in expandedRoles ? catCount.keys.followedBy(draft.category).toSet() : catOptions)
                    option(c, draft.category.contains(c), draft.copyWith(category: flip(draft.category, c)),
                        draft.copyWith(category: {c}).count(base)),
                  if (!expandedRoles && catCount.keys.any((c) => !catOptions.contains(c)))
                    TextButton(onPressed: () => setS(() => expandedRoles = true), child: const Text('세부 직종 더 보기')),
                ]),
                section('급여 유형', [
                  for (final t in payOptions)
                    option(t, draft.pay.contains(t), draft.copyWith(pay: flip(draft.pay, t)),
                        draft.copyWith(pay: {t}).count(base)),
                ]),
                section('최소 시급', hint: '시급 공고만 나와요', [
                  for (final w in {0, 12000, 13000, 14000, 15000, draft.minWage})
                    option(w == 0 ? '제한 없음' : wageLabel(w).substring(3), draft.minWage == w,
                        draft.copyWith(minWage: w), draft.copyWith(minWage: w).count(base)),
                ]),
                section('지급 시점', [
                  option('당일지급만 보기', draft.sameDay, draft.copyWith(sameDay: !draft.sameDay),
                      draft.copyWith(sameDay: true).count(base)),
                ]),
                if (ways.isNotEmpty) HomeWaysOut(key: waysKey, ways, onPick: apply),
              ],
            ),
            bottom: AppSheetFrame.actions(
              cancelLabel: '초기화',
              onCancel: () => setS(
                () => draft = draft.without(const [
                  FilterPart.category, FilterPart.pay, FilterPart.wage, FilterPart.sameDay,
                ]),
              ),
              confirmLabel: n > 0
                  ? '공고 $n개 보기'
                  : ways.isEmpty
                  ? '조건에 맞는 공고가 없어요'
                  : '풀 수 있는 조건 보기',
              onConfirm: n > 0
                  ? () => apply(draft)
                  : ways.isEmpty
                  ? null
                  : () => Scrollable.ensureVisible(waysKey.currentContext!, duration: AppMotion.base, alignment: 1),
            ),
          );
        },
      ),
    );
  }

  // 누를 수 없는 제목 옆 파란 점은 뺐다(파랑은 누르는 것·고른 것에만)
  Widget _buildFilterSectionTitle(String title) {
    return Text(title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700));
  }

  String _trimProvince(String raw) {
    if (raw.isEmpty) return raw;
    final parts = raw.split(_reWhitespace).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return raw;
    if (parts.first.endsWith('도')) parts.removeAt(0);
    if (parts.isEmpty) return raw;
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.bgPage,
        // 한 줄 앱바. 예전 88px 파란 그라데이션은 첫 화면 공고를 하나 밀어냈다.
        appBar: AppBar(
          backgroundColor: AppColors.bgCard,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          // 목록이 앱바 밑으로 들어가면 옅은 그림자 — 맨 위에선 평평, 스크롤하면 앱바가 떠 보인다
          scrolledUnderElevation: 2,
          shadowColor: const Color(0x1A000000),
          toolbarHeight: 52,
          titleSpacing: 20,
          // 급구처럼 제목 자리에 지금 보는 범위. 탭하면 범위 선택 시트
          title: _buildScopeTitle(),
          // 12-21 대표 승인(마케팅): 둘러보는 사람 61명 중 가입 0명 — 맨 위에 늘 보이는 가입 띠
          bottom: _isGuest && _guestChecked ? _guestSignupBar() : null,
          actions: [
            IconButton(
              tooltip: '최근 본 공고',
              onPressed:
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RecentJobsScreen()),
                  ),
              icon: const Icon(
                Icons.history_rounded,
                color: AppColors.textPrimary,
              ),
            ),
            if (!_isGuest)
              IconButton(
                tooltip: '알림',
                onPressed:
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationInboxScreen(),
                      ),
                    ),
                icon: const Icon(
                  Icons.notifications_none_rounded,
                  color: AppColors.textPrimary,
                ),
              ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            color: AppColors.primaryDark,
            onRefresh: () async {
              await _init();
              await _loadJobs();
            },
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: Container(
                    color: AppColors.bgCard,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: _buildTopControlRow(),
                  ),
                ),
                // 공고 위에는 '사장님이 먼저 연락했어요' 같은 내 일 안내만 둔다.
                // 알림 꺼짐·성별 안내·배너·파트너 광고는 목록 3번째 공고 뒤 한 칸으로 (첫 공고를 위로)
                // 아리(#419): 사장님이 넣은 근무 — 갈게요·출근·퇴근. 없으면 안 보인다
                if (!_isGuest) const SliverToBoxAdapter(child: AriWorkerLine()),
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
                  sliver: SliverToBoxAdapter(child: HomeNudges()),
                ),
                // ── 적용 중인 필터 ───────────────────────────────────
                // 필터를 걸어둔 걸 잊으면 "공고가 없다"로 오해한다.
                // 화면에 보이고, 여기서 바로 뗄 수 있어야 한다.
                if (_activeFilterChips.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.zero,
                    sliver: SliverToBoxAdapter(
                      child: Container(
                        color: AppColors.bgCard,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Wrap(spacing: 6, children: _activeFilterChips),
                      ),
                    ),
                  ),
                // 가까운 3건을 따로 떼지 않고 한 목록으로 — 정렬·희망 업종 가점이 첫 공고부터 먹는다(12-28 시안)
                if (!isLoading && (filteredJobs.isNotEmpty || (_hasConditions && !(_loadFailed && allJobs.isEmpty)))) ...[
                  SliverToBoxAdapter(
                    child: _listHeader(_listTitle, count: '${filteredJobs.length}', trailing: sortType, sort: true),
                  ),
                  if (!_hasConditions && _isNearScope && _widenNote != null) SliverToBoxAdapter(child: _widenNote!),
                ],
                if (isLoading)
                  _buildSkeletonList()
                else if (_loadFailed && allJobs.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppEmptyState(
                      icon: Icons.wifi_off_rounded,
                      title: '공고를 불러오지 못했어요',
                      message: '인터넷 연결을 확인하고 다시 불러와 주세요.',
                      actionLabel: '다시 불러오기',
                      onAction: () async {
                        setState(() => isLoading = true);
                        await _loadJobs();
                        if (mounted) setState(() => isLoading = false);
                      },
                    ),
                  )
                else if (filteredJobs.isEmpty && _nearEmptyCase)
                  // 첫 홈은 '공고가 없어요' 대신 아래 '가장 가까운 공고 Nkm'부터
                  SliverToBoxAdapter(
                    child: _firstHomeNearby && _fartherJobs.isNotEmpty ? const SizedBox.shrink() : _buildNearEmpty(),
                  )
                else if (filteredJobs.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _buildEmptyJobsView(),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.zero,
                    sliver: Builder(
                      builder: (_) {
                        final listJobs = filteredJobs;
                        final visibleCount =
                            (_itemsToShow < listJobs.length)
                                ? _itemsToShow
                                : listJobs.length;
                        final slotAt = visibleCount < 3 ? visibleCount : 3;
                        // 3번째 뒤엔 한 칸(광고 우선), 나머지 안내는 8번째 뒤로. 공고가 3개 이하면 한 칸에 같이
                        final hasB = visibleCount > 3;
                        final slotB = visibleCount < 8 ? visibleCount : 8;
                        return SliverList.builder(
                          itemCount: visibleCount + (hasB ? 2 : 1),
                          itemBuilder: (context, index) {
                            if (index == slotAt) {
                              return _buildFeedSlot(first: true, second: !hasB);
                            }
                            if (hasB && index == slotB + 1) {
                              return _buildFeedSlot(first: false, second: true);
                            }
                            final jobIdx = index -
                                (index > slotAt ? 1 : 0) -
                                (hasB && index > slotB + 1 ? 1 : 0);
                            // 처음 그려질 때 위에서부터 차례로 떠오른다 (같은 공고는 다시 재생 안 함)
                            return AppFadeSlideIn(
                              key: ValueKey('job_${listJobs[jobIdx].id}'),
                              index: jobIdx,
                              child: _buildJobCard(
                                listJobs[jobIdx],
                                // 바로 뒤에 광고 자리가 오거나 목록 끝이면 구분선 없음
                                last:
                                    jobIdx == visibleCount - 1 ||
                                    jobIdx == slotAt - 1 ||
                                    (hasB && jobIdx == slotB - 1),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                if (!isLoading && _hasConditions && filteredJobs.isNotEmpty)
                  SliverToBoxAdapter(child: _buildClearAll()),
                // 이미지 배너는 내 주변 공고 다음 (시안대로 내림, 대표 11-02 — 10-19엔 목록 맨 위). 배너 없으면 스스로 숨는다
                // 주변 공고가 3건 이하면 파트너 광고 칸이 목록 끝에 붙어 배너와 광고 둘이 연달아 섰다(S22 11-15)
                // → 그때는 배너를 아래 '조금 먼 공고' 뒤로 내린다. 노출 수는 그대로
                if (!isLoading && filteredJobs.length > 3)
                  SliverToBoxAdapter(
                    child: Container(
                      color: AppColors.bgCard,
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildBannerSlot(),
                    ),
                  ),
                if (_showFarther)
                  SliverToBoxAdapter(child: _buildFartherSection(withBanner: filteredJobs.length <= 3))
                else if (!isLoading &&
                    filteredJobs.isNotEmpty &&
                    filteredJobs.length < 8 &&
                    !_hasConditions &&
                    _scope != 'nationwide')
                  SliverToBoxAdapter(child: _buildFewJobsFooter()),
                // 조금 먼 공고가 있으면 배너는 그 목록 가운데(2번째 뒤)에 들어간다 — 맨 아래는 거의 안 보였다(대표 11-15)
                if (!isLoading &&
                    filteredJobs.length <= 3 &&
                    !_showFarther)
                  SliverToBoxAdapter(
                    child: Container(
                      color: AppColors.bgCard,
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildBannerSlot(),
                    ),
                  ),
                // 공고가 없어 목록 가운데 칸이 안 그려질 때도 켜고 끌 수 있게
                if (!isLoading && filteredJobs.isEmpty) SliverToBoxAdapter(child: _buildAvailability()),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 파트너 채용공고 카드 (제휴 광고). 일반 공고 카드와 헷갈리지 않게
  /// '광고' 표기 + 파란 테두리로 구분한다.
  /// 공고형 광고 한 줄. 원더(wonder_lotte)만 앱 안 상세 화면, 나머지는 광고주 링크로
  Widget _buildPartnerRecruitCard(AdBanner ad) {
    const wonder = PartnerRecruitPost.wonderLotte;
    final isWonder = ad.partnerCode == wonder.partnerCode;
    final title = ad.title ?? (isWonder ? wonder.title : ad.partnerCode);
    final subtitle =
        ad.subtitle ??
        (isWonder && wonder.benefits.items.isNotEmpty
            ? '재택근무 · ${wonder.benefits.items.first.title}'
            : null);
    // 배너와 같은 3단 집계: 노출(50% 이상 보였을 때) → 카드 탭 → 지원하기
    return VisibilityDetector(
      key: Key('partner_card_${ad.partnerCode}'),
      onVisibilityChanged: (info) {
        if (info.visibleFraction < 0.5) return;
        AdBannerService.instance.logPartnerImpression(
          ad.partnerCode,
          placement: 'app_home_worker',
        );
      },
      child: GestureDetector(
        onTap: () {
          AdBannerService.instance.logPartnerClick(
            ad.partnerCode,
            placement: 'app_home_worker',
          );
          if (ad.partnerCode.startsWith('client_ad_')) {
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => StandardRecruitDetailScreen(bannerId: ad.id)));
          } else if (isWonder) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder:
                    (_) => const PartnerRecruitDetailScreen(
                      post: wonder,
                      placement: 'app_home_worker',
                    ),
              ),
            );
          } else if (Uri.tryParse(ad.targetUrl) case final uri?
              when uri.hasScheme) {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
        // 일반 공고 줄과 같은 모양 + '광고' 표기 (급구식). 파란 테두리 카드는 시선을 뺏었다
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
          decoration: const BoxDecoration(
            color: AppColors.bgCard,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('파트너 채용 · 광고', style: AppTextStyles.jobMeta),
                        const Spacer(),
                        // 닫기 — 7일간 숨김. 16px 회색 X는 안 보이고 누르기도 어려웠다(2026-10 대표)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _dismissPartnerCard,
                          child: Padding(
                            // 보이는 알약보다 터치 영역을 넓게
                            padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(9, 4, 6, 4),
                              decoration: BoxDecoration(
                                color: AppColors.bgMuted,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.full,
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '닫기',
                                    style: TextStyle(
                                      fontSize: AppFontSize.meta,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  SizedBox(width: 2),
                                  Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: AppColors.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFontSize.body1,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    // 요약(업종·경력·근무지)은 상세화면에 있다. 카드엔 누를 이유 한 줄만.
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.jobMeta.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 성별 안내 — 알림 꺼짐 띠와 같은 회색 띠 (주황은 '시간 급함' 신호라 쓰지 않는다)
  Widget _buildGenderHintCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
      color: AppColors.bgMuted,
      child: Row(
        children: [
          const Icon(
            Icons.info_outline,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '프로필에서 성별을 설정하면 더 잘 맞는 공고를 추천해 드려요',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          GestureDetector(
            onTap: _dismissGenderHint,
            child: const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(
                Icons.close,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 로딩 자리표시 — JobListTile 과 같은 모양(풀폭 흰 줄 + 구분선, 급여 → 제목 → 메타).
  Widget _buildSkeletonList() {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (_, __) => AnimatedBuilder(
          animation: _shimmerCtrl,
          builder: (_, __) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              decoration: const BoxDecoration(
                color: AppColors.bgCard,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              // 공고 줄과 같은 뼈대: 왼쪽 글 4줄 + 오른쪽 그림 칸·버튼
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _shimmerBox(120, 12),
                        const SizedBox(height: 10),
                        _shimmerBox(double.infinity, 16),
                        const SizedBox(height: 8),
                        _shimmerBox(150, 12),
                        const SizedBox(height: 8),
                        _shimmerBox(100, 20),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    children: [
                      _shimmerBox(80, 56, radius: AppRadius.md),
                      const SizedBox(height: 6),
                      _shimmerBox(80, 36, radius: AppRadius.sm),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
        childCount: 6,
      ),
    );
  }

  Widget _shimmerBox(double width, double height, {double radius = 6}) {
    // 흐르는 shimmer 그라디언트
    final shimmerValue = _shimmerCtrl.value * 1.6 - 0.3; // 화면 밖에서 들어와 밖으로 나간다
    return Container(
      width: width == double.infinity ? null : width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          // 가운데 빛줄기: 예전엔 bgPage(=bgMuted 같은 색)라 흐름이 안 보였다
          colors: const [
            AppColors.bgMuted,
            AppColors.bgCard,
            AppColors.bgMuted,
          ],
          stops: [
            (shimmerValue - 0.3).clamp(0.0, 1.0),
            shimmerValue.clamp(0.0, 1.0),
            (shimmerValue + 0.3).clamp(0.0, 1.0),
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
    );
  }

  /// 빈 화면에서 유일하게 재방문 이유를 만드는 액션.
  /// 새 테이블 없이 기존 notification_settings(match_alert·push_consent)를 켠다.
  bool? _jobAlertsOn; // null = 아직 모름(버튼 숨김). 저장된 알림 설정을 읽어 정한다

  bool _serverAlertsOn = false; // 마지막으로 읽은 서버 설정(앱으로 돌아올 때 OS 권한만 다시 본다)

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _jobAlertsOn != null) _loadJobAlertsState(refetch: false);
  }

  Future<void> _loadJobAlertsState({bool refetch = true}) async {
    if (refetch) {
      final st = await NotificationService.fetchSettings();
      _serverAlertsOn = st != null && st['match_alert'] == 1 && st['push_consent'] == 1;
    }
    // 서버 설정이 켜져 있어도 OS 알림 권한이 꺼져 있으면 '꺼짐' — 회색 버튼이 다시 켜는 길이다
    final on = _serverAlertsOn && await isPushAllowed();
    if (!mounted) return;
    setState(() => _jobAlertsOn = on); // 불러오기 실패도 꺼짐으로 본다
  }

  Future<void> _enableJobAlerts() async {
    ScreenAnalyticsService.instance.logEvent('worker_empty_alert_optin');
    final pushOk = await isPushAllowed() || await requestPushPermission(source: 'worker_empty_alert');
    final ok = await NotificationService.updateSettings({
      'matchAlert': true,
      'pushConsent': true,
    });
    if (!mounted) return;
    if (ok) _serverAlertsOn = true;
    if (ok && pushOk) setState(() => _jobAlertsOn = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !ok
              ? '알림 설정에 실패했어요. 잠시 후 다시 시도해주세요.'
              : pushOk
              ? '새 공고가 올라오면 알려드릴게요.'
              : '휴대폰 설정에서 알림을 켜 주세요.',
        ),
      ),
    );
  }

  Widget _buildClearAll() => Container(
    color: AppColors.bgCard,
    alignment: Alignment.center,
    child: AppTextLink('검색·조건 모두 지우기', gray: true, onPressed: () => _setFilter(const HomeFilter())),
  );

  /// 조건에 맞는 공고가 없을 때: 가장 적게 풀어 공고가 나오는 조합을 개수와 함께. 마음대로 풀지는 않는다.
  Widget _buildNoMatchView(List<Job> base) {
    final ways = waysOut(base, _filter);
    final widenTo = _nextWidenKm();
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: Iljui(size: 84, mood: IljuiMood.sad)),
          const SizedBox(height: 12),
          const Text('조건에 맞는 공고가 없어요', textAlign: TextAlign.center, style: AppTextStyles.h3),
          const SizedBox(height: 6),
          if (ways.isEmpty || ways.first.parts > 1) ...[
            Text(_filter.parts.map(_filter.partLabel).join(' · '), textAlign: TextAlign.center, style: AppTextStyles.body2),
            const SizedBox(height: 4),
          ],
          if (ways.isNotEmpty) HomeWaysOut(ways, onPick: _setFilter),
          if (_scope != 'nationwide')
            Center(
              child: AppTextLink(
                widenTo == null ? '전국에서 같은 조건으로 찾기' : '반경 ${widenTo.toStringAsFixed(0)}km로 넓혀 찾기',
                onPressed: () => _widenFromEmpty(widenTo, cause: 'no_match'),
              ),
            ),
          Center(child: _buildClearAll()),
        ],
      ),
    );
  }

  Widget _buildEmptyJobsView() {
    // 조건 때문에 비었으면 원인을 보여주고 바로 풀 수 있게 (조건 없이도 비었으면 아래 기존 처리)
    final base = _baseJobs();
    if (_hasConditions && (base.isNotEmpty || _filter.query.trim().isNotEmpty)) {
      return _buildNoMatchView(base);
    }

    // 위치 권한이 없으면 좌표가 0으로 떨어진다. 권한이 멀쩡한 사람에게
    // "위치 권한 설정" 버튼을 계속 보여주고 있었다 — 원인이 아닌 경우가 대부분이다.
    final noLocation = currentLatitude == 0.0 && currentLongitude == 0.0;

    // 30일간 283명에게 5,090회(인당 18회) 노출됐다.
    // build 중이므로 프레임 이후에 보낸다.
    _logEmptyOnce('no_nearby_jobs', noLocation);

    final regionName = [
      _regionSido,
      _regionSigungu,
    ].whereType<String>().join(' ');
    // 빈 화면에서 할 일은 하나 (급구식). 원인에 따라 그 하나를 고른다
    // 내 주변이면 반경 5→10→30, 30km면(또는 지역 보기) 전국
    final double? widenTo = _nextWidenKm();
    final (String title, String message, String action, VoidCallback onAction) =
        noLocation && _isNearScope
            ? (
              '위치를 알 수 없어요',
              '위치 권한을 켜면 내 주변 공고를 보여드려요.',
              '위치 권한 설정',
              () => Geolocator.openAppSettings(),
            )
            : _scope != 'nationwide'
            ? (
              _scope == 'region' && regionName.isNotEmpty
                  ? '$regionName엔 아직 공고가 없어요'
                  : '이 근처엔 아직 공고가 없어요',
              widenTo == null ? '전국 공고에서 찾아보세요.' : '반경을 넓혀 찾아보세요.',
              widenTo == null ? '전국 공고 보기' : '반경 ${widenTo.toStringAsFixed(0)}km로 넓혀 보기',
              () => _widenFromEmpty(widenTo),
            )
            : (
              '지금 올라온 공고가 없어요',
              '새 공고가 올라오면 알려드릴게요.',
              '새 공고·혜택 알림 받기',
              _enableJobAlerts,
            );
    final empty = AppEmptyState(
      icon: Icons.work_outline_rounded,
      title: title,
      message: message,
      // 전국 빈 화면의 파란 버튼은 알림 켜기 — 이미 켜져 있으면(또는 아직 모르면·비회원이면) 없앤다
      actionLabel: _scope == 'nationwide' && (_isGuest || _jobAlertsOn != false) ? null : action,
      onAction: onAction,
    );
    if (_isGuest || _jobAlertsOn != false || (noLocation && _isNearScope) || _scope == 'nationwide') return empty;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        empty,
        _buildEmptyAlertButton(),
        const SizedBox(height: 24),
      ],
    );
  }

  /// 빈 화면 회색 두 번째 버튼. 13번 작업에서 선호 시트로 바뀐다
  Widget _buildEmptyAlertButton() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32),
    child: AppGrayButton(label: '새 공고·혜택 알림 받기', onPressed: _enableJobAlerts),
  );

  /// 5→10→30→전국(null)
  double? _nextWidenKm() => _isNearScope && selectedDistance < 30 ? (selectedDistance < 10 ? 10 : 30) : null;

  void _widenFromEmpty(double? to, {String cause = 'no_nearby_jobs'}) {
    ScreenAnalyticsService.instance.logEvent(
      'empty_widen_tap',
      params: {'cause': cause, 'from_km': selectedDistance, 'to': to == null ? 'nationwide' : to.toInt()},
    );
    if (to == null) {
      _setScope('nationwide');
      return;
    }
    setState(() {
      _firstHomeNearby = false;
      selectedDistance = to;
    });
    _loadJobs();
  }

  Future<void> _openSearchSheet() async {
    final r = await showModalBottomSheet<HomeSearchResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => HomeSearchSheet(
        filter: _filter,
        jobs: _baseJobs(),
        resultsOf: _resultsFor,
        kmOf: _kmText,
        imageOf: _imageOf,
      ),
    );
    if (r == null || !mounted) return;
    if (r.ai != null) return _showAiSearchSheet(r.ai!);
    _setFilter(r.filter);
    if (r.pickDay) return _openWorkDaySheet();
    if (r.job != null) await _openJobDetail(r.job!);
  }

  /// 늘 보이는 검색창. 누르면 결과를 미리 보며 찾는 시트가 열린다
  Widget _buildSearchBox() {
    final q = _filter.query.trim();
    return Material(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: _openSearchSheet,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(Icons.search_rounded, size: 22, color: q.isEmpty ? AppColors.textSecondary : AppColors.textPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          q.isEmpty ? '지역, 업종, 업체명 검색' : q,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body1.copyWith(
                            color: q.isEmpty ? AppColors.textSecondary : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (q.isNotEmpty)
            IconButton(
              tooltip: '검색어 지우기',
              onPressed: () => _setFilter(_filter.copyWith(query: '')),
              icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }

  // AI 자연어 검색 바텀시트
  void _showAiSearchSheet([String initial = '']) {
    final ctrl = TextEditingController(text: initial);
    bool searching = false;
    List<Job> results = [];
    String? errorMsg;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setS) => Padding(
                  // 키보드가 올라오면 시트가 그 위로 — 결과 목록이 가려지지 않게
                  padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
                  child: DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: 0.85,
                  maxChildSize: 0.85,
                  minChildSize: 0.5,
                  builder:
                      (_, scrollCtrl) => Column(
                          children: [
                            const AppSheetHandle(),
                            const AppSheetHeader('AI 자연어 검색'),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '말하듯이 검색하세요',
                                    style: AppTextStyles.body2,
                                  ),
                                  const SizedBox(height: 12),
                                  // 예시 태그
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children:
                                        [
                                              '내일 강남 오전 알바',
                                              '주말 시급 15000원 이상',
                                              '50대도 할 수 있는 장기',
                                              '오늘 당일치기 물류',
                                            ]
                                            .map(
                                              (ex) => GestureDetector(
                                                onTap: () {
                                                  ctrl.text = ex;
                                                },
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 7,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.bgMuted,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadius.full,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    ex,
                                                    style: AppTextStyles.body2.copyWith(
                                                      color: AppColors.textPrimary,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                  ),
                                  const SizedBox(height: 10),
                                  // 입력창
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: ctrl,
                                          autofocus: true,
                                          decoration: InputDecoration(
                                            hintText: '예) 내일 오전 강남 카페 알바',
                                            hintStyle: const TextStyle(
                                              fontSize: AppFontSize.button,
                                              color: AppColors.textTertiary,
                                            ),
                                          ),
                                          style: const TextStyle(fontSize: AppFontSize.button),
                                          onSubmitted: (_) async {
                                            if (ctrl.text.trim().isEmpty ||
                                                searching) {
                                              return;
                                            }
                                            if (!await ensureAiConsent(context)) return; // 외부 AI 동의(12-08)
                                            setS(() {
                                              searching = true;
                                              errorMsg = null;
                                            });
                                            try {
                                              final r =
                                                  await AiLaborService.naturalSearch(
                                                    query: ctrl.text.trim(),
                                                    lat:
                                                        currentLatitude != 0
                                                            ? currentLatitude
                                                            : null,
                                                    lng:
                                                        currentLongitude != 0
                                                            ? currentLongitude
                                                            : null,
                                                  );
                                              setS(() {
                                                results = r.jobs;
                                                searching = false;
                                              });
                                            } catch (e) {
                                              setS(() {
                                                errorMsg = e.toString();
                                                searching = false;
                                              });
                                            }
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 76,
                                        child: AppPrimaryButton(
                                        loading: searching,
                                        onPressed:
                                            searching
                                                ? null
                                                : () async {
                                                  if (ctrl.text
                                                      .trim()
                                                      .isEmpty) {
                                                    return;
                                                  }
                                                  if (!await ensureAiConsent(context)) return; // 외부 AI 동의(12-08)
                                                  setS(() {
                                                    searching = true;
                                                    errorMsg = null;
                                                  });
                                                  try {
                                                    final r = await AiLaborService.naturalSearch(
                                                      query: ctrl.text.trim(),
                                                      lat:
                                                          currentLatitude != 0
                                                              ? currentLatitude
                                                              : null,
                                                      lng:
                                                          currentLongitude != 0
                                                              ? currentLongitude
                                                              : null,
                                                    );
                                                    setS(() {
                                                      results = r.jobs;
                                                      searching = false;
                                                    });
                                                  } catch (e) {
                                                    setS(() {
                                                      errorMsg = e.toString();
                                                      searching = false;
                                                    });
                                                  }
                                                },
                                        label: '검색',
                                      ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 20),
                            // 결과
                            Expanded(
                              child:
                                  errorMsg != null
                                      ? Center(
                                        child: Text(
                                          errorMsg!,
                                          style: const TextStyle(
                                            color: AppColors.error,
                                          ),
                                        ),
                                      )
                                      : results.isEmpty
                                      ? const Center(
                                        child: Text(
                                          '위에서 자연어로 검색해보세요.',
                                          style: TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: AppFontSize.button,
                                          ),
                                        ),
                                      )
                                      : ListView.builder(
                                        controller: scrollCtrl,
                                        padding: EdgeInsets.zero,
                                        itemCount: results.length,
                                        itemBuilder: (_, i) {
                                          final job = results[i];
                                          return _buildJobCard(
                                            job,
                                          ); // 결과도 일반 공고와 같은 줄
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

  String _distanceHint(double km) {
    if (km <= 2.0) return '집 앞 거리 (도보 10분 내외)';
    if (km <= 5.0) return '동네 생활권 거리 (도보 30분 / 차로 10분)';
    if (km <= 10.0) return '퇴근 후도 무난한 거리 (차로 15~20분)';
    if (km <= 20.0) return '주말에도 다녀올 만한 거리 (차로 30분대)';
    return '원거리 이동이 필요한 범위 (차로 1시간 내외)';
  }

  Future<void> _setScope(String scope, {String? sido, String? sigungu}) async {
    setState(() {
      _firstHomeNearby = false;
      _scope = scope;
      if (scope == 'region') {
        _regionSido = sido;
        _regionSigungu = sigungu;
      }
      _itemsToShow = 10;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kScopeKey, scope);
      if (scope == 'region') {
        await prefs.setString(_kRegionSidoKey, sido ?? '');
        if (sigungu == null) {
          await prefs.remove(_kRegionSigunguKey);
        } else {
          await prefs.setString(_kRegionSigunguKey, sigungu);
        }
      }
    } catch (_) {}
    // 불러오는 중이면 _loadJobs 가 그냥 돌아가 버려 옛 보기가 남는다 — 끝날 때까지 잠깐 기다린다.
    for (var i = 0; i < 40 && _isLoadingJobs; i++) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
    }
    await _loadJobs();
  }

  Future<void> _openRegionPicker() async {
    List<Map<String, dynamic>> regions = [];
    try {
      final resp = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/job/regions'),
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        regions =
            ((d['regions'] as List?) ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
      }
    } catch (_) {}
    if (!mounted) return;
    if (regions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('지역 정보를 불러오지 못했어요. 잠시 후 다시 시도해주세요.')),
      );
      return;
    }

    String? pickedSido =
        regions.any((r) => r['sido'] == _regionSido)
            ? _regionSido
            : regions.first['sido'] as String?;
    String? pickedGu = pickedSido == _regionSido ? _regionSigungu : null;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, setSheet) {
              final current = regions.firstWhere(
                (r) => r['sido'] == pickedSido,
                orElse: () => regions.first,
              );
              final gus =
                  ((current['sigungu'] as List?) ?? const [])
                      .whereType<Map>()
                      .toList();
              return AppSheetFrame(
                title: '지역으로 보기',
                body: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '지금 공고가 있는 지역만 보여드려요.',
                        style: AppTextStyles.body2,
                      ),
                      const SizedBox(height: 14),
                      Text('시·도', style: AppTextStyles.captionBold),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final r in regions)
                            ChoiceChip(
                              label: Text('${r['sido']} ${r['count']}'),
                              selected: pickedSido == r['sido'],
                              onSelected:
                                  (_) => setSheet(() {
                                    pickedSido = r['sido'] as String?;
                                    pickedGu = null;
                                  }),
                            ),
                        ],
                      ),
                      if (gus.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text('시·군·구', style: AppTextStyles.captionBold),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('전체'),
                              selected: pickedGu == null,
                              onSelected:
                                  (_) => setSheet(() => pickedGu = null),
                            ),
                            for (final g in gus)
                              ChoiceChip(
                                label: Text('${g['name']} ${g['count']}'),
                                selected: pickedGu == g['name'],
                                onSelected:
                                    (_) => setSheet(
                                      () => pickedGu = g['name'] as String?,
                                    ),
                              ),
                          ],
                        ),
                      ],
                    ],
                ),
                bottom: AppPrimaryButton(
                  label: '이 지역 공고 보기',
                  onPressed: () {
                    Navigator.pop(ctx);
                    _setScope(
                      'region',
                      sido: pickedSido,
                      sigungu: pickedGu,
                    );
                  },
                ),
              );
            },
          ),
    );
  }

  Widget _buildDistanceSlider() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              '거리 설정',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppFontSize.body1),
            ),
            AppTextLink('접기', onPressed: () => setState(() => _distanceExpanded = false)),
            Text(
              '${selectedDistance.toStringAsFixed(0)}km',
              style: AppTextStyles.h3, // 정보 — 파랑은 슬라이더(누르는 것)만
            ),
          ],
        ),
        Slider(
          min: 1,
          max: 30,
          divisions: 29,
          value: selectedDistance,
          onChanged:
              (value) => setState(() {
                _firstHomeNearby = false;
                selectedDistance = value;
              }),
          onChangeEnd: (value) async {
            if (currentLatitude == 0.0 || currentLongitude == 0.0) {
              await _init();
            }
            await _loadJobs();
          },
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.bgMuted,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.place_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _distanceHint(selectedDistance),
                  style: const TextStyle(
                    fontSize: AppFontSize.body2,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _kmText(Job job) {
    final km = _distanceKmFromUser(job);
    return km == null ? null : '${km.toStringAsFixed(km < 10 ? 1 : 0)}km';
  }

  String? _imageOf(Job job) {
    final raw = job.imageUrls.isEmpty ? null : job.imageUrls.first;
    return raw == null || raw.startsWith('http') ? raw : '$baseUrl$raw';
  }

  Widget _buildJobCard(Job job, {bool far = false, bool last = false}) {
    final formattedPay = formatJobPay(job.pay, job.payType);
    final isNegotiablePay = isNegotiablePayType(job.payType);
    final jobIdInt = int.tryParse(job.id.toString());
    final isApplied = appliedJobIds.contains(jobIdInt);

    // 근무지가 여러 곳이면 '가장 가까운 곳'을 보여준다. 대표 주소를 쓰면
    // "수원 · 12km"처럼 주소와 거리가 서로 다른 지점을 가리킨다.
    final nearest =
        (currentLatitude == 0.0 || currentLongitude == 0.0)
            ? null
            : job.nearestFrom(currentLatitude, currentLongitude);
    final baseLocation = _trimProvince(nearest?.address ?? job.location);
    final extraCount = job.geoPoints.length - 1;

    final km = _kmText(job);
    // 레퍼런스(급구)처럼 '누가 뽑는지'를 먼저. 회사명 없으면 주소
    final company = (job.company ?? '').trim();
    final locationLine = [
      // 내 주변 목록은 거리가 곧 위치라 '업체명 · 0.8km' 한 줄로. 지역·전국 보기는 동네를 같이 적는다
      if (!(_isNearScope && company.isNotEmpty && km != null)) company.isNotEmpty ? areaOf(baseLocation) : baseLocation.split(RegExp(r'\s+')).take(3).join(' '),
      if (extraCount > 0) '외 $extraCount곳',
    ].where((e) => e.isNotEmpty).join(' ');

    final nowUtc = DateTime.now().toUtc();
    final bool isPremium =
        job.premiumUntil != null && job.premiumUntil!.isAfter(nowUtc);
    final bool isUrgent =
        (job.endDate != null &&
            !job.endDate!.isBefore(nowUtc) &&
            job.endDate!.difference(nowUtc).inDays <= 2) ||
        (job.expiresAt != null &&
            job.expiresAt!.difference(nowUtc).inHours < 24);

    // 뱃지 색은 두 갈래만 쓴다.
    //   주황 = 시간이 급함 (긴급·마감임박)
    //   초록 = 돈·신뢰 보증 (당일지급·안심기업)
    //   그 외(장기)는 중립 — 예전엔 5색이 한 화면에서 경쟁했다.
    // '신규'는 뺐다: 24시간 이내면 붙어서 거의 모든 공고에 달렸고,
    // 다 붙은 뱃지는 안 붙은 것과 같다.
    final List<Widget> opBadges = [];
    if (job.isUrgent) {
      opBadges.add(
        const JobSignalBadge(
          label: '긴급',
          signal: JobSignal.time,
          icon: Icons.bolt_rounded,
        ),
      );
    } else if (isUrgent) {
      opBadges.add(const JobSignalBadge(label: '마감임박', signal: JobSignal.time));
    }
    // 급여 형태(일급/주급/월급)는 가격 옆 칩으로만 표시 — 상단 뱃지 중복 제거
    if (job.isCertifiedCompany == true) {
      opBadges.add(
        const JobSignalBadge(label: '인증업체', signal: JobSignal.trust),
      );
    }
    // '장기'는 뺐다: 활성 공고 17개 중 12개(71%)에 붙어 구분이 안 된다 (Everyone-Has-It, 2026-10-19)

    final schedule = [
      jobScheduleText(job, DateTime.now()),
      // 시간 미입력 공고는 "~"만 노출되던 문제 — 값 있을 때만 표시
      if (job.workingHours.replaceAll('~', '').trim().isNotEmpty)
        job.workingHours.replaceAll(' ~ ', '~'), // 좁은 화면에서 '11:00 ~ / 18:00'로 갈라지지 않게
    ].join(' · ');
    final leaf = job.categoryTerms.where((term) =>
      job.desiredCategoryText.contains(term) && matchesDesiredWork(term, _desiredWorks)
    ).firstOrNull ?? leafCategory(job.category);

    return JobListTile(
      divider: !last,
      pay: formattedPay,
      payType: job.payType,
      negotiablePay: isNegotiablePay,
      title: job.title,
      schedule: schedule,
      company: company,
      location: locationLine,
      distance: km,
      sameDayPay: job.isSameDayPay,
      badges: opBadges,
      category: job.category,
      feed: true,
      // 가입 때 고른 일이라 추천순에서 조금 앞에 온 이유. 가점이 없는 급여순·거리순·먼 공고에는 안 적는다
      reason: sortType == '추천순' && !far && leaf.isNotEmpty && matchesDesiredWork(job.desiredCategoryText, _desiredWorks) ? '희망 업종 · $leaf' : null,
      // 업종·'첫 지원 가능' 칩은 뺐다 — 업종은 그림과 제목이 말해 주고, '첫 지원 가능'은 거의 모든 줄에 붙었다(12-28)
      imageUrl: _imageOf(job),
      isBookmarked: bookmarkedJobIds.contains(job.id.toString()),
      isApplied: isApplied,
      isPremium: isPremium,
      onTap: () => _openJobDetail(job),
      onBookmark: () => _toggleBookmark(job.id.toString()),
      onApply: () => _openJobDetail(job, autoApply: true),
    );
  }

  /// 앱바 제목: 지금 보는 범위 + ▾
  Widget _buildScopeTitle() {
    final label =
        _isNearScope
            ? (_myRegionLabel ?? '내 주변')
            : _scope == 'region' && (_regionSido ?? '').isNotEmpty
            ? [_regionSido, _regionSigungu].whereType<String>().join(' ')
            : '전국';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openScopeSheet,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // 예전 로고처럼 파랑 (대표 요청 — DESIGN.md '제목 파랑 금지'의 예외: 홈 앱바 한 곳)
              style: AppTextStyles.tabTitle,
            ),
          ),
          const SizedBox(width: 2),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppColors.primaryDark,
          ),
          if (_isNearScope && currentLatitude != 0.0) ...[
            const SizedBox(width: 4),
            Text('${selectedDistance.toStringAsFixed(0)}km', style: AppTextStyles.body2),
          ],
        ],
      ),
    );
  }

  /// 앱바 제목 탭 → '일하고 싶은 위치를 설정해주세요' (급구 레퍼런스).
  /// 주소 검색 · 현재 위치 · 주소 예시, 아래에 반경·지역·전국 보기.
  void _openScopeSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          // 2026-11-15: 자주 쓰는 범위(반경·지역·전국)가 입력 예시 3덩이 아래 맨 끝에 있었다 → 위로.
          // 주소 입력은 아래로, 예시는 한 줄로
          (ctx) => SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
                children: [
                  const AppSheetHandle(),
                  const AppSheetHeader('어디 공고를 볼까요?'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                  AppPrimaryButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _useCurrentLocation();
                    },
                    icon: Icons.my_location_rounded,
                    label: '현재 위치로 보기',
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '반경 ${selectedDistance.toStringAsFixed(0)}km',
                      style: AppTextStyles.body1,
                    ),
                    subtitle: Text(
                      _myRegionLabel == null
                          ? '내 주변 거리 조절'
                          : '$_myRegionLabel 기준',
                      style: AppTextStyles.caption,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(ctx);
                      if (!_isNearScope) _setScope('near');
                      setState(() => _distanceExpanded = true);
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('지역으로 보기', style: AppTextStyles.body1),
                    trailing:
                        _scope == 'region'
                            ? const Icon(
                              Icons.check_rounded,
                              color: AppColors.primaryDark,
                            )
                            : const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openRegionPicker();
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('전국 공고 보기', style: AppTextStyles.body1),
                    trailing:
                        _scope == 'nationwide'
                            ? const Icon(
                              Icons.check_rounded,
                              color: AppColors.primaryDark,
                            )
                            : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      _setScope('nationwide');
                    },
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 12),
                  Text('다른 동네로 찾기', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  // 누르면 주소 검색(카카오 우편번호) 화면
                  InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickWorkAddress();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: Text(
                        '도로명, 지번, 건물명',
                        style: AppTextStyles.body1.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('예: 반포동 742-16 · 센텀중앙로 97 · 반포자이아파트', style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  /// 주소 검색으로 일하고 싶은 위치를 정한다 → '내 주변'의 중심이 그 주소가 된다
  Future<void> _pickWorkAddress() async {
    final r = await Navigator.push<Kpostal>(
      context,
      MaterialPageRoute(builder: (_) => KpostalView(useLocalServer: false)),
    );
    if (r == null || !mounted) return;
    double lat = r.kakaoLatitude ?? r.latitude ?? 0;
    double lng = r.kakaoLongitude ?? r.longitude ?? 0;
    if (lat == 0 || lng == 0) {
      // 기기 geocoder 실패 대비 — 서버(카카오 REST)로 한 번 더
      try {
        final resp = await AuthenticatedHttpClient.get(
          Uri.parse(
            '$baseUrl/api/job/geocode?address=${Uri.encodeQueryComponent(r.address)}',
          ),
        ).timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final d = jsonDecode(resp.body) as Map<String, dynamic>;
          lat = (d['lat'] as num?)?.toDouble() ?? 0;
          lng = (d['lng'] as num?)?.toDouble() ?? 0;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (lat == 0 || lng == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이 주소의 위치를 찾지 못했어요. 다른 주소로 해주세요.')),
      );
      return;
    }
    final label = [
      r.sido,
      r.sigungu,
    ].where((e) => e.trim().isNotEmpty).join(' ');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kWorkLocKey,
      jsonEncode({'lat': lat, 'lng': lng, 'label': label}),
    );
    if (!mounted) return;
    setState(() {
      currentLatitude = lat;
      currentLongitude = lng;
      _myRegionLabel = label.isEmpty ? null : label;
    });
    await _setScope('near'); // 다시 불러온다
  }

  /// 저장한 위치를 지우고 GPS 로 돌아간다
  Future<void> _useCurrentLocation() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kWorkLocKey);
    if (!mounted) return;
    setState(() => _myRegionLabel = null);
    await _init();
    await _setScope('near');
  }

  /// 언제 일할지 — 하루·날짜·매주·협의를 나눠, 다른 조건까지 건 공고 수와 함께(날짜는 14일 안, 공고가 있는 날만)
  void _openWorkDaySheet() {
    final rest = _filter.without(const [FilterPart.day]);
    final base = _baseJobs().where(rest.matches).toList();
    final now = kstDay(DateTime.now().toUtc());
    final picked = _filter.day;
    int count(DayFilter d) => base.where(d.matches).length;
    List<DayFilter> having(Iterable<DayFilter> all) => all.where((d) => d == picked || count(d) > 0).toList();
    final dates = having([
      for (var i = 0; i < 14; i++) DayFilter.date(DateTime(now.year, now.month, now.day + i)),
    ]);
    // 검색에서 고른 먼 날짜·'1월 2일 하루'도 지금 고른 값으로 보이게
    if (picked.date != null && !dates.contains(picked)) dates.insert(0, picked);
    final weekly = having([for (var i = 1; i <= 7; i++) DayFilter.weekly(i)]);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        Widget tile(DayFilter d) {
          final n = count(d), on = d == picked;
          final off = n == 0 && !on && d != DayFilter.any;
          return Opacity(
            opacity: off ? 0.45 : 1,
            child: AppSheetTile(
              title: d.label,
              selected: on,
              onTap: off
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      _setFilter(rest.copyWith(day: d));
                    },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$n개', style: AppTextStyles.body2),
                  SizedBox(
                    width: 30,
                    child: on ? const Icon(Icons.check_rounded, size: 22, color: AppColors.primary) : null,
                  ),
                ],
              ),
            ),
          );
        }

        Widget title(String t, [String? hint]) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
          child: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [_buildFilterSectionTitle(t), if (hint != null) Text(hint, style: AppTextStyles.body2)],
          ),
        );

        return AppSheetFrame(
          title: '언제 일할까요?',
          subtitle: rest.query.trim().isEmpty ? null : '‘${rest.query.trim()}’ 검색은 그대로예요.',
          bodyPadding: const EdgeInsets.only(bottom: 12),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              tile(DayFilter.any),
              tile(const DayFilter.oneDay()),
              if (dates.isNotEmpty) ...[title('날짜 고르기', '그날 포함 며칠짜리도 나와요'), ...dates.map(tile)],
              title('다른 근무 방식'),
              if (weekly.length > 1 || picked == const DayFilter.weekly()) tile(const DayFilter.weekly()),
              ...weekly.map(tile),
              tile(DayFilter.talk),
            ],
          ),
        );
      },
    );
  }

  void _openSortSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '공고 정렬',
        subtitle: '맨 위 고정 공고가 있으면 먼저 보여요',
        bodyPadding: const EdgeInsets.only(bottom: 12),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (t, hint) in [
              ('추천순', _desiredWorks.isEmpty ? '거리와 최근 등록 시각을 함께 봐요' : '거리와 최근 등록 시각, 희망 업종을 함께 봐요'),
              ('거리순', '가까운 곳부터'),
              ('급여 높은 순', '시급으로 바꿔 높은 공고부터'),
              ('최신순', '최근에 등록한 공고부터'),
            ])
              AppSheetTile(
                title: t,
                subtitle: hint,
                selected: sortType == t,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => sortType = t);
                  _applyFiltersThrottled();
                },
              ),
          ],
        ),
      ),
    );
  }

  /// 늘 보이는 검색창 + 근무일·당일지급·필터 세 칸(좁은 폰에서도 옆으로 밀지 않는다)
  Widget _buildTopControlRow() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchBox(),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: _quickChip(
                label: _filter.day.chip,
                trailing: Icons.keyboard_arrow_down_rounded,
                selected: _filter.day != DayFilter.any,
                onTap: _openWorkDaySheet,
              ),
            ),
            const SizedBox(width: 6),
            // 빠른 조건: 한 번 누르면 바로 걸리고 다시 누르면 풀린다
            Expanded(
              child: _quickChip(
                label: '당일지급',
                selected: _filter.sameDay,
                onTap: () => _setFilter(_filter.copyWith(sameDay: !_filter.sameDay)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _quickChip(
                label: _sheetFilterCount > 0 ? '필터 $_sheetFilterCount' : '필터',
                icon: Icons.tune_rounded,
                selected: _sheetFilterCount > 0,
                onTap: _openFilterSheet,
              ),
            ),
          ],
        ),
        if (_isNearScope && _distanceExpanded) ...[
          const SizedBox(height: 10),
          _buildDistanceSlider(),
        ],
      ],
    );
  }

  /// 켜 두면 사장님 긴급 호출·공고 지도 후보에 먼저 뜬다. 공고를 거르는 조건이 아니라서 조건 줄과 떨어뜨렸다
  Widget _buildAvailability() => _isGuest
      ? const SizedBox.shrink()
      : Material(
          color: AppColors.bgCard,
          child: MergeSemantics(
            child: InkWell(
              onTap: () {
                if (!_savingAvailability) setAvailableToday(!isAvailableToday);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('오늘 근무 가능',
                              style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                          const Text('켜 두면 사장님이 급하게 찾을 때 먼저 보여요', style: AppTextStyles.body2),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      value: isAvailableToday,
                      onChanged: _savingAvailability ? null : setAvailableToday,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

  /// 공고가 적을 때 목록 끝: 화면이 비어 보이지 않게, 다음에 할 일을 준다
  Widget _buildFewJobsFooter() {
    // 반경 슬라이더 최대가 30km — 그보다 넓게는 '전국'으로
    final wider = (selectedDistance * 2).clamp(5, 30).toDouble();
    Widget row(IconData icon, String text, VoidCallback onTap) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: AppTextStyles.body1)),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      color: AppColors.bgCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Text('이 근처엔 공고가 아직 적어요', style: AppTextStyles.h3),
          ),
          if (_isNearScope && wider > selectedDistance)
            row(
              Icons.zoom_out_map_rounded,
              '반경 ${wider.toStringAsFixed(0)}km로 넓혀 보기',
              () {
                setState(() {
                  _firstHomeNearby = false;
                  selectedDistance = wider;
                });
                _loadJobs();
              },
            ),
          row(Icons.public_rounded, '전국 공고 보기', () => _setScope('nationwide')),
          if (!_isGuest)
            row(
              Icons.notifications_active_outlined,
              '새 공고·혜택 알림 받기',
              _enableJobAlerts,
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// 목록 중간 안내 칸. first(3번째 공고 뒤): 파트너 광고 > 알림 꺼짐 중 하나만.
  /// second(8번째 뒤): 새로 생겼어요 > 성별 안내 중 하나 (+ 광고가 first를 차지했으면 알림 꺼짐)
  Widget _buildFeedSlot({required bool first, required bool second}) {
    final jobAd = _jobAd;
    const pushOff = PushOffBanner(
      message: '알림이 꺼져 있어요 · 켜면 근처 새 공고를 바로 받아요',
      source: 'worker_home_banner',
    );
    // '새로 생겼어요'(#576) — 가입 직후 첫 홈은 뺀다(#443)
    final showWhatsNew = !_isGuest && _firstHomeRead && !_firstHomeNearby && appliedJobIds.isNotEmpty; // 지원 0건에겐 점수 카드가 와닿지 않는다
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first) _buildAvailability(),
        if (first)
          if (jobAd != null) ...[
            // 광고는 공고와 섞여 보이지 않게 위아래 8px 회색 띠로 나눈다 (공고 사이는 1px 선)
            const SizedBox(height: 8),
            _buildPartnerRecruitCard(jobAd),
            const SizedBox(height: 8),
          ] else
            pushOff,
        if (second) ...[
          if (first ? false : jobAd != null) pushOff,
          if (showWhatsNew)
            WhatsNewCard(
              prefsKey: 'whats_new_2026_12_worker',
              title: '근무를 끝까지 하면 활동 점수 +10',
              body: '사장님은 지원자 목록에서 내 등급을 봐요. 급구·대타 연락도 점수 높은 순으로 먼저 가요. 출근 확인에 답하면 +2, 근무를 끝까지 하면 +10. 확정 뒤 취소하면 −3, 노쇼는 −10이에요.',
              rows: [
                ('출근 전날 알림에서 [갈게요]만 누르세요', '출근 확인에 답하면 점수 +2',
                    () => Navigator.pushNamed(context, '/worker-calendar')),
              ],
            )
          else if (!isLoading && _workerGender == null && !_genderHintDismissed)
            _buildGenderHintCard(),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildBannerSlot() => Padding(
    padding: EdgeInsets.symmetric(vertical: 4),
    child: AdBannerWidget(placement: 'app_home_worker', autoRotate: true,
      onInternalJobTap: (jobId) async {
        try {
          final job = await JobService.fetchJobById('$jobId');
          if (mounted) await _openJobDetail(job);
        } catch (_) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('종료되었거나 열 수 없는 공고입니다.')));
        }
      },
    ),
  );

  Widget _quickChip({
    required String label,
    required VoidCallback onTap,
    bool selected = false,
    IconData? icon,
    IconData? trailing,
  }) {
    final fg = selected ? AppColors.primaryDark : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      // 보이는 칩은 40, 위아래 4px 투명 영역까지 눌리게 (터치 48)
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Material(
            color: selected ? AppColors.primaryLight : AppColors.bgCard,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: selected ? AppColors.primaryMid : AppColors.border),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 4)],
                      Text(label, style: AppTextStyles.btnSm.copyWith(fontSize: AppFontSize.body2, color: fg)),
                      if (trailing != null) Icon(trailing, size: 16, color: fg),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 반경 밖 공고에는 검색·조건이 걸려 있지 않다 — 조건이 있을 땐 섞지 않는다
  bool get _showFarther =>
      !isLoading && _isNearScope && !_hasConditions && _fartherJobs.isNotEmpty && filteredJobs.length < 8;

  String get _listTitle {
    if (_filter.query.trim().isNotEmpty) return '검색 결과';
    if (_filter.day == const DayFilter.oneDay()) return '하루 근무';
    if (_filter.day != DayFilter.any) return _filter.day.label;
    if (_hasConditions) return '조건에 맞는 공고';
    return switch (_scope) {
      'near' => _firstHomeNearby && selectedDistance >= 30 ? '조금 먼 공고까지' : '내 주변 공고',
      'region' => '지역 공고',
      _ => '전국 공고',
    };
  }

  /// 첫 홈이 5km 밖까지 넓혔을 때 한 줄로 알린다(#684). 슬라이더로 직접 고르면 _firstHomeNearby가 꺼져 사라진다
  // 30km면 '근처'가 아니다 — 멀리 넓힌 사실과 '일할 동네 바꾸기'를 먼저(12-16 첫 사용 검토 ②)
  Widget? get _widenNote => _firstHomeNearby && _firstHomeNearbyLogged && selectedDistance > 5
      ? Container(
          color: AppColors.bgCard,
          padding: EdgeInsets.fromLTRB(20, 0, selectedDistance >= 30 ? 8 : 20, 4),
          child: Row(children: [
            Expanded(child: Text('가까운 공고가 적어 ${selectedDistance.toStringAsFixed(0)}km까지 넓혔어요', style: AppTextStyles.body2)),
            if (selectedDistance >= 30)
              AppTextLink('일할 동네 바꾸기', onPressed: () {
                ScreenAnalyticsService.instance.logEvent('home_widen_change_area');
                _openRegionPicker();
              }),
          ]),
        )
      : null;

  Widget _listHeader(String title, {String? count, String? trailing, VoidCallback? onTrailing, bool sort = false}) => Container(
    color: AppColors.bgCard,
    padding: EdgeInsets.fromLTRB(20, sort ? 12 : 24, 12, 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: title),
              // 개수는 누르는 게 아니라 회색(CTA Blue — 12-15 디자인 점검)
              if (count != null) TextSpan(text: ' $count', style: const TextStyle(color: AppColors.textSecondary)),
            ]),
            style: AppTextStyles.h2,
          ),
        ),
        if (sort)
          Semantics(
            button: true,
            label: '정렬 $trailing',
            excludeSemantics: true,
            child: InkWell(
              onTap: _openSortSheet,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(trailing!, style: AppTextStyles.body2.copyWith(color: AppColors.textBody, fontWeight: FontWeight.w600)),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
          )
        else if (trailing != null)
          onTrailing == null
              ? Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(trailing, style: AppTextStyles.body2),
                )
              : AppTextLink(trailing, gray: true, onPressed: onTrailing),
      ],
    ),
  );

  /// 내 주변 공고가 없을 때 (가장 흔한 상태) — 알림 켜기·오늘 가능·반경 넓히기
  Widget _buildNearEmpty() => Container(color: AppColors.bgCard, child: _nearEmptyBody());

  Widget _nearEmptyBody() {
    _logEmptyOnce('no_nearby_jobs', false);
    final place = _myRegionLabel?.split(' ').last ?? '내 주변';
    final widenTo = _nextWidenKm();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('지금 $place 근처엔\n모집 중인 공고가 없어요',
              style: AppTextStyles.h1.copyWith(fontWeight: FontWeight.w700, height: 1.4)),
          if ((_recentNearbyCount ?? 0) > 0) ...[
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: '최근 7일 이 근처에 공고 '),
                TextSpan(text: '$_recentNearbyCount개', style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                const TextSpan(text: '가 올라왔다 마감됐어요'),
              ]),
              style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 20),
          AppPrimaryButton(
            label: widenTo == null ? '전국 공고 보기' : '반경 ${widenTo.toStringAsFixed(0)}km로 넓혀 보기',
            onPressed: () => _widenFromEmpty(widenTo),
          ),
          if (!_isGuest && _jobAlertsOn == false) ...[
            const SizedBox(height: 8),
            _buildEmptyAlertButton(),
          ],
        ],
      ),
    );
  }

  /// 반경 밖 모집 중 공고 (가까운 순 5개, 30km까지)
  Widget _buildFartherSection({bool withBanner = false}) {
    final at = _fartherJobs.length < 2 ? _fartherJobs.length : 2;
    final nearestKm = _distanceKmFromUser(_fartherJobs.first);
    final title = nearestKm != null && nearestKm > 30 ? '가장 가까운 공고 ${nearestKm.toStringAsFixed(0)}km' : '조금 먼 공고';
    Widget banner() => Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: _buildBannerSlot(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(height: 8, margin: const EdgeInsets.only(top: 20), color: AppColors.bgMuted),
        _listHeader(title,
            trailing: _nationwideCount > 0 ? null : '전국 보기',
            onTrailing: _nationwideCount > 0 ? null : () => _setScope('nationwide')),
        for (var i = 0; i < _fartherJobs.length; i++) ...[
          if (withBanner && i == at) banner(),
          _buildJobCard(_fartherJobs[i], far: true, last: i == _fartherJobs.length - 1 || (withBanner && i == at - 1)),
        ],
        if (withBanner && at == _fartherJobs.length) banner(),
        if (_nationwideCount > 0)
          Container(
            color: AppColors.bgCard,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Center(child: AppTextLink('전국 공고 $_nationwideCount개 보기', onPressed: () => _setScope('nationwide'))),
          ),
      ],
    );
  }

}

// ─────────────────────────────────────────────
// AI 추천 가로 스크롤 스트립
// ─────────────────────────────────────────────

/// 첫 홈 반경: 5→10→30km 중 공고 3개 이상 나오는 가장 작은 값, 없으면 30.
double pickFirstHomeRadiusKm(Iterable<double> jobKms) {
  for (final r in const [5.0, 10.0]) {
    if (jobKms.where((k) => k <= r).length >= 3) return r;
  }
  return 30;
}

/// 첫 홈 반경: 곧 할 일(전국 제외)만 센다.
double pickFirstHomeRadius(Iterable<Job> validJobs, double lat, double lng, DateTime nowUtc) =>
    pickFirstHomeRadiusKm(validJobs
        .where((j) => !j.isNationwide && isSoonJob(j, nowUtc))
        .map((j) => j.distanceKmFrom(lat, lng))
        .whereType<double>());

/// 시작일이 없거나(상시) 7일 안에 시작하고 아직 안 끝난 공고. 첫 홈 반경 고르기도 이것만 센다.
bool isSoonJob(Job j, DateTime nowUtc) {
  final kst = nowUtc.add(const Duration(hours: 9));
  // Job.startDate·endDate는 KST 자정을 UTC로 담는다
  final today = DateTime.utc(kst.year, kst.month, kst.day).subtract(const Duration(hours: 9));
  final weekLater = today.add(const Duration(days: 7));
  if (j.postingDays case final schedule?) {
    return schedule.days.any((day) {
      final midnight = DateTime.utc(day.year, day.month, day.day).subtract(const Duration(hours: 9));
      return !midnight.isBefore(today) && midnight.isBefore(weekLater);
    });
  }
  if (j.startDate != null && !j.startDate!.isBefore(weekLater)) return false;
  if (j.endDate != null && j.endDate!.isBefore(today)) return false;
  return true;
}

/// 첫 홈 기록(worker_first_home_nearby_shown)의 soon_count. 12-28에 따로 띄우던 3건 묶음은 없앴고
/// 전후 비교를 위해 세는 법은 그대로 둔다: 시작일이 없거나(상시) 7일 안에 시작하고
/// 아직 안 끝난 공고를 가까운 순으로 n개. 모집 중 23개 중 20개가 시작일 없이 올라와(12-05)
/// '7일 안에 시작'만 고르면 거의 늘 비었다.
List<Job> pickSoonNearbyJobs(Iterable<Job> jobs, double lat, double lng, DateTime nowUtc, {int n = 3}) {
  final picks = <(Job, double)>[];
  for (final j in jobs) {
    if (j.isNationwide) continue;
    final km = j.distanceKmFrom(lat, lng);
    if (km == null) continue;
    if (!isSoonJob(j, nowUtc)) continue;
    picks.add((j, km));
  }
  picks.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final p in picks.take(n)) p.$1];
}

/// '경북 구미시 공단동' → '구미시', '울산광역시 남구 …' → '남구'. 동네 한 낱말
String areaOf(String addr) {
  final t = addr.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).take(4).toList();
  for (final w in t) {
    if (RegExp(r'(구|군)$').hasMatch(w)) return w;
  }
  for (final w in t) {
    if (w.endsWith('시') && !w.endsWith('광역시') && !w.endsWith('특별시') && !w.endsWith('자치시')) return w;
  }
  return '';
}

/// 근무일이 오늘·내일이면 그 말로(단기 알바는 '언제'가 먼저다). 날짜는 KST 벽시계라 연·월·일만 비교
/// Job.startDate 는 UTC(KST 자정)라 그대로 일을 읽으면 하루 앞당겨진다 — 꼭 toLocal 로 비교
String? dayWord(DateTime d, DateTime now) {
  d = d.toLocal();
  final a = DateTime(d.year, d.month, d.day), b = DateTime(now.year, now.month, now.day);
  final diff = a.difference(b).inDays;
  return diff == 0 ? '오늘' : diff == 1 ? '내일' : null;
}

