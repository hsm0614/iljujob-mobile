import 'dart:async';
import 'dart:convert';
import 'package:iljujob/utils/work_days.dart';
import 'package:intl/intl.dart';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/config/constants.dart';
import '../../../data/models/job.dart';
import '../../../data/services/job_service.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../data/services/ari_service.dart';
import '../../phone_interview/phone_interview.dart';
import '../../../data/services/ai_api.dart';
import 'package:iljujob/widget/recommended_workers_sheet.dart';
import 'package:iljujob/presentation/screens/worker_screen/job_insight_sheet.dart';
import 'package:iljujob/presentation/screens/client_screen/wage_report_screen.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/job_share_sheet.dart';
import 'package:iljujob/widget/app_motion.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/ad_banner_widget.dart';
import 'package:iljujob/widget/marketing_consent_sheet.dart';
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/presentation/widgets/albailju_common.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:iljujob/presentation/screens/client_screen/job_actions_sheet.dart';
import 'package:iljujob/presentation/screens/client_screen/instant_pass_flow.dart';
import 'package:iljujob/presentation/screens/client_screen/zero_applicant_sheet.dart';
import '../../../data/services/client_tracking_service.dart';
import 'package:iljujob/main.dart'; // sendFcmTokenUnified
import 'package:iljujob/data/services/screen_analytics_service.dart';
import 'package:iljujob/data/services/ad_request_service.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart';
import 'package:iljujob/presentation/screens/worker_screen/notification_inbox_screen.dart';
import '../../ari/ari_attendance_ui.dart' show ariAttendanceChanges;
import 'owner_home_task.dart';
import '../post_job/promotion_request_screen.dart' show PromotionRequestScreen, adJobFits;

DateTime _nowLocal() => DateTime.now();

DateTime _toLocal(DateTime? dt) {
  if (dt == null) return DateTime.fromMillisecondsSinceEpoch(0);
  return dt.isUtc ? dt.toLocal() : dt;
}

DateTime _toUtc(DateTime? dt) {
  if (dt == null) return DateTime.fromMillisecondsSinceEpoch(0).toUtc();
  return dt.isUtc ? dt : dt.toUtc();
}

bool isJobReserved(Job j) {
  final dt = j.publishAt;
  if (dt == null) return false;
  return _toLocal(dt).isAfter(_nowLocal());
}

/// 배너 광고는 바로 공개와 다른 상품이다. 공개 후 하루 동안 지원이 없고,
/// 오늘부터 광고가 끝나는 날까지 근무일이 남은 공고에만 제안한다.
bool canSuggestBanner(Job j, {DateTime? now}) {
  final at = (now ?? DateTime.now()).toUtc();
  final since = j.publishAt ?? j.createdAt;
  final id = int.tryParse(j.id);
  if (id == null ||
      id <= 0 ||
      j.status != 'active' ||
      j.isAgency ||
      j.applicantCount != 0 ||
      since == null ||
      at.difference(since) < const Duration(hours: 24) ||
      (j.expiresAt != null && !j.expiresAt!.isAfter(at))) {
    return false;
  }
  final end = j.endDate?.toUtc().add(const Duration(hours: 9)).toIso8601String().substring(0, 10);
  return adJobFits(AdEligibleJob(id: id, title: j.title, endDate: end), '', at);
}

bool isJobPinned(Job j) {
  final dt = j.pinnedUntil;
  if (dt == null) return false;
  return _toUtc(dt).isAfter(DateTime.now().toUtc());
}

String pinnedRemainText(Job j) {
  if (!isJobPinned(j) || j.pinnedUntil == null) return '';
  final diff = _toUtc(j.pinnedUntil).difference(DateTime.now().toUtc());
  final h = diff.inHours;
  final m = diff.inMinutes % 60;
  return h > 0 ? '$h시간 $m분 남음' : '$m분 남음';
}

String publishRemainText(Job j) {
  if (!isJobReserved(j) || j.publishAt == null) return '';
  final at = _toLocal(j.publishAt!);
  final diff = at.difference(_nowLocal());
  final h = diff.inHours;
  final m = diff.inMinutes % 60;
  // 하루 넘게 남으면 시각으로 — '10264시간 17분 후'가 나왔다
  if (h >= 24) return '${at.month}월 ${at.day}일 ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  if (h > 0) return '$h시간 $m분 후';
  return m > 0 ? '$m분 후' : '곧';
}

class ClientHomeScreen extends StatefulWidget {
  final AiApi api;
  // 미확인 지원자 배너 탭 시 지원자관리 탭으로 전환 (main_screen이 넘김)
  final VoidCallback? onOpenApplicants;

  /// 근무 탭의 오늘 기록으로(근무 탭이 켜진 계정만)
  final VoidCallback? onOpenWork;

  /// true면 '내 공고' 화면 — 홈 요약 대신 공고 목록(검색·퍼뜨리기·관리·지난 공고)만
  final bool listOnly;

  const ClientHomeScreen({super.key, required this.api, this.onOpenApplicants, this.onOpenWork, this.listOnly = false});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Data
  List<Job> myJobs = [];
  // 내 공고 노출 현황(#393) — jobId → {rank, total, nearbyWorkers, live}. 서버 lib/jobExposure(앱 추천순과 같은 규칙)
  Map<int, Map<String, dynamic>> _exposure = const {};
  bool _exposureLogged = false;
  bool isLoading = false;
  // Banner

  // Paging
  int currentPage = 1;
  int totalPages = 1;
  int totalCount = 0;
  // 홈은 '모집 중 N건'을 세어야 해서 넉넉히, 내 공고는 한 쪽씩
  int get pageSize => widget.listOnly ? 10 : 100;

  // Filters
  String filterStatus = '전체';
  String sortType = '최신순';
  String payTypeFilter = '전체';
  String searchQuery = '';

  // Summary
  int unansweredCount = 0;
  int todayCount = 0;
  int weekCount = 0;
  int monthCount = 0;

  // Tabs

  // Safe company
  bool isSafeCompany = false;
  String companyName = '';
  int? freeRemaining; // 이번 달 무료 등록 남은 횟수 (모르면 null)
  List<JobApplicantGroup>? _groups; // 지원 목록(지원자 탭과 같은 조회). null = 아직 모름
  Map<String, dynamic>? _attendance; // 오늘 근무. null = 아직 모름
  bool _groupsFailed = false, _attendanceFailed = false;
  bool _loadedOnce = false; // 첫 조회 전엔 '공고 없음' 화면을 띄우지 않는다

  // ======= Utils =======
  String getExpiryText(Job job) {
    if (job.expiresAt == null) return '';

    final nowUtc = DateTime.now().toUtc();
    final expiresAtUtc = _toUtc(job.expiresAt);

    if (expiresAtUtc.isBefore(nowUtc)) return '만료됐어요';

    final diff = expiresAtUtc.difference(nowUtc);
    final hours = diff.inHours;
    final minutes = diff.inMinutes % 60;

    if (hours > 24) {
      final days = hours ~/ 24;
      return '$days일 ${hours % 24}시간 후 만료됩니다';
    } else if (hours > 0) {
      return '$hours시간 $minutes분 후 만료됩니다';
    } else {
      return '$minutes분 후 만료됩니다';
    }
  }

  int _payToInt(String s) =>
      int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _showDeleteConfirm(Job job) async {
    // 확인은 바텀시트가 기본(AGENTS) — 가운데 Dialog·Material 버튼 두 개를 공용 시트로(12-07)
    final confirm = await showAppSheet(
      context,
      title: '이 공고를 삭제할까요?',
      message: '삭제하면 되돌릴 수 없어요.',
      cancelLabel: '취소',
      confirmLabel: '삭제',
      destructive: true,
    );

    if (confirm == true) {
      try {
        await JobService.deleteJob(job.id);
        if (!mounted) return;
        _toast('공고를 삭제했어요.');
        _loadMyJobs();
      } catch (_) {
        if (!mounted) return;
        _toast('삭제하지 못했어요. 다시 시도해 주세요.');
      }
    }
  }

  // ======= Lifecycle =======
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenAnalyticsService.instance.logScreenView('client_home'); // 탭 바탕 '/'로만 잡히던 사장님 홈
    ClientTrackingService.instance.init(baseUrl);
    ClientTrackingService.instance.startSession();


