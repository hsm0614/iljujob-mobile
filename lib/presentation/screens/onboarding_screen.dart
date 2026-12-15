import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/models/job.dart';
import '../../data/services/job_service.dart';
import '../../data/services/screen_analytics_service.dart';
import '../../utils/pay_display.dart';
import '../../widget/job_list_tile.dart' show JobCategoryIcon;
import 'worker_screen/job_detail_screen.dart';
import 'package:iljujob/widget/app_kit.dart';
import '../../widget/dev_account_switch.dart';
import 'package:iljujob/config/app_theme.dart';
import '../../widget/app_ui.dart';
import 'worker_screen/home_main_screen.dart';
import 'signup_client_screen/signup_client_choice_screen.dart';

// 시안 BQvB3zzVYLBcMNbGP6Kznk 1번: 역할 두 줄이 주인공, '공고 먼저 보기'는 아래 글자 링크.
// 예전엔 '공고 먼저 보기'가 가장 큰 파란 버튼이라 가입보다 먼저 눈에 들어왔다.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.previewForTest});

  /// 테스트용: 넘기면 네트워크·위치 없이 이 미리보기를 바로 그린다.
  @visibleForTesting
  final ({int total, int today, List<Job> top, bool near, bool capped})?
  previewForTest;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  ({int total, int today, List<Job> top, bool near, bool capped})? _preview;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.previewForTest != null) {
      _preview = widget.previewForTest;
      return;
    }
    _loadPreview();
  }

  // 권한은 묻지 않는다 — 이미 허용된 기기만 마지막 위치를 쓰고, 아니면 전국 기준
  Future<void> _loadPreview() async {
    double? lat, lng;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getLastKnownPosition();
        lat = pos?.latitude;
        lng = pos?.longitude;
      }
    } catch (_) {
      lat = lng = null;
    }
    try {
      // 토큰 없이 부른다 — 옛 토큰이 401로 세션을 지우면 안 된다
      final jobs = await JobService.fetchJobs(
        lat: lat,
        lng: lng,
        radiusKm: 10,
        authenticated: false,
      );
      final p = onboardingPreview(
        jobs,
        DateTime.now().toUtc(),
        lat: lat,
        lng: lng,
      );
      if (!mounted || p.total == 0) return;
      final a = ScreenAnalyticsService.instance;
      a.logScreenView('onboarding_preview'); // 비회원도 설치 id로 남는다
      a.logEvent(
        'onboarding_preview_view',
        params: {'total': p.total, 'today': p.today},
      );
      setState(
        () =>
            _preview = (
              total: p.total,
              today: p.today,
              top: p.top,
              near: lat != null && lng != null,
              capped: jobs.length >= 50,
            ),
      );
    } catch (_) {} // 실패하면 카드를 그리지 않는다
  }

  Future<void> _tapJob(Job j) async {
    if (_busy) return;
    _busy = true;
    try {
      final a = ScreenAnalyticsService.instance;
      a.logScreenView('onboarding_preview_tap'); // 비회원은 이 경로만 남는다
      a.logEvent('onboarding_preview_tap', params: {'job_id': j.id});
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(JobDetailScreen.pendingApplyJobKey, j.id);
      } catch (_) {} // 저장 실패해도 가입으로는 보낸다
      if (!mounted) return;
      await Navigator.pushNamed(context, '/signup-choice');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final textScaler = MediaQuery.of(
      context,
    ).textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 1.2);

    return Scaffold(
      backgroundColor: AppColors.bgCard,
      body: SafeArea(
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: LayoutBuilder(
            builder:
                (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height:
                                  size.height *
                                  (_preview == null ? 0.08 : 0.04),
                            ),
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: AlbailjuLockup(height: 40),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '필요한 날만 일하고,\n필요한 날만 뽑아요',
                              style: AppTextStyles.h2.copyWith(
                                fontSize: AppFontSize.h1,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '하루부터 장기까지, 내게 맞는 일자리',
                              style: AppTextStyles.body1.copyWith(
                                color: AppColors.textBody,
                              ),
                            ),
                            SizedBox(height: size.height * 0.03),
                            if (_preview != null) ...[
                              _PreviewCard(preview: _preview!, onTap: _tapJob),
                              SizedBox(height: size.height * 0.03),
                            ],
                            Text(
                              '어떻게 쓰실 건가요?',
                              style: AppTextStyles.body1.copyWith(
                                color: AppColors.textBody,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _RoleRow(
                              title: '일자리를 찾아요',
                              subtitle: '내 근처 일급·주급 공고 보고 지원',
                              onTap:
                                  () => Navigator.pushNamed(
                                    context,
                                    '/signup-choice',
                                  ),
                            ),
                            const SizedBox(height: 10),
                            _RoleRow(
                              title: '사람을 구해요',
                              subtitle: '공고 올리고 지원자와 바로 채팅',
                              onTap:
                                  () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) =>
                                              const SignupClientChoiceScreen(),
                                    ),
                                  ),
                            ),
                            const DevAccountSwitchButton(),
                            const Spacer(),
                            Center(
                              child: AppTextLink(
                                '가입 없이 공고 먼저 볼게요',
                                gray: true,
                                onPressed:
                                    () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const HomeMainScreen(),
                                      ),
                                    ),
                              ),
                            ),
                            const Text(
                              '지원할 때 가입해도 돼요',
                              style: AppTextStyles.caption,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

class _RoleRow extends StatelessWidget {
  const _RoleRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      child: AppPressScale(
        child: Material(
          color: AppColors.bgCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            side: const BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 84),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.h3),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            style: AppTextStyles.body1.copyWith(
                              color: AppColors.textBody,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.preview, required this.onTap});
  final ({int total, int today, List<Job> top, bool near, bool capped}) preview;
  final void Function(Job) onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '지금 ${preview.near ? '근처' : '새'} 공고 ${preview.total}${preview.capped ? '개 이상' : '개'} · 오늘 시작 ${preview.today}${preview.capped ? '개 이상' : '개'}',
            style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
          ),
          for (final j in preview.top)
            InkWell(
              onTap: () => onTap(j),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    JobCategoryIcon(category: j.category, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatJobPay(j.pay, j.payType, includeType: true),
                            style: AppTextStyles.jobPayHero,
                          ),
                          Text(
                            j.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body2.copyWith(
                              color: AppColors.textBody,
                            ),
                          ),
                          Text(j.workingHours, style: AppTextStyles.caption),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _fieldWords = ['건설', '현장', '공장', '생산', '단순노무'];

/// 첫 화면 미리보기: 모집 중 공고 수·오늘 시작 수·보여줄 2개.
/// 위치가 있으면 10km 안(전국 공고 제외)만 세고 가까운 순, 없으면 전국·최신순.
/// 건설·현장류는 평균 지원 0.5명이라 첫인상에서 뒤로 미룬다.
({int total, int today, List<Job> top}) onboardingPreview(
  List<Job> jobs,
  DateTime nowUtc, {
  double? lat,
  double? lng,
}) {
  final kst = nowUtc.add(const Duration(hours: 9));
  final today = DateTime.utc(
    kst.year,
    kst.month,
    kst.day,
  ).subtract(const Duration(hours: 9)); // pickSoonNearbyJobs와 같은 KST 자정
  final tomorrow = today.add(const Duration(days: 1));
  final hasLoc = lat != null && lng != null;
  final picks = <(Job, double?)>[];
  for (final j in jobs) {
    if (j.status == 'closed' || j.status == 'deleted') continue;
    final expired = j.expiresAt != null && !j.expiresAt!.isAfter(nowUtc);
    final scheduled = j.publishAt != null && j.publishAt!.isAfter(nowUtc);
    if (expired || scheduled) continue;
    double? km;
    if (hasLoc) {
      if (j.isNationwide) continue;
      km = j.distanceKmFrom(lat, lng);
      if (km == null || km > 10) continue;
    }
    picks.add((j, km));
  }
  bool field(Job j) => _fieldWords.any(j.category.contains);
  int byNew(Job a, Job b) =>
      (b.postedAtUtc ?? DateTime(0)).compareTo(a.postedAtUtc ?? DateTime(0));
  picks.sort((a, b) {
    final f = (field(a.$1) ? 1 : 0) - (field(b.$1) ? 1 : 0);
    if (f != 0) return f;
    return hasLoc ? a.$2!.compareTo(b.$2!) : byNew(a.$1, b.$1);
  });
  final todayCount =
      picks.where((p) {
        final s = p.$1.startDate;
        return s != null && !s.isBefore(today) && s.isBefore(tomorrow);
      }).length;
  return (
    total: picks.length,
    today: todayCount,
    top: [for (final p in picks.take(2)) p.$1],
  );
}