    _requestNotificationPermission();
    _saveClientFcmToken();
    _loadFreeQuota();
    _fetchClientProfile();
    loadAdEntry().then((_) {
      if (mounted) setState(() {});
    });


    _loadMyJobs();
    _loadSummaryData();
    _loadPeople();
    ariAttendanceChanges.addListener(_loadPeople);
    // 맨 위 칸 '아리가 먼저 전화할까요?'는 전화가 열린 사장님만 — 아니면 '답장할까요?'
    PhoneInterviewApi.available().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ClientTrackingService.instance.startSession();
      _loadPeople();
      _loadSummaryData();
    } else if (state == AppLifecycleState.paused) {
      ClientTrackingService.instance.endSession();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ariAttendanceChanges.removeListener(_loadPeople);
    ClientTrackingService.instance.endSession();
    super.dispose();
  }

  // ======= Actions =======
  void _goToPage(int page) {
    if (page >= 1 && page <= totalPages && page != currentPage) {
      _loadMyJobs(page: page);
    }
  }

  // ======= Notification =======
  void _requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
    } catch (e) {
      debugPrint('notification permission error: $e');
    }
  }

  // main.dart 의 sendFcmTokenUnified 로 위임.
  // 예전엔 !Platform.isAndroid 로 막혀 있어 iOS 사장님은 이 경로로 토큰을 못 올렸다.
  Future<void> _saveClientFcmToken() => sendFcmTokenUnified();

  // ======= Profile =======
  Future<void> _fetchClientProfile() async {
    try {
      final response = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/client/profile'),
      );
      if (response.statusCode == 200) {
        final raw = jsonDecode(response.body);
        final data = raw['data'] ?? raw;
        final String? certUrl = data['business_certificate_url'] as String?;
        if (!mounted) return;
        setState(() {
          isSafeCompany = certUrl != null && certUrl.isNotEmpty;
          companyName = '${data['company_name'] ?? ''}'.trim();
        });
        // 구버전 서버는 agreed_marketing 을 안 내려준다 — 그땐 묻지 않는다.
        if (data.containsKey('agreed_marketing')) {
          await MarketingConsentSheet.maybeShow(
            context,
            agreed: data['agreed_marketing'] == 1 || data['agreed_marketing'] == true,
          );
        }
      }
    } catch (e) {
      debugPrint('client profile error: $e');
    }
  }

  // ======= Summary =======
  Future<void> _loadSummaryData() async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId') ?? 0;
    if (clientId == 0) return;

    try {
      final response = await AuthenticatedHttpClient.get(
        Uri.parse('$baseUrl/api/client/summary?clientId=$clientId'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        setState(() {
          unansweredCount = data['unansweredApplicants'] ?? 0;
          todayCount = data['todayApplicants'] ?? 0;
          weekCount = data['weekApplicants'] ?? 0;
          monthCount = data['monthApplicants'] ?? 0;
        });
      }
    } catch (e) {
      debugPrint('summary load error: $e');
    }
  }

  /// 홈의 숫자는 지원자·근무 탭과 같은 자료에서 센다. 못 읽었으면 0으로 적지 않는다.
  Future<void> _loadPeople() async {
    await Future.wait([
      ApplicantManagementScreen.loadGroups().then((g) {
        if (mounted) setState(() { _groups = g; _groupsFailed = false; });
      }, onError: (_) {
        if (mounted) setState(() => _groupsFailed = true);
      }),
      AriService.attendance('today').then((a) {
        if (mounted) setState(() { _attendance = a; _attendanceFailed = false; });
      }, onError: (_) {
        if (mounted) setState(() => _attendanceFailed = true);
      }),
    ]);
  }

  // ======= Jobs =======
  Future<void> _loadMyJobs({int? page}) async {
    if (isLoading) return;
    final targetPage = page ?? currentPage;
    setState(() => isLoading = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final clientId = prefs.getInt('userId');
      if (clientId == null) {
        _toast('로그인 정보를 확인하지 못했어요. 다시 로그인해 주세요.');
        return;
      }

      final response = await AuthenticatedHttpClient.get(
        Uri.parse(
          '$baseUrl/api/job/my-jobs?clientId=$clientId&page=$targetPage&limit=$pageSize',
        ),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final jobs =
            (data['jobs'] as List).map((json) => Job.fromJson(json)).toList();
        if (!mounted) return;
        setState(() {
          myJobs = jobs;
          currentPage = targetPage;
          totalPages = data['pagination']['totalPages'] ?? 1;
          totalCount = data['pagination']['totalCount'] ?? 0;
          _loadedOnce = true;
        });
        if (!widget.listOnly) unawaited(_restoreAdChoices(jobs));
        _loadExposure();
      } else {
        _toast('공고 목록을 불러오지 못했어요.');
      }
    } catch (e) {
      debugPrint('jobs load error: $e');
      _toast('공고 목록을 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
    } finally {
      if (!mounted) return;
      setState(() => isLoading = false);
    }
  }

  Future<void> _loadExposure() async {
    try {
      final res = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/job/my-exposure'));
      if (res.statusCode != 200 || !mounted) return;
      final items = (jsonDecode(res.body)['items'] as List? ?? const []).whereType<Map>();
      setState(() => _exposure = {
            for (final m in items) (m['jobId'] as num).toInt(): Map<String, dynamic>.from(m),
          });
      if (!_exposureLogged && _exposure.isNotEmpty) {
        _exposureLogged = true;
        ClientTrackingService.instance.track('exposure_view', properties: {'jobs': _exposure.length});
      }
    } catch (_) {}
  }

  int? _rankOf(Job job) => (_exposure[int.tryParse(job.id.toString())]?['rank'] as num?)?.toInt();

  Future<void> _openZeroSheet(Job job, String source) async {
    await showZeroApplicantSheet(
        context,
        job,
        rank: _rankOf(job),
        source: source,
        onApplied: () {
          if (mounted) _loadMyJobs();
        },
        onUseUrgent: _raiseToTop,
      );
  }

  /// 지금 공개·맨 위로 올리기 — 결제·적용은 instant_pass_flow.dart 한 곳. 성공하면 목록을 다시 읽는다
  Future<void> _runInstant(Job job, String source) async {
    final rank = (_exposure[int.tryParse(job.id.toString())]?['rank'] as num?)?.toInt();
    final ok = await runInstantPass(context, job, source: source, rank: rank);
    if (ok && mounted) _loadMyJobs();
  }

  // 노출 상자를 누르면(시안 ②) — 내 위치·숫자·긴급 호출이 해 주는 일. 바로 공개(유료)는 첫 3일 맨 위 고정(jobPostPolicy PAID_PIN_HOURS, 12-12)
  Future<void> _openExposureSheet(Job job, Map<String, dynamic> exp) async {
    final rank = (exp['rank'] as num).toInt();
    final total = (exp['total'] as num).toInt();
    final nearby = (exp['nearbyWorkers'] as num?)?.toInt() ?? 0;
    ClientTrackingService.instance.track('exposure_sheet_open', properties: {'job_id': job.id, 'rank': rank, 'total': total});
    // 긴급 호출은 판매가 끝났다(가격 V4, 12-05) — 가진 이용권이 있을 때만 '맨 위로 올리기'를 권한다
    var urgentOwned = 0;
    try {
      final b = await AuthenticatedHttpClient.get(Uri.parse('$baseUrl/api/pass/remain'));
      if (b.statusCode == 200) urgentOwned = (jsonDecode(b.body)['urgent'] as num? ?? 0).toInt();
    } catch (_) {}
    if (!mounted) return;
    final canRaise = !job.isUrgent && !isJobPinned(job) && urgentOwned != 0;
    final zeroRx = prescribe(job, rank: rank);
    var openZero = false;
    final fmt = NumberFormat('#,###');
    Widget ladder(String n, String label, {bool me = false}) => Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: EdgeInsets.symmetric(horizontal: me ? 10 : 0, vertical: me ? 8 : 0),
          decoration: me
              ? BoxDecoration(
                  color: AppColors.bgCard,
                  border: Border.all(color: AppColors.textPrimary),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                )
              : null,
          child: Row(
            children: [
              SizedBox(width: 22, child: Text(n, textAlign: TextAlign.right, style: AppTextStyles.body2)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: me
                      ? AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)
                      : AppTextStyles.body2.copyWith(color: AppColors.textTertiary),
                ),
              ),
            ],
          ),
        );
    Widget stat(String n, String label) => Expanded(
          child: Column(children: [
            Text(n, style: AppTextStyles.h3),
            Text(label, style: AppTextStyles.caption),
          ]),
        );
    Widget check(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.check_rounded, size: 16, color: AppColors.textSecondary),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(t, style: AppTextStyles.body2.copyWith(color: AppColors.textBody))),
          ]),
        );
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '내 공고는 ${aboutRank(rank)}에 보여요',
        body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(keepWords('맨 위 고정 공고 다음에 가깝고 최근에 올린 공고부터 보여요. 30km 안 활동 알바생의 목록으로 어림한 순위라 실제와 다를 수 있어요.'),
                  style: AppTextStyles.body2),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
                child: Column(children: [
                  for (var i = 1; i < rank && i <= 3; i++) ladder('$i', '다른 공고'),
                  if (rank > 4) ladder('…', rank == 5 ? '4번째' : '4~${rank - 1}번째'),
                  ladder('$rank', '내 공고 · ${job.title}', me: true),
                  if (rank < total) ladder('…', rank + 1 == total ? '$total번째' : '${rank + 1}~$total번째'),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                stat('${fmt.format(nearby)}명', '근처 활동 알바생'),
                stat('${job.viewCount}명', '공고 본 사람'),
                stat('${job.applicantCount}명', '지원'),
              ]),
              if (canRaise) ...[
                const SizedBox(height: 16),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 16),
                const Text('맨 위로 올리려면 · 긴급 호출', style: AppTextStyles.h3),
                const SizedBox(height: 8),
                check('최대 3일 동안 목록 맨 위에 고정돼요'),
                check('근처 활동 알바생 10명에게 직접 메시지를 보내요'),
                check('아무도 답하지 않으면 이용권을 돌려드려요'),
                Text(keepWords('바로 공개 공고는 $kPinScopeLine'), style: AppTextStyles.caption),
              ],
            ],
        ),
        bottom: zeroRx != ZeroRx.none
            ? AppSheetFrame.actions(
              cancelLabel: '닫기',
              onCancel: () => Navigator.pop(ctx, false),
              confirmLabel: zeroRx == ZeroRx.raise ? '맨 위로 올리기' : '시간·급여 고치기',
              onConfirm: () {
                openZero = true;
                Navigator.pop(ctx, false);
              },
            )
            : canRaise
            ? AppSheetFrame.actions(
              cancelLabel: '닫기',
              onCancel: () => Navigator.pop(ctx, false),
              confirmLabel: '긴급 호출로 올리기',
              onConfirm: () => Navigator.pop(ctx, true),
            )
            : null,
      ),
    );
    if (openZero && mounted && zeroRx == ZeroRx.editConditions) {
      await openZeroEdit(context, job);
      if (mounted) _loadMyJobs();
    } else if (openZero && mounted) {
      await _openZeroSheet(job, 'rank_sheet');
    } else if (go == true) {
      await _raiseToTop(job);
    }
  }

  // 기존 공고를 긴급 호출로(서버 upgrade-urgent: 이용권 1장 → 3일 고정). 이용권이 없으면(402) 긴급 탭에서 사고 돌아와 바로 적용
  Future<void> _raiseToTop(Job job) async {
    ClientTrackingService.instance.track('exposure_raise_tap', properties: {'job_id': job.id});
    final uri = Uri.parse('$baseUrl/api/job/${job.id}/upgrade-urgent');
    try {
      final res = await AuthenticatedHttpClient.postJson(uri, body: const {});
      if (res.statusCode == 402) {
        // 긴급 호출 이용권은 판매가 끝났다(가격 V4, 12-05) — 가진 사람만 쓴다
        _toast('맨 위 고정은 가지고 있는 긴급 호출 이용권으로만 할 수 있어요. 긴급 호출은 판매가 끝났어요.');
        return;
      }
      if (res.statusCode == 200) {
        ClientTrackingService.instance.track('exposure_raise_done', properties: {'job_id': job.id});
        _toast('맨 위에 고정됐어요(최대 3일). 근처 알바생에게 직접 연락해 보세요.');
        await _loadMyJobs();
        await _openUrgentCall(job);
        return;
      }
      var msg = '맨 위로 올리지 못했어요. 잠시 후 다시 시도해 주세요.';
      try {
        msg = (jsonDecode(res.body)['message'] ?? msg).toString();
      } catch (_) {}
      _toast(msg);
    } catch (_) {
      _toast('인터넷 연결을 확인해 주세요.');
    }
  }

  List<Job> _filteredJobs() {
    DateTime postedAt(Job j) => _toLocal(j.publishAt ?? j.createdAt);
    int idInt(Job j) => int.tryParse(j.id.toString()) ?? 0;

    bool matchesQuery(Job j, String q) {
      final qq = q.trim().toLowerCase();
      if (qq.isEmpty) return true;
      String lc(Object? s) => (s?.toString() ?? '').toLowerCase();
      return lc(j.title).contains(qq) ||
          lc(j.location).contains(qq) ||
          lc(j.locationCity).contains(qq) ||
          lc(j.description).contains(qq);
    }

    var filtered = List<Job>.of(myJobs);

    // 노출이 끝난 공고는 status가 active여도 마감 (카드와 같은 기준)
    if (filterStatus == '공고중') {
      filtered = filtered.where(_isLive).toList();
    } else if (filterStatus == '마감') {
      filtered = filtered.where((j) => !_isLive(j)).toList();
    }

    if (payTypeFilter != '전체') {
      filtered = filtered.where((j) => j.payType == payTypeFilter).toList();
    }

    if (searchQuery.trim().isNotEmpty) {
      filtered = filtered.where((j) => matchesQuery(j, searchQuery)).toList();
    }

    switch (sortType) {
      case '급여 높은 순':
        filtered.sort((a, b) {
          final cmp = _payToInt(b.pay).compareTo(_payToInt(a.pay));
          if (cmp != 0) return cmp;
          return idInt(b).compareTo(idInt(a));
        });
        break;
      case '오래된 순':
        filtered.sort((a, b) {
          final cmp = postedAt(a).compareTo(postedAt(b));
          if (cmp != 0) return cmp;
          return idInt(b).compareTo(idInt(a));
        });
        break;
      default:
        filtered.sort((a, b) {
          final cmp = postedAt(b).compareTo(postedAt(a));
          if (cmp != 0) return cmp;
          return idInt(b).compareTo(idInt(a));
        });
    }
    if (sortType == '최신순') {
      // 모집 중 공고가 위 — 마감은 아래에서 '다시 올리기'로 (한 페이지 안에서만)
      filtered = [...filtered.where(_isLive), ...filtered.where((j) => !_isLive(j))];
    }

    return filtered;
  }

  // ======= Recommended Workers + Paywall =======
  Future<void> _openRecommendedWorkersByJobId(String jobIdStr) async {
    final jid = int.tryParse(jobIdStr);
    if (jid == null) {
      _toast('공고 정보를 찾지 못했어요.');
      return;
    }

    try {
      final api = AiApi(baseUrl);
      final sub = await api.fetchMySubscription();
      final isSubscribed =
          sub.active && (sub.plan != null && sub.plan!.toLowerCase() != 'free');

      if (!isSubscribed) {
        await _showPaywall();
        return;
      }
      if (!mounted) return;

      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        builder:
            (_) => FractionallySizedBox(
              heightFactor: 0.85,
              child: RecommendedWorkersSheet(
                api: AiApi(baseUrl),
                jobId: jid,
              ),
            ),
      );
    } catch (e) {
      debugPrint('open recommended workers error: $e');
      _toast('추천 인재를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
  }

  Future<void> _showPaywall() async {
    FirebaseAnalytics.instance.logEvent(name: 'client_paywall_shown');
    ClientTrackingService.instance.track('paywall_shown', properties: {'from': 'home_talent_gate'});
    if (!mounted) return;

    final go = await showAppSheet(
      context,
      title: '추천받기는 구독(월 9,900원부터)에서 돼요',
      message: '많이 올리는 사장님 9,900원 · 급하게 구하는 사장님 39,900원',
      cancelLabel: '닫기',
      confirmLabel: '구독하기',
    );
    if (go && mounted) {
      await Navigator.pushNamed(context, '/subscribe', arguments: 'home_talent_gate');
    }
  }

  Widget _jobCards(List<Job> list) => SliverList.builder(
    itemCount: list.length,
    itemBuilder: (context, index) => AppFadeSlideIn(
      key: ValueKey('cjob_${list[index].id}'),
      index: index,
      child: _buildJobCard(list[index]),
    ),
  );

  /// 지원자 탭(그 공고만)으로 — 옛 '/applicants' 화면 대신(12-14 리팩). 탭 연결이 없으면 옛 화면
  /// [all]이면 '지원자 3명'에서 온 길 — 세 명이 다 보이게 전체로 연다(기본은 새 지원 먼저)
  /// [day]면 그날 아직 제안하지 않은 지원자만
  void _openApplicants(Job job, {bool all = false, String? day}) {
    final jid = int.tryParse('${job.id}');
    if (widget.onOpenApplicants == null || jid == null) {
      Navigator.pushNamed(context, '/applicants', arguments: job.id);
      return;
    }
    if (all) openApplicantsFilter.value = ApplicantFilter.all;
    openApplicantsForDay.value = day;
    openApplicantsForJob.value = jid;
    widget.onOpenApplicants!.call();
  }

  /// 맨 위 한 칸 — 지금 할 일 하나만. 순서:
  /// 출근 기록 없음 → 사흘 안 근무의 빈자리 → 답장 대기 → 지원 0명 → 아리 꺼짐 → 다시 올리기 → 조용한 한 줄
  OwnerTask? _topTask() {
    final missing = missingAttendance(_attendance);
    if (missing.isNotEmpty) {
      final t = missing.first;
      final name = '${t['worker_name'] ?? ''}'.trim();
      final room = int.tryParse('${t['chat_room_id'] ?? ''}');
      final late = minutesLate(t);
      final alone = missing.length == 1;
      return OwnerTask(
        when: late == null ? '근무 시작 시각이 지났어요' : '근무 시작 ${late >= 60 ? '${late ~/ 60}시간' : '$late분'} 지남',
        urgent: true,
        title: '$name님${alone ? '' : ' 외 ${missing.length - 1}명'}의 출근 기록이 아직 없어요',
        sub: '오늘 ${t['start_time']} 시작',
        action: alone && room != null ? '$name님에게 물어보기' : '오늘 근무 보기',
        onTap: alone && room != null ? () => openChatRoomById(room).then((_) => _loadPeople()) : () => widget.onOpenWork?.call(),
      );
    }

    final gap = nearestVacancy(myJobs.where((j) => _isLive(j) && !isJobReserved(j)), _groups);
    if (gap != null) {
      final waiting = gap.waiting;
      return OwnerTask(
        when: '${gap.dayLabel}${gap.job.startTime.isEmpty ? '' : ' ${gap.job.startTime}'}',
        title: '${peopleCount(gap.need)}이 더 필요해요',
        sub: '${gap.job.title} · ${gap.seats}명 중 ${gap.confirmed}명 확정',
        action: waiting > 0 ? '지원자 $waiting건 보기' : '이 공고 알리기',
        onTap: waiting > 0 ? () => _openApplicants(gap.job, day: gap.day) : () => showJobShareSheet(context, gap.job, from: 'home_top'),
      );
    }

    if (unansweredCount > 0) {
      final replies = _groups?.where((g) => g.applicants.any((a) => a.needsReply)).toList();
      return OwnerTask(
        when: replies?.length == 1 ? replies!.single.jobTitle : null,
        title: '$unansweredCount명이 답장을 기다려요',
        action: '답장할 사람 보기',
        onTap: () {
          openApplicantsFilter.value = ApplicantFilter.reply;
          widget.onOpenApplicants?.call();
        },
      );
    }

    final zero = pickZeroTarget(myJobs, _rankOf);
    if (zero != null) {
      final raise = prescribe(zero, rank: _rankOf(zero)) == ZeroRx.raise;
      return OwnerTask(
        title: '아직 지원이 없어요',
        sub: zeroDiagnosis(zero, rank: _rankOf(zero))?.replaceFirst('아직 지원이 없어요 · ', ''),
        action: raise ? '맨 위로 올리기' : '시간·급여 고치기',
        // 조건 고치기는 시트를 한 번 더 거치지 않고 그 공고 수정 화면(근무 시간·급여)으로 바로
        onTap: raise
            ? () => _openZeroSheet(zero, 'today')
            : () => openZeroEdit(context, zero).then((_) {
                  if (mounted) _loadMyJobs();
                }),
      );
    }

    final live = myJobs.where(_isLive).toList();
    // 채팅만 선택한 공고에는 전화를 다시 권하지 않는다.
    final ariOff = live
        .where((j) => !isJobReserved(j) && j.applicantCount > 0 && !j.phoneInterview && !j.aiReplyOn)
        .firstOrNull;
    if (ariOff != null) {
      return OwnerTask(
        title: '지원자에게 아리가 먼저 답장할까요?',
        sub: '일정·경력을 대신 물어봐요',
        action: '켜기',
        onTap: () => _openAriSettings(ariOff, 'home_top'),
      );
    }
    if (live.isEmpty && myJobs.isNotEmpty) {
      final last = myJobs.reduce((a, b) => _toUtc(b.publishAt ?? b.createdAt).isAfter(_toUtc(a.publishAt ?? a.createdAt)) ? b : a);
      return OwnerTask(
        title: '지난 공고 그대로 다시 올릴까요?',
        sub: '${last.title} · ${formatJobPay(last.pay, last.payType, includeType: true)}',
        action: '다시 올리기',
        onTap: () => _repost(last),
      );
    }
    return null;
  }

  Set<String>? _hiddenAds;
  bool _dismissedThisVisit = false;
  int _adCheck = 0;
  String _hideKey(Job j) => 'hide_home_banner_${j.id}';

  Future<void> _restoreAdChoices(List<Job> jobs) async {
    final check = ++_adCheck;
    _hiddenAds = null;
    if (_dismissedThisVisit || !jobs.any(canSuggestBanner)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hidden = {
        for (final j in jobs)
          if (prefs.getBool(_hideKey(j)) == true) j.id,
      };
      if (!jobs.any((j) => !hidden.contains(j.id) && canSuggestBanner(j))) return;
      final mine = await AdRequestService().fetchMine();
      hidden.addAll(mine.where(bannerInProgress).map((r) => '${r.jobId}'));
      if (mounted && check == _adCheck) setState(() => _hiddenAds = hidden);
    } catch (_) {
      // 기존 신청을 확인하지 못하면 중복 신청을 권하지 않는다.
    }
  }

  Future<void> _explainAd(Job job) async {
    if (!adEntryOn.value || !canSuggestBanner(job)) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '홈 배너 광고',
            closeTooltip: '광고 안내 닫기',
            onClose: () => Navigator.pop(ctx),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.bgMuted,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('연결할 공고', style: AppTextStyles.body2),
                      Text(job.title, style: AppTextStyles.h3),
                      if (MediaQuery.sizeOf(ctx).height >= 650) Text(_jobWhen(job), style: AppTextStyles.body2),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final (label, value) in [
                  ('기간', '알바생 홈에 30일 노출'),
                  if (!Platform.isIOS) ('비용', '50,000원 · 한 번 결제'),
                  ('시작', Platform.isIOS ? '운영팀 확인 후' : '결제·운영팀 확인 후'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(width: 54, child: Text(label, style: AppTextStyles.body2)),
                        Expanded(child: Text(value, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600))),
                      ],
                    ),
                  ),
                if (MediaQuery.sizeOf(ctx).height >= 650)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('배너를 누르면 이 공고로 이동해요. 광고 기간 동안 공고도 함께 열려 있어요.', style: AppTextStyles.body2),
                  )
                else
                  const Text('광고 중엔 공고도 열려 있어요.', style: AppTextStyles.body2),
              ],
            ),
            bottom: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('광고 없이도 계속 모집할 수 있어요.', style: AppTextStyles.body2),
                TextButton(onPressed: () => Navigator.pop(ctx, 'hide'), child: const Text('이 공고에서 다시 보지 않기')),
                AppPrimaryButton(label: '배너 만들기', onPressed: () => Navigator.pop(ctx, 'open')),
              ],
            ),
          ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'hide') {
      setState(() => _dismissedThisVisit = true);
      await (await SharedPreferences.getInstance()).setBool(_hideKey(job), true);
      return;
    }
    if (!adEntryOn.value || !canSuggestBanner(job)) return;
    final jobId = int.parse(job.id);
    if (Platform.isIOS) {
      await openAds(Navigator.of(context), jobId: jobId);
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => PromotionRequestScreen(initialJobId: jobId)),
      );
    }
    if (mounted) await _restoreAdChoices(myJobs);
  }

  Widget _compactTask(OwnerTask t) {
    final wide = MediaQuery.sizeOf(context).width >= 365 && MediaQuery.textScalerOf(context).scale(10) <= 11.5;
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (t.when != null)
          Text(
            t.when!,
            style: AppTextStyles.body2.copyWith(color: t.urgent ? AppColors.warningText : AppColors.textBody),
          ),
        Text(keepWords(t.title), style: AppTextStyles.h3),
        if (t.sub != null)
          Text(
            t.sub!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
          ),
      ],
    );
    final action = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primaryDark,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      onPressed: t.onTap,
      child: Text(t.action, textAlign: TextAlign.center),
    );
    return Container(
      key: const ValueKey('owner_home_top'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child:
          wide && t.action.length <= 11
              ? Row(children: [Expanded(child: summary), const SizedBox(width: 8), action])
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [summary, const SizedBox(height: 6), action],
              ),
    );
  }

  Widget _homeJob(Job job, {required bool suggest}) {
    final reserved = isJobReserved(job);
    final pay = formatJobPay(job.pay, job.payType, includeType: true);
    final n = job.applicantCount;
    return Container(
      key: ValueKey('home_job_${job.id}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderSub))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => Navigator.pushNamed(context, '/job-detail', arguments: job),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(job.title, style: AppTextStyles.h3, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 3),
                      Text(
                        keepWords(_jobWhen(job)),
                        style: AppTextStyles.body2,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              if (!reserved)
                IconButton(
                  tooltip: '공고 공유',
                  icon: const Icon(Icons.ios_share_rounded, size: 20),
                  onPressed: () => showJobShareSheet(context, job, from: 'home'),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(child: Text(pay, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600))),
              const SizedBox(width: 6),
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.primaryLight,
                  foregroundColor: AppColors.primaryDark,
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                ),
                onPressed: reserved ? _openMyJobs : () => _openApplicants(job, all: true),
                child: Text(reserved ? '예약 확인 ›' : '지원자 $n명 ›'),
              ),
            ],
          ),
          if (suggest)
            ValueListenableBuilder<bool>(
              valueListenable: adEntryOn,
              builder:
                  (_, enabled, child) =>
                      enabled
                          ? TextButton.icon(
                            onPressed: () => _explainAd(job),
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              foregroundColor: AppColors.textBody,
                              padding: EdgeInsets.zero,
                            ),
                            icon: const Icon(Icons.campaign_outlined, size: 19),
                            label: Text(Platform.isIOS ? '홈 배너 광고 보기 ›' : '홈 배너로 알리기 · 유료 ›'),
                          )
                          : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }

  Widget _buildTopCard() {
    final task = _topTask();
    final att = _attendance;
    final open = myJobs.where(_isLive).toList();
    final shown = [...open.where((j) => !isJobReserved(j)), ...open.where(isJobReserved)].take(3).toList();
    // 광고 권유가 목록을 덮지 않도록 자격이 맞는 첫 공고 한 곳만.
    final banner =
        _dismissedThisVisit || _hiddenAds == null
            ? null
            : shown.where((j) => !_hiddenAds!.contains(j.id) && canSuggestBanner(j)).firstOrNull;
    final count = _groups == null ? null : newApplicationCount(_groups!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (task != null) ...[_compactTask(task), const SizedBox(height: 8)],
          InkWell(
            onTap: _openMyJobs,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                children: [
                  const Text('내 공고', style: AppTextStyles.h3),
                  const SizedBox(width: 6),
                  if (open.isNotEmpty)
                    Expanded(
                      child: Text(_liveCount(), style: AppTextStyles.body1.copyWith(color: AppColors.primaryDark)),
                    )
                  else
                    const Spacer(),
                  const Text('전체 보기 ›', style: AppTextStyles.body2),
                ],
              ),
            ),
          ),
          if (shown.isEmpty) Text(_liveJobsLine(), style: AppTextStyles.body2),
          for (final job in shown) _homeJob(job, suggest: job == banner),
          if (_groupsFailed || (count ?? 0) > 0 || (unansweredCount > 0 && task?.action != '답장할 사람 보기'))
            OwnerOverviewRow(
              divider: true,
              icon: Icons.people_alt_outlined,
              title: '새 지원',
              sub:
                  _groupsFailed && _groups == null
                      ? '불러오지 못했어요. 눌러서 다시 시도해 주세요.'
                      : task?.action != '답장할 사람 보기' && unansweredCount > 0
                      ? '$unansweredCount명이 답장을 기다려요'
                      : '모든 공고에서 모아 보기',
              count: count == null || count == 0 ? null : '$count건',
              onTap:
                  _groupsFailed && _groups == null
                      ? _loadPeople
                      : () {
                        openApplicantsFilter.value = ApplicantFilter.fresh;
                        widget.onOpenApplicants?.call();
                      },
            ),
          if (att?['enabled'] == true || (att == null && _attendanceFailed && AriService.attendanceTab.value))
            OwnerOverviewRow(
              divider: true,
              icon: Icons.schedule_rounded,
              title: '오늘 근무',
              sub: att == null ? '불러오지 못했어요. 눌러서 다시 시도해 주세요.' : todayWorkLine(att),
              count: att == null ? null : '${todayWorkers(att)}명',
              onTap: att == null ? _loadPeople : widget.onOpenWork,
            ),
        ],
      ),
    );
  }

  String _liveCount() {
    final n = myJobs.where((j) => _isLive(j) && !isJobReserved(j)).length;
    return totalPages > 1 ? '$n건 이상' : '$n건';
  }

  String _liveJobsLine() {
    final waiting = myJobs.where((j) => _isLive(j) && isJobReserved(j)).length;
    if (waiting > 0) return '모집 중 · 예약 $waiting건 따로';
    return myJobs.any(_isLive) ? '모집 중' : '지금 모집 중인 공고가 없어요';
  }

  Future<void> _openMyJobs() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (ctx) => ClientHomeScreen(
          api: widget.api,
          listOnly: true,
          onOpenApplicants: widget.onOpenApplicants == null
              ? null
              : () {
                  Navigator.popUntil(ctx, (r) => r.isFirst);
                  widget.onOpenApplicants!();
                },
        ),
      ),
    );
    if (mounted) await _loadMyJobs();
  }

  // 검색 — 공고가 많을 때만 (10개 넘으면 목록이 페이지로 나뉜다)
  Widget _buildSearchBar() {
    if (totalCount < 8 && searchQuery.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: TextField(
        style: AppTextStyles.body1,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          hintText: '공고 제목·지역 검색',
          filled: true,
          fillColor: AppColors.bgMuted,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
        ),
        onChanged: (val) => setState(() => searchQuery = val),
      ),
    );
  }

  // 목록 머리 '모집 중 N건'(12-16 시안). 공개 대기 공고는 아직 알바생에게 안 보여 모집 중으로 세지 않는다
  Widget _buildFilterHeader() {
    final live = myJobs.where((j) => _isLive(j) && !isJobReserved(j)).length;
    final waiting = myJobs.where((j) => _isLive(j) && isJobReserved(j)).length;
    const gray = TextStyle(color: AppColors.textSecondary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: '모집 중인 공고 '),
              TextSpan(text: '$live건', style: gray), // 개수는 누르는 게 아니라 회색(CTA Blue)
              if (waiting > 0) TextSpan(text: ' · 예약 $waiting건', style: gray),
            ]),
            style: AppTextStyles.h2,
          ),
          if (live == 0 && waiting == 0) ...[
            const SizedBox(height: 6),
            const Text('지금 모집 중인 공고가 없어요.', style: AppTextStyles.body2),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _buildEmptyJobsState({required bool hasAnyJobs}) {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Container(
        color: AppColors.bgCard,
        child: hasAnyJobs
            ? const AppEmptyState(icon: Icons.filter_list_off_rounded, title: '조건에 맞는 공고가 없어요')
            : AppEmptyState(
              icon: Icons.post_add_rounded,
              title: '첫 공고를 올려 보세요',
              message: '공고를 올리면 근처 알바생이 지원하고, 여기서 바로 확인할 수 있어요.',
              actionLabel: '공고 올리기',
              onAction: _askPostOrAd,
            ),
      ),
    );
  }

  // ======= Pagination =======
  Widget _buildPaginationWidget() {
    if (totalPages <= 1) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 22),
      child: Column(
        children: [
          Text(
            '총 $totalCount개 공고 · $currentPage/$totalPages페이지',
            style: const TextStyle(
              fontSize: AppFontSize.meta,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _pageIconBtn(
                  Icons.first_page,
                  enabled: currentPage > 1,
                  onTap: () => _goToPage(1),
                ),
                _pageIconBtn(
                  Icons.chevron_left,
                  enabled: currentPage > 1,
                  onTap: () => _goToPage(currentPage - 1),
                ),
                ..._buildPageNumbers(),
                _pageIconBtn(
                  Icons.chevron_right,
                  enabled: currentPage < totalPages,
                  onTap: () => _goToPage(currentPage + 1),
                ),
                _pageIconBtn(
                  Icons.last_page,
                  enabled: currentPage < totalPages,
                  onTap: () => _goToPage(totalPages),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageIconBtn(
    IconData icon, {
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        width: 38,
        height: 38,
        child: IconButton(
          onPressed: enabled ? onTap : null,
          tooltip: switch (icon) {
            Icons.first_page => '첫 쪽',
            Icons.chevron_left => '이전 쪽',
            Icons.chevron_right => '다음 쪽',
            _ => '마지막 쪽',
          },
          icon: Icon(icon, size: 18),
          splashRadius: 20,
        ),
      ),
    );
  }

  List<Widget> _buildPageNumbers() {
    List<Widget> pageButtons = [];
    int startPage = (currentPage - 1).clamp(1, totalPages);
    int endPage = (currentPage + 1).clamp(1, totalPages);

    if (startPage > 1) {
      pageButtons.add(_pageNumBtn(1));
      if (startPage > 2) {
        pageButtons.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('...', style: TextStyle(color: AppColors.textTertiary)),
          ),
        );
      }
    }
    for (int i = startPage; i <= endPage; i++) {
      pageButtons.add(_pageNumBtn(i));
    }
    if (endPage < totalPages) {
      if (endPage < totalPages - 1) {
        pageButtons.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('...', style: TextStyle(color: AppColors.textTertiary)),
          ),
        );
      }
      pageButtons.add(_pageNumBtn(totalPages));
    }
    return pageButtons;
  }

  Widget _pageNumBtn(int page) {
    final isCurrent = page == currentPage;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: isCurrent ? null : () => _goToPage(page),
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isCurrent ? AppColors.primary : AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(
              color: isCurrent ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Text(
            '$page',
            style: TextStyle(
              fontSize: AppFontSize.meta,
              fontWeight: FontWeight.w800,
              color: isCurrent ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  // ======= Job Cards =======
  // ⋯ 공고 관리 — 토스형 시트(#719, job_actions_sheet.dart). 시트는 고른 값만 돌려주고 할 일은 아래 switch가 한다.
  Future<void> _openJobActions(Job job) async {
    final isClosed = job.status == 'closed';
    final reserved = isJobReserved(job);

    // 상태별 주 행동 (카드 맨 아래 줄과 같은 것)
    final (String, String)? primary =
        isClosed
            ? ('같은 조건으로 다시 올리기', 'repost')
            : reserved && !job.isPaid
            ? ('지금 공개', 'publish-now')
            : reserved
            ? ('지금 공개', 'publish-now')
            : job.isUrgent
            ? ('근처 알바생에게 긴급 호출', 'urgent-call')
            : null;

    final phoneInterview = await PhoneInterviewApi.available();
    if (!mounted) return;
    // 노출 순위 — 카드의 노출 상자 자리(12-16 홈 정리로 ⋯ 안으로). 옛 상자와 같은 조건: 공개 중·주변 공고 2개 이상
    final exp = _exposure[int.tryParse(job.id.toString())];
    final rankOk = !isClosed && !reserved && (exp?['rank'] is num) && ((exp?['total'] as num?) ?? 0) >= 2;
    final v = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => JobActionsSheet(
        job: job,
        reserved: reserved,
        live: _isLive(job),
        publishText: publishRemainText(job),
        primary: primary,
        phoneInterview: phoneInterview,
        rank: rankOk ? (exp!['rank'] as num).toInt() : null,
      ),
    );

    // 12-14 돈 퍼널 점검: ⋯ 메뉴에서 무엇을 고르는지(인재 추천·인사이트·급여 리포트 등) 우리 DB로
    ClientTrackingService.instance.track('job_menu_pick', properties: {'pick': v ?? 'close', 'job_id': job.id});
    if (v == null || !mounted) return;

    switch (v) {
      case 'phone-interview':
        final jid = int.tryParse(job.id.toString());
        if (jid != null && await showPhoneInterviewSheet(context, jid) && mounted) _toast('저장했어요.');
        break;
      case 'share':
        showJobShareSheet(context, job, from: 'menu');
        break;
      case 'edit':
        Navigator.pushNamed(context, '/edit_job', arguments: job.id);
        break;
      case 'detail':
        Navigator.pushNamed(context, '/job-detail', arguments: job);
        break;
      case 'regulars':
      case 'rescue':
        final jid = int.tryParse(job.id.toString());
        if (jid != null) Navigator.pushNamed(context, v == 'regulars' ? '/regulars' : '/job-rescue', arguments: jid);
        break;
      case 'applicants':
        FirebaseAnalytics.instance.logEvent(name: 'client_applicants_tap');
        _openApplicants(job);
        break;
      case 'insight':
        final jobId = int.tryParse(job.id.toString());
        if (jobId != null) {
          JobInsightSheet.show(context, jobId: jobId, jobTitle: job.title);
        }
        break;
      case 'publish-now':
        await _runInstant(job, 'home_menu');
        break;
      case 'repost':
        _repost(job);
        break;
      case 'wage':
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (_) => WageReportScreen(
                  category: job.category,
                  locationCity: job.locationCity,
                  payType: job.payType,
                  currentPay: int.tryParse(job.pay.replaceAll(RegExp(r'[^0-9]'), '')),
                ),
          ),
        );
        break;
      case 'recommend':
        await _openRecommendedWorkersByJobId(job.id.toString());
        break;
      case 'urgent-call':
        final prefs = await SharedPreferences.getInstance();
        final clientId = prefs.getInt('userId');
        if (clientId != null && mounted) {
          Navigator.pushNamed(
            context,
            '/nearby-workers',
            arguments: {
              'jobId': job.id,
              'clientId': clientId,
              'jobTitle': job.title,
            },
          );
        }
        break;
      case 'delete':
        FirebaseAnalytics.instance.logEvent(name: 'client_delete_tap');
        await _showDeleteConfirm(job);
        break;
      case 'ai-reply':
        await _openAriSettings(job, 'menu');
        break;
      case 'rank':
        await _openExposureSheet(job, exp!);
        break;
    }
  }

  /// 아리 설정(채팅 응대·전화) 한 화면 — 공고 카드 칩·⋯ 메뉴(12-16 대표 시안 승인)
  Future<void> _openAriSettings(Job job, String where) async {
    final id = int.tryParse(job.id.toString());
    if (id == null) return;
    ClientTrackingService.instance.track('ari_settings_open', properties: {'job_id': id, 'where': where});
    if (await showAriSettingsSheet(context, id) && mounted) {
      _toast('저장했어요.');
      _loadMyJobs();
    }
  }



  // 공고 한 줄(12-16 대표 승인 시안) — 태그·제목 → 날짜·시간 → 급여 + 지원자 버튼. 상태 칩·아리 칩·퍼뜨리기·노출 상자·숫자 칸은
  // ⋯ 공고 관리(퍼뜨리기·순위·인사이트·아리 설정)와 공고 상세로 옮겼다. 줄을 누르면 공고 상세
  Widget _buildJobCard(Job job) {
    final isClosed = !_isLive(job);
    final reserved = isJobReserved(job);
    // 근무 마지막 날이 지나서야 공개되는 공고 — '공개 대기'로 두면 정상처럼 보인다
    final publishTooLate = _publishTooLate(job);
    final when = _jobWhen(job);
    final payFull = formatJobPay(job.pay, job.payType, includeType: true);
    final payAmount = formatJobPay(job.pay, job.payType);
    final payType = payFull.substring(0, payFull.length - payAmount.length).trim();
    final tags = [
      if (job.isUrgent && !isClosed) const JobSignalBadge(label: '긴급', signal: JobSignal.time, icon: Icons.bolt_rounded),
      if (reserved && !isClosed) const JobSignalBadge(label: '예약'),
      if (isClosed && job.zeroApplicantRefunded) const JobSignalBadge(label: '이용권 환급', signal: JobSignal.money),
    ];

    final n = job.applicantCount;
    final (String, VoidCallback, bool) action = isClosed
        ? ('다시 올리기 ›', () => _repost(job), true)
        : (n > 0 ? '지원자 $n명 ›' : '지원 0명 ›', () {
            _openApplicants(job, all: true); // 기록이 실패해도 이동은 된다
            FirebaseAnalytics.instance.logEvent(name: 'client_applicants_tap');
          }, n == 0);

    return InkWell(
      onTap: () => Navigator.pushNamed(context, '/job-detail', arguments: job),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 16),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderSub))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text.rich(
                      TextSpan(children: [
                        for (final t in tags)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(padding: const EdgeInsets.only(right: 6), child: t),
                          ),
                        TextSpan(text: job.title),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3.copyWith(color: isClosed ? AppColors.textSecondary : AppColors.textPrimary),
                    ),
                  ),
                ),
                // 퍼뜨리기를 ⋯ 안에만 두면 홈에서 못 찾는다(12-16 사용성 검사) — ⋯ 시트와 같은 조건·같은 시트
                if (!isClosed && !reserved)
                  IconButton(
                    tooltip: '퍼뜨리기',
                    onPressed: () => showJobShareSheet(context, job, from: 'card'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.ios_share_rounded, size: 20, color: AppColors.textTertiary),
                  ),
                IconButton(
                  tooltip: '공고 관리',
                  onPressed: () => _openJobActions(job),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_horiz_rounded, color: AppColors.textTertiary),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 날짜·시간은 한 줄에 우겨넣지 않는다 — 줄임표가 근무 시간을 통째로 가렸다(S22 실측 11-15)
                  if (when.isNotEmpty)
                    Text(when, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body2.copyWith(fontSize: AppFontSize.button, color: AppColors.textBody)),
                  if (!isClosed && (upcomingHiring(job)?.length ?? 0) > 1)
                    InkWell(
                      onTap: () => _showHiringDays(job),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${hiringSummary(upcomingHiring(job)!)} ›',
                          style: AppTextStyles.body2.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                  else if (!isClosed && seatLine(job, _groups) != null)
                    Text(seatLine(job, _groups)!, style: AppTextStyles.body2),
                  if (reserved && !isClosed)
                    Text('${publishRemainText(job)} 공개', style: AppTextStyles.body2),
                  if (publishTooLate)
                    Row(children: [
                      const Expanded(
                        child: Text('공개 전에 근무가 끝나요',
                            style: TextStyle(color: AppColors.badgeUrgent, fontSize: AppFontSize.button, fontWeight: FontWeight.w600)),
                      ),
                      AppTextLink('지금 공개 8,900원', onPressed: () => _runInstant(job, 'home_card_late')),
                    ]),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: [
                            if (payType.isNotEmpty)
                              TextSpan(
                                text: '$payType ',
                                style: const TextStyle(fontSize: AppFontSize.body2, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                              ),
                            TextSpan(text: payAmount),
                          ]),
                          style: AppTextStyles.h3.copyWith(
                              fontSize: AppFontSize.titleLg, color: isClosed ? AppColors.textSecondary : AppColors.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CardAction(action.$1, onPressed: action.$2, gray: action.$3),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 날짜마다 몇 명 — 부족한 날을 누르면 그날 제안할 수 있는 지원자로
  Future<void> _showHiringDays(Job job) async {
    final days = upcomingHiring(job)!;
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppSheetFrame(
        title: '날짜별 인원',
        subtitle: job.title,
        bodyPadding: const EdgeInsets.only(bottom: 24),
        body: Column(
          children: [
            for (final d in days)
              AppSheetTile(
                title: shortDay(d.date),
                subtitle: hiringDayLine(d),
                trailing: d.remaining == 0
                    ? const AppStatusChip('다 찼어요', tone: AppTone.green)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (d.remaining != null) AppStatusChip('${d.remaining}명 부족', tone: AppTone.orange),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
                        ],
                      ),
                onTap: d.remaining == 0 ? null : () => Navigator.pop(ctx, d.date),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text('답변 대기는 아직 자리를 채우지 않아요. 부족한 날을 누르면 그날 제안할 수 있는 지원자를 보여 줘요.', style: AppTextStyles.body2),
            ),
          ],
        ),
      ),
    );
    if (pick != null && mounted) _openApplicants(job, all: true, day: pick);
  }

  void _repost(Job job) {
    FirebaseAnalytics.instance.logEvent(name: 'client_repost_tap');
    ClientTrackingService.instance.track('repost_tap', properties: {'job_id': job.id});
    Navigator.pushNamed(context, '/post_job', arguments: {'isRepost': true, 'existingJob': job});
  }

  Future<void> _openUrgentCall(Job job) async {
    final prefs = await SharedPreferences.getInstance();
    final cid = prefs.getInt('userId');
    if (cid == null || !mounted) return;
    Navigator.pushNamed(
      context,
      '/nearby-workers',
      arguments: {'jobId': job.id, 'clientId': cid, 'jobTitle': job.title},
    );
  }

  // ======= AppBar CTA =======
  Future<void> _goToPostJobFlow() async {
    ScreenAnalyticsService.instance.logEvent('client_post_job_tap');
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getInt('userId');
    if (!mounted) return;
    if (clientId == null) {
      _toast('로그인 정보를 확인하지 못했어요. 다시 로그인해 주세요.');
      return;
    }

    // 사업자 인증 체크 제거 — 바로 공고 등록으로.
    // 앞에 '지난 공고 / 새 공고' 선택 시트를 두었다가 뺐다(대표 10/29) — 지난 공고는 작성 1단계에서 바로 채운다
    await Navigator.pushNamed(context, '/post_job');
    if (mounted) await _loadMyJobs(page: currentPage);
  }

  /// 머리 [공고 올리기] → 바로 공고 쓰기. 12-09의 공고·광고 고르기 창은 12-14 리팩에서 없앰(광고 링크는 공고 첫 화면 아래).
  Future<void> _askPostOrAd() async {
    // 12-14 리팩: 고르기 창 없이 바로 공고 쓰기(시작 308번 중 첫 질문에서 46% 멈춤 — 앞 단계 하나 덜기). 광고·카톡은 첫 화면 아래
    ScreenAnalyticsService.instance.logEvent('client_post_choice', params: {'go': 'post_direct'});
    await _goToPostJobFlow();
  }


  // ════════════════════════════════════════════════════════
  //  홈 (2026-11) — 공고 중심. 지원자 이야기는 '지원자' 탭이 한다(대표: 둘이 겹친다).
  //  공고가 하나도 없으면 무엇을 올릴지 두 카드, 있으면 모집 중·마감 공고를 같은 카드로 펼쳐 페이지로
  // ════════════════════════════════════════════════════════
  Future<void> _loadFreeQuota() async {
    final q = await JobService.fetchFreeQuota();
    if (mounted && q != null) setState(() => freeRemaining = q.remaining);
  }

  // 근무 마지막 날이 지나서야 공개되는 공고 — 아무도 못 보고 근무일이 지나간다
  bool _publishTooLate(Job job) =>
      isJobReserved(job) && job.publishAt != null && job.endDate != null &&
      !job.publishAt!.isBefore(job.endDate!.add(const Duration(days: 1)));

  /// 공고 아래 작은 글자 링크 — 홍보 신청·안심기업 인증(12-14 리팩, 맨 위에서 내림)
  Widget _buildMinorLinks() {
    final links = [
      if (adEntryOn.value) AppTextLink('채용 홍보 신청', onPressed: _openPromotion),
      if (!isSafeCompany) AppTextLink('안심기업 인증 받기', onPressed: () => Navigator.pushNamed(context, '/edit_profile')),
    ];
    if (links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Wrap(alignment: WrapAlignment.end, spacing: 4, children: links),
    );
  }

  bool _isLive(Job j) =>
      j.status != 'closed' && (j.expiresAt == null || _toUtc(j.expiresAt).isAfter(DateTime.now().toUtc()));

  // 아이폰에는 값을 쓰지 않는다(앱 밖 웹에서 등록 — 애플 3.1.1)
  String _adPrice() => Platform.isIOS ? '' : ' · 5만 원';

  void _openPromotion() => openAds(Navigator.of(context));

  String _jobWhen(Job job) => [
    if (job.postingDays?.shortLabel ?? formatWorkDays(job.startDate, job.endDate, job.weekdays) case final d?) d,
    if (job.workingHours.replaceAll('~', '').trim().isNotEmpty) job.workingHours,
  ].join(' · ');

  /// 시범 가게는 하단 두 번째 칸이 '출퇴근'이라 공고 지도를 홈 위로 옮긴다(12-06 대표 안 A)
  Widget _mapButton() => ValueListenableBuilder<bool>(
        valueListenable: AriService.attendanceTab,
        builder: (context, att, _) => att
            ? OwnerJobMapButton(onPressed: () => Navigator.pushNamed(context, '/worker_map'))
            : const SizedBox.shrink(),
      );

  Widget _bell() => IconButton(
    tooltip: '받은 알림',
    onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotificationInboxScreen())),
    icon: const Icon(Icons.notifications_none_rounded, size: 24),
  );

  Widget _buildEmptyHome() => Scaffold(
    backgroundColor: AppColors.bgCard,
    appBar: AlbailjuAppBar(titleWidget: const AlbailjuLockup(), brand: true, actions: [_mapButton(), _bell(), const SizedBox(width: 8)]),
    body: DefaultTextStyle.merge(
      style: const TextStyle(letterSpacing: -0.3),
      child: RefreshIndicator(
      onRefresh: () async {
        await _loadFreeQuota();
        await _loadMyJobs(page: 1);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          const SizedBox(height: 20),
          Text('일할 사람이\n필요하세요?', style: AppTextStyles.h1.copyWith(height: 1.4)),
          const SizedBox(height: 10),
          Text('지원자와 이야기하고, 약속한 날의 출근까지 한곳에서 확인할 수 있어요.',
              style: AppTextStyles.body1.copyWith(color: AppColors.textBody)),
          const SizedBox(height: 20),
          AppPrimaryButton(label: '첫 공고 올리기', onPressed: _goToPostJobFlow),
          if (freeRemaining != null) ...[
            const SizedBox(height: 8),
            Text('이번 달 무료 $freeRemaining회', textAlign: TextAlign.center, style: AppTextStyles.body2),
          ],
          const SizedBox(height: 32),
          const Text('공고를 올린 다음에는', style: AppTextStyles.h3),
          const SizedBox(height: 4),
          const OwnerOverviewRow(icon: Icons.people_alt_outlined, title: '지원자를 확인해요', sub: '누가 지원했는지 보고 채팅이나 전화로 연락해요'),
          const OwnerOverviewRow(divider: true, icon: Icons.event_available_outlined, title: '근무할 날짜를 정해요', sub: '알바생이 수락한 날짜만 근무로 확정돼요'),
          if (adEntryOn.value) ...[
            const SizedBox(height: 16),
            AppRow(
              title: '광고 하기',
              subtitle: '내 공고를 알바생 홈에 30일 동안 크게 보여요${_adPrice()}',
              divider: true,
              chevron: true,
              onTap: _openPromotion,
            ),
          ],
          const SizedBox(height: 16),
          const AdBannerWidget(placement: 'app_home_owner', margin: EdgeInsets.zero),
        ],
      ),
    ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.listOnly && _loadedOnce && totalCount == 0) return _buildEmptyHome();
    final jobs = _filteredJobs();

    return Scaffold(
      backgroundColor: AppColors.bgCard, // 시안 2번: 흰 바탕 + 테두리 카드
      appBar: AlbailjuAppBar(
        title: widget.listOnly ? '내 공고' : null,
        titleWidget: widget.listOnly ? null : const AlbailjuLockup(),
        brand: !widget.listOnly,
        actions: [
          if (!widget.listOnly) _mapButton(),
          TextButton.icon(
            onPressed: _askPostOrAd,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('공고 올리기'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (!widget.listOnly) _bell(),
          const SizedBox(width: 8),
        ],
      ),
      body: DefaultTextStyle.merge(
        style: const TextStyle(letterSpacing: -0.3), // 시안 자간 — 따로 자간을 정한 제목 스타일은 그대로
        child: RefreshIndicator(
        onRefresh: () async {
            await _fetchClientProfile();
          await Future.wait([_loadSummaryData(), _loadPeople()]);
          await _loadMyJobs(page: currentPage);
        },
        child: CustomScrollView(
          slivers: [
            if (!widget.listOnly) ...[
              if (_loadedOnce)
                SliverToBoxAdapter(child: _buildTopCard())
              else if (isLoading)
                const SliverFillRemaining(child: AppSkeletonList(rows: 4))
              else
                SliverFillRemaining(
                  child: AppEmptyState(
                    icon: Icons.wifi_off_rounded,
                    title: '내 공고를 불러오지 못했어요',
                    actionLabel: '다시 불러오기',
                    onAction: _loadMyJobs,
                  ),
                ),
              if (_loadedOnce)
                const SliverToBoxAdapter(
                  child: AdBannerWidget(placement: 'app_home_owner', margin: EdgeInsets.fromLTRB(20, 18, 20, 0)),
                ),
            ] else ...[
            SliverToBoxAdapter(child: _buildFilterHeader()),
            SliverToBoxAdapter(child: _buildSearchBar()),
            if (isLoading)
              const SliverFillRemaining(child: AppSkeletonList(rows: 4))
            else if (jobs.isEmpty)
              _buildEmptyJobsState(hasAnyJobs: myJobs.isNotEmpty)
            else ...[
              _jobCards(jobs.where(_isLive).toList()),
              // 12-14 리팩: 새 소식·홍보·안심기업은 공고 아래로(맨 위는 할 일 한 칸)
              SliverToBoxAdapter(child: _buildMinorLinks()),
              if (jobs.any((j) => !_isLive(j))) ...[
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(height: 8, margin: const EdgeInsets.only(top: 28, bottom: 22), color: AppColors.bgMuted),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: Text('지난 공고', style: AppTextStyles.h3),
                      ),
                    ],
                  ),
                ),
                _jobCards(jobs.where((j) => !_isLive(j)).toList()),
              ],
              SliverToBoxAdapter(child: _buildPaginationWidget()),
            ],
            ],
            // 떠 있는 아리(58)가 마지막 카드 버튼을 덮지 않게
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
      ),
      ),
    );
  }

}


class OwnerJobMapButton extends StatelessWidget {
  final VoidCallback onPressed;
  const OwnerJobMapButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '공고 지도',
    excludeFromSemantics: true,
    child: Semantics(
      label: '공고 지도',
      button: true,
      onTap: onPressed,
      excludeSemantics: true,
      child: AppTextLink('지도', icon: Icons.location_on_outlined, onPressed: onPressed),
    ),
  );
}

/// 카드 오른쪽 연파랑 작은 버튼(지원자 보기·다시 올리기·머리 '공고 올리기'). 마감 카드면 회색
class _CardAction extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool gray;
  const _CardAction(this.label, {required this.onPressed, this.gray = false});

  @override
  Widget build(BuildContext context) {
    final fg = gray ? AppColors.textPrimary : AppColors.primaryDark;
    return AppPressScale(
      haptic: false,
      child: Material(
        color: gray ? AppColors.bgMuted : AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          onTap: onPressed,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600, color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
