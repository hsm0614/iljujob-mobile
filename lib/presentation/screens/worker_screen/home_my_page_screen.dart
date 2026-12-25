import 'package:iljujob/utils/profile_completeness.dart';
import 'package:iljujob/utils/store_review.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'dart:async'; // TimeoutException
import '../../../config/constants.dart'; // baseUrl
import '../../../data/services/authenticated_http_client.dart';
import '../../../data/services/screen_analytics_service.dart';

import 'edit_worker_profile_screen.dart';
import 'labor_consult_screen.dart';
import 'work_requests_screen.dart';
import 'worker_profile_screen.dart';
import '../../../config/app_theme.dart';
import '../../../widget/dev_account_switch.dart';
import '../../../config/messages.dart';
import '../../../widget/app_kit.dart';
import '../../../widget/app_ui.dart';
import '../../../widget/app_color_icons.dart';
import '../../../widget/app_toss.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import '../../../widget/app_motion.dart';

class WorkerMyPageScreen extends StatefulWidget {
  /// 정산 박스를 누르면 캘린더 탭으로 (월별 정산이 거기 있다)
  final VoidCallback? onGoCalendar;
  final VoidCallback? onGoApplied;
  const WorkerMyPageScreen({super.key, this.onGoCalendar, this.onGoApplied});

  @override
  State<WorkerMyPageScreen> createState() => _WorkerMyPageScreenState();
}

class _WorkerMyPageScreenState extends State<WorkerMyPageScreen> {
  // ===== Brand =====
  static const Color kBrandBlue = AppColors.primary;
  static const Color kBg = AppColors.bgPage;

  // ===== Profile State =====
  bool _loading = true;
  String _name = '이름 미등록';
  String _phone = ''; // 없으면 비운다 — '전화번호'라는 글자가 값처럼 보였다(11-15)
  String _imagePath = '';

  // ===== Settlement Summary =====
  bool _loadingSettle = true;
  int _settlementRequest = 0;
  int? _settledAmount; // 정산 완료
  int _pendingAmount = 0; // 정산 예정
  bool get _noMoney => _settledAmount == 0 && _pendingAmount == 0 && _completedCount != null; // 옛 서버(횟수 없음)는 그대로
  int? _completedCount; // 누적 근무 완료 수 — 옛 서버 응답엔 없다(null이면 칸을 뺀다)

  // ===== Activity Score =====
  bool _loadingScore = true;
  int _totalScore = 0;
  String _grade = 'NEW';
  int _loginScore = 0;
  int _statusUpdateScore = 0;
  int _attendanceScore = 0;
  int _responseScore = 0;
  int _cancelPenalty = 0;

  int _answerNeeded = 0; // 답을 기다리는 근무 제안 수 — 못 불러오면 숫자를 안 붙인다



  @override
  void initState() {
    super.initState();
    ScreenAnalyticsService.instance.logScreenView('worker_my_page');
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // 1) 캐시 먼저 보여주고
    await _loadCachedProfile();

    // 2) 서버로 최신 갱신(프로필 + 정산 + 활동지수)
    await Future.wait([
      _refreshProfileFromServer(),
      _refreshSettlementSummary(),
      _refreshActivityScore(),
      _refreshRequests(),
    ]);
  }

  Future<void> _refreshRequests() async {
    var n = 0;
    try {
      n = (await fetchWorkRequests()).where(needsAnswer).length;
    } catch (_) {}
    if (mounted) setState(() => _answerNeeded = n);
  }

  // =========================
  // Common helpers
  // =========================

  String _fullImageUrl(String path) {
    final p = (path).trim();
    if (p.isEmpty) return '';
    if (p.startsWith('http')) return p;
    return '$baseUrl$p';
  }

  String _formatPhone(String phone) {
    final p = phone.replaceAll(RegExp(r'\D'), '');
    if (p.length == 11)
      return '${p.substring(0, 3)}-${p.substring(3, 7)}-${p.substring(7)}';
    if (p.length == 10)
      return '${p.substring(0, 2)}-${p.substring(2, 6)}-${p.substring(6)}';
    return phone;
  }


  Future<int?> _userId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('userId');
  }

  String _pickFirstNonEmpty(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final v = (data[k] ?? '').toString().trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  int? _pickFirstInt(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final raw = data[k];
      if (raw == null) continue;
      final n = int.tryParse(raw.toString().replaceAll(',', ''));
      if (n != null) return n;
    }
    return null;
  }

  // =========================
  // Profile
  // =========================

  Future<void> _loadCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();

    final cachedName =
        [
              prefs.getString('workerName'),
              prefs.getString('userName'),
              prefs.getString('name'),
              prefs.getString('user_name'),
            ]
            .where((v) => v != null && v.trim().isNotEmpty)
            .map((e) => e!.trim())
            .toList();

    final cachedPhone = (prefs.getString('userPhone') ?? '').trim();
    final cachedImage = (prefs.getString('workerProfileImageUrl') ?? '').trim();

    if (!mounted) return;
    setState(() {
      _name = cachedName.isNotEmpty ? cachedName.first : _name;
      _phone = cachedPhone.isNotEmpty ? cachedPhone : _phone;
      _imagePath = cachedImage.isNotEmpty ? cachedImage : _imagePath;
      _loading = false;
    });
  }

  ({int percent, String? next})? _completeness;

  Future<void> _refreshProfileFromServer() async {
    try {
      final uid = await _userId();

      http.Response res;

      try {
        res = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl/api/worker/profile'),
        ).timeout(const Duration(seconds: 8));
      } on AuthSessionExpiredException {
        if (uid == null) rethrow;
        res = await http.get(Uri.parse('$baseUrl/api/worker/profile?id=$uid'));
      }

      if (res.statusCode != 200 && uid != null) {
        res = await http.get(Uri.parse('$baseUrl/api/worker/profile?id=$uid'));
      }

      if (res.statusCode != 200) return;

      final raw = jsonDecode(res.body);
      final Map<String, dynamic> data =
          (raw is Map && raw['data'] is Map)
              ? Map<String, dynamic>.from(raw['data'] as Map)
              : (raw is Map
                  ? Map<String, dynamic>.from(raw)
                  : <String, dynamic>{});

      final name = _pickFirstNonEmpty(data, [
        'name',
        'workerName',
        'worker_name',
        'userName',
        'user_name',
        'nickname',
      ]);

      final phone = _pickFirstNonEmpty(data, [
        'phone',
        'userPhone',
        'user_phone',
      ]);

      final image = _pickFirstNonEmpty(data, [
        'profile_image_url',
        'profileImageUrl',
        'profile_image',
        'imageUrl',
        'image_url',
      ]);

      final prefs = await SharedPreferences.getInstance();
      if (name.isNotEmpty) {
        await prefs.setString('workerName', name);
        await prefs.setString('userName', name);
      }
      if (phone.isNotEmpty) await prefs.setString('userPhone', phone);
      if (image.isNotEmpty)
        await prefs.setString('workerProfileImageUrl', image);

      if (!mounted) return;
      setState(() {
        if (name.isNotEmpty) _name = name;
        if (phone.isNotEmpty) _phone = phone;
        if (image.isNotEmpty) _imagePath = image;
        _completeness = profileCompleteness(data);
        _loading = false;
      });
    } catch (_) {}
  }

  // =========================
  // Settlement Summary (정산 완료/예정)
  // =========================

  Future<void> _refreshSettlementSummary() async {
    if (!mounted) return;
    final request = ++_settlementRequest;
    setState(() {
      _loadingSettle = true;
      _settledAmount = null;
      _completedCount = null;
    });

    http.Response? res;
    try {
      final uid = await _userId();

      try {
        res = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl/api/worker/settlement-summary'),
        ).timeout(const Duration(seconds: 8));
      } on AuthSessionExpiredException {
        if (uid == null) {
          debugPrint('❌ settlement-summary: no token & no userId');
          return;
        }
        res = await http
            .get(Uri.parse('$baseUrl/api/worker/settlement-summary?id=$uid'))
            .timeout(const Duration(seconds: 8));
      }

      if (res.statusCode != 200) return;

      final raw = jsonDecode(res.body);
      final Map<String, dynamic> data =
          (raw is Map && raw['data'] is Map)
              ? Map<String, dynamic>.from(raw['data'] as Map)
              : (raw is Map
                  ? Map<String, dynamic>.from(raw)
                  : <String, dynamic>{});

      final settled = _pickFirstInt(data, [
        'settledAmount',
        'completedAmount',
        'paidAmount',
        'settled',
        'completed',
        'paid',
      ]);

      final pending = _pickFirstInt(data, [
        'pendingAmount',
        'expectedAmount',
        'scheduledAmount',
        'pending',
        'expected',
        'scheduled',
      ]);

      if (!mounted || request != _settlementRequest || settled == null || pending == null) return;
      setState(() {
        _settledAmount = settled;
        _pendingAmount = pending;
        _completedCount = (data['completedCount'] as num?)?.toInt();
      });
    } on TimeoutException {
      debugPrint('⏱️ settlement-summary timeout (서버/네트워크 응답 없음)');
    } catch (e) {
      debugPrint('❌ settlement-summary error: $e');
    } finally {
      if (mounted && request == _settlementRequest) setState(() => _loadingSettle = false);
    }
  }

  // =========================
  // Activity Score
  // =========================

  Future<void> _refreshActivityScore() async {
    if (!mounted) return;
    setState(() => _loadingScore = true);
    try {
      final uid = await _userId();
      if (uid == null) return;
      final res = await http
          .get(Uri.parse('$baseUrl/api/worker/activity-score?workerId=$uid'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        setState(() {
          _totalScore = (data['total_score'] as num?)?.toInt() ?? 0;
          _grade = data['grade']?.toString() ?? 'NEW';
          _loginScore = (data['login_score'] as num?)?.toInt() ?? 0;
          _statusUpdateScore =
              (data['status_update_score'] as num?)?.toInt() ?? 0;
          _attendanceScore = (data['attendance_score'] as num?)?.toInt() ?? 0;
          _responseScore = (data['response_rate_score'] as num?)?.toInt() ?? 0;
          _cancelPenalty = (data['cancel_penalty'] as num?)?.toInt() ?? 0;
        });
        await _maybeShowGradeUp();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingScore = false);
    }
  }

  /// 등급이 오른 뒤 처음 들어왔을 때 한 번만 '자랐어요' 화면(12-07 알바생 순간들). 처음 본 등급은 기억만 한다.
  Future<void> _maybeShowGradeUp() async {
    const order = ['NEW', 'C', 'B', 'A', 'S'];
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString('iljui_seen_grade');
    if (seen == _grade) return;
    await prefs.setString('iljui_seen_grade', _grade);
    if (seen == null || order.indexOf(_grade) <= order.indexOf(seen) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _GradeUpPage(from: seen, to: _grade, score: _totalScore),
      ),
    );
    maybeRequestStoreReview(); // 등급이 오른 순간(#685)
  }

  // =========================
  // Navigation
  // =========================

  Future<void> _goEditProfile() async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const EditWorkerProfileScreen()),
    );
    await _bootstrap();
  }

  Future<void> _goPreview() async {
    final id = await _userId();
    if (id == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => WorkerProfileScreen(workerId: id, preview: true)));
  }

  Future<void> _confirmLogout() async {
    final ok = await showAppSheet(
      context,
      title: '로그아웃할까요?',
      message: '다시 로그인하면 이어서 쓸 수 있어요.',
      confirmLabel: '로그아웃',
      cancelLabel: '취소',
    );
    if (!ok) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();

    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil('/onboarding', (route) => false);
  }

  Future<void> _confirmWithdraw() async {
    final ok = await showAppSheet(
      context,
      title: '정말 탈퇴할까요?',
      message: '프로필·지원 내역·채팅이 모두 지워지고 되돌릴 수 없어요.',
      confirmLabel: '탈퇴하기',
      cancelLabel: '취소',
      destructive: true,
    );
    if (!ok) return;
    await _withdrawAccount();
  }

  Future<void> _withdrawAccount() async {
    final uid = await _userId();
    if (uid == null) {
      debugPrint('❌ withdraw: no userId');
      return;
    }

    final uri = Uri.parse('$baseUrl/api/worker/profile?id=$uid');

    try {
      final res = await AuthenticatedHttpClient.delete(
        uri,
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode != 200) {
        if (!mounted) return;
        debugPrint('탈퇴 실패 (${res.statusCode})');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(Msg.withdrawFailed)));
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();

      if (!mounted) return;
      Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamedAndRemoveUntil('/onboarding', (route) => false);
    } on TimeoutException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('서버 응답이 늦어요. 잠시 후 다시 시도해 주세요.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('탈퇴 중 오류가 발생했어요.')));
    }
  }


  // =========================
  // UI — 토스형 (#719, 대표 12-02 시안): 회색 바탕 + 흰 카드 묶음, 줄 = 색 아이콘 · 제목 · 오른쪽 굵은 값.
  // 돈 상자·신뢰도 줄·프로필 완성 상자 → '이번 달 일한 금액' 카드 하나(큰 금액 + 숫자 칸 + 다음 등급 줄)
  // =========================

  @override
  Widget build(BuildContext context) {
    final img = _fullImageUrl(_imagePath);
    final money = NumberFormat('#,###');
    final (next, _, to) = _nextGrade(_grade);
    final gradeBadge = _grade == 'NEW' ? _gradeLabel(_grade) : '$_grade ${_gradeLabel(_grade)}';
    return Scaffold(
      backgroundColor: kBg,
      body: RefreshIndicator(
        onRefresh: _bootstrap,
        color: kBrandBlue,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverAppBar(
              pinned: true,
              automaticallyImplyLeading: false,
              backgroundColor: AppColors.bgPage,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              toolbarHeight: 52,
              titleSpacing: 20,
              title: Text('마이', style: AppTextStyles.tabTitle),
            ),
            SliverList.list(
              children: [
                const SizedBox(height: 4),
                TossCard(children: [
                  InkWell(
                    onTap: _goEditProfile,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(children: [
                        img.isEmpty || _loading
                            ? AppColorIcon.person
                            : CircleAvatar(radius: 24, backgroundColor: AppColors.bgMuted, backgroundImage: NetworkImage(img)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                            if (_phone.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(_formatPhone(_phone), maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                            ],
                          ]),
                        ),
                        tossChevron,
                      ]),
                    ),
                  ),
                  // 프로필 완성 — '다음 하나만' 권한다 (자이가르닉)
                  if (_completeness case final c? when c.next != null) ...[
                    tossDivider,
                    // '17%'만 있으면 무엇의 비율인지 몰랐다 → '프로필 17%'(12-05 디자인 점수)
                    TossRow(
                      icon: c.next!.contains('사진') ? AppColorIcon.photo : AppColorIcon.person,
                      label: keepWords('${c.next} 넣기'),
                      trailing: tossValue('프로필 ${c.percent}%', color: AppColors.primary),
                      onTap: _goEditProfile,
                    ),
                  ],
                  tossDivider,
                  TossRow(icon: AppColorIcon.detail, label: '사장님에게 보이는 모습', onTap: _goPreview),
                ]),
                // 돈이 0원이면 '정산 완료 0원'이 새 근무 기록(내 활동)과 겹쳐 헷갈렸다 → 일한 횟수만(12-07 퍼널)
                TossCard(
                  title: '${DateTime.now().month}월 ${_noMoney ? '일한 기록' : '급여 참고'}',
                  action: widget.onGoCalendar == null ? null : TossHeaderLink('캘린더', onTap: widget.onGoCalendar),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                      child: _loadingSettle
                          ? const SizedBox(height: 48)
                          : _settledAmount == null
                          ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                              const Text('불러오지 못했어요'),
                              AppTextLink('다시 확인', onPressed: _refreshSettlementSummary),
                            ])
                          : _noMoney
                          ? Text('${_completedCount ?? 0}회 일했어요', style: _bigMoney)
                          : Text('${money.format(_settledAmount)}원', style: _bigMoney),
                    ),
                    // 돈 숫자 칸에 신뢰도 점수가 섞여 '150점'과 'S 최고 신뢰'의 관계가 안 보였다 → 돈은 돈끼리,
                    // 신뢰도는 점수·등급·다음 등급을 한 줄로(12-05 디자인 점수)
                    if (_settledAmount != null && !_noMoney) TossStats([
                      TossStat.text('예정 금액', '${money.format(_pendingAmount)}원'),
                      // 서버가 안 주면(옛 응답) 이 칸은 뺀다
                      if (_completedCount case final n?) TossStat.text('일한 횟수', '$n회'),
                    ]),
                    if (_settledAmount != null && !_noMoney)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                        child: Text(keepWords('수당·공제 전이에요. 실제 입금액은 사장님께 확인해 주세요.'), style: AppTextStyles.body2),
                      ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: _loadingScore ? null : _showScoreSheet,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Row(children: [
                          AppColorIcon.trust,
                          const SizedBox(width: 14),
                          Expanded(child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(_loadingScore ? '신뢰도' : '신뢰도 $_totalScore점'),
                              if (!_loadingScore) ...[
                                IntrinsicWidth(child: TossBadge(gradeBadge, tone: TossBadgeTone.blue)),
                                if (next != null) tossValue('$next까지 ${to - _totalScore}점'),
                              ],
                            ],
                          )),
                        ]),
                      ),
                    ),
                  ],
                ),
                TossCard(title: '내 근무 기록', children: [
                  TossRow(
                    icon: AppColorIcon.terms,
                    label: '근무 제안과 계약서',
                    trailing: _answerNeeded == 0 ? null : TossBadge('답변 필요 $_answerNeeded', tone: TossBadgeTone.orange),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkRequestsScreen()));
                      _refreshRequests();
                    },
                  ),
                  if (widget.onGoCalendar != null)
                    TossRow(icon: AppColorIcon.clock, label: '출퇴근 기록', onTap: widget.onGoCalendar),
                ]),
                TossCard(title: '내 알바', children: [
                  if (widget.onGoApplied != null)
                    TossRow(icon: AppColorIcon.applicants, label: '지원 내역', onTap: widget.onGoApplied),
                  TossRow(icon: AppColorIcon.bookmark, label: '관심 공고', onTap: () => Navigator.pushNamed(context, '/bookmarked-jobs')),
                  TossRow(icon: AppColorIcon.notice, label: '알림 설정', onTap: () => Navigator.pushNamed(context, '/notifications')),
                  const AiConsentRow(), // 외부 AI 사용 켜기·끄기(12-08 Apple 5.1.2(i))
                ]),
                TossCard(title: '도움', children: [
                  TossRow(
                    icon: AppColorIcon.labor,
                    label: 'AI 노무 상담',
                    trailing: tossValue('임금·주휴수당', color: AppColors.primary),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LaborConsultScreen())),
                  ),
                  TossRow(icon: AppColorIcon.support, label: '고객센터', onTap: () => Navigator.pushNamed(context, '/support')),
                  TossRow(icon: AppColorIcon.announce, label: '공지사항', onTap: () => Navigator.pushNamed(context, '/notices')),
                  TossRow(icon: AppColorIcon.event, label: '이벤트', onTap: () => Navigator.pushNamed(context, '/events')),
                ]),
                TossCard(title: '안전', children: [
                  TossRow(icon: AppColorIcon.report, label: '신고 내역', onTap: () => Navigator.pushNamed(context, '/report-history')),
                  TossRow(icon: AppColorIcon.block, label: '차단한 사용자', onTap: () => Navigator.pushNamed(context, '/blocked-users')),
                ]),
                TossCard(children: [
                  TossRow(icon: AppColorIcon.terms, label: '약관 및 정책', onTap: () => Navigator.pushNamed(context, '/terms-list')),
                  const AppBizInfoRow(),
                ]),
                const DevAccountSwitchButton(),
                // 계정 행동은 실수로 누르기 쉬운 빨간 줄 대신 맨 아래 작은 글자로 (토스·당근 공통)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppTextLink('로그아웃', gray: true, onPressed: _confirmLogout),
                      const Text('|', style: AppTextStyles.caption),
                      AppTextLink('회원 탈퇴', gray: true, onPressed: _confirmWithdraw),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showScoreSheet() {
    ScreenAnalyticsService.instance.logEvent('trust_screen_view', params: {'score': _totalScore, 'grade': _grade});
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => _ScoreDetailSheet(
            score: _totalScore,
            grade: _grade,
            loginScore: _loginScore,
            statusUpdateScore: _statusUpdateScore,
            attendanceScore: _attendanceScore,
            responseScore: _responseScore,
            cancelPenalty: _cancelPenalty,
          ),
    );
  }
}

/* --------------------------- 신뢰도 --------------------------- */

// 등급 기준은 CLAUDE.md·서버와 같다: NEW <20 · C 20~39 · B 40~69 · A 70~99 · S 100+
// (전엔 진행 바만 30/60/100/150을 써서 'B 55점 → A까지 45점'처럼 틀리게 나왔다)
Color _gradeColor(String grade) => switch (grade) {
  'S' => AppColors.gradeS,
  'A' => AppColors.gradeA,
  'B' => AppColors.gradeB,
  _ => AppColors.textSecondary,
};

String _gradeLabel(String grade) => switch (grade) {
  'S' => '최고 신뢰',
  'A' => '높은 신뢰',
  'B' => '보통',
  'C' => '낮음',
  _ => '새로 온 알바생',
};

/// (다음 등급, 현재 구간 시작, 다음 등급 점수). S면 다음 등급 없음
(String?, int, int) _nextGrade(String grade) => switch (grade) {
  'NEW' => ('C', 0, 20),
  'C' => ('B', 20, 40),
  'B' => ('A', 40, 70),
  'A' => ('S', 70, 100),
  _ => (null, 100, 100),
};

class _ScoreDetailSheet extends StatelessWidget {
  final int score;
  final String grade;
  final int loginScore;
  final int statusUpdateScore;
  final int attendanceScore;
  final int responseScore;
  final int cancelPenalty;

  const _ScoreDetailSheet({
    required this.score,
    required this.grade,
    required this.loginScore,
    required this.statusUpdateScore,
    required this.attendanceScore,
    required this.responseScore,
    required this.cancelPenalty,
  });

  @override
  Widget build(BuildContext context) {
    final color = _gradeColor(grade);
    return AppSheetFrame(
      title: '내 신뢰도 $score점',
      body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '점수가 높을수록 사장님 긴급 호출 후보 목록 위쪽에 보여요.',
              style: AppTextStyles.body2,
            ),
            const SizedBox(height: 20),
            _DetailRow('앱 접속', '하루 한 번 열면 +1점', loginScore),
            _DetailRow('활동', '공고 보기·관심 공고·채팅', statusUpdateScore),
            _DetailRow('응답', '긴급 호출에 답하면 오르고, 안 하면 내려가요', responseScore),
            _DetailRow('출근', '출근 확정 후 실제 출근하면 +10점', attendanceScore),
            _DetailRow(
              '취소·노쇼',
              '확정 후 취소 -15점 · 노쇼 -30점',
              0,
              // 서버 cancel_penalty는 점수가 아니라 횟수다(12-16) — '-1점'으로 보였다
              value: cancelPenalty > 0 ? '$cancelPenalty회' : '없음',
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.bgMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                children: [
                  for (final (g, range) in const [
                    ('S', '100점 이상'),
                    ('A', '70 ~ 99점'),
                    ('B', '40 ~ 69점'),
                    ('C', '20 ~ 39점'),
                    ('NEW', '20점 미만'),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(
                              g,
                              style: AppTextStyles.captionBold.copyWith(
                                fontSize: AppFontSize.body2,
                                color: _gradeColor(g),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              range,
                              style: AppTextStyles.body2.copyWith(
                                color:
                                    g == grade
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary,
                                fontWeight:
                                    g == grade
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                              ),
                            ),
                          ),
                          if (g == grade)
                            Text(
                              '지금',
                              style: AppTextStyles.captionBold.copyWith(
                                color: color,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String desc;
  final int score;
  final String? value; // 점수 대신 보일 글(횟수 등)
  const _DetailRow(this.label, this.desc, this.score, {this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTextStyles.body1),
                Text(desc, style: AppTextStyles.body2),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value ?? (score < 0 ? '$score점' : '+$score점'),
            style: AppTextStyles.jobTitle.copyWith(
              color: score < 0 || (value != null && value != '없음') ? AppColors.error : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}


const _bigMoney = TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.textPrimary, letterSpacing: -0.6);

/// 등급 오름 1회 화면 — 머리 위 새싹이 다음 단계로 자라고 깡충, 다음 단계까지 막대
class _GradeUpPage extends StatefulWidget {
  final String from;
  final String to;
  final int score;
  const _GradeUpPage({required this.from, required this.to, required this.score});

  @override
  State<_GradeUpPage> createState() => _GradeUpPageState();
}

class _GradeUpPageState extends State<_GradeUpPage> {
  bool _grown = false;
  static int _rank(String g) => const ['NEW', 'C', 'B', 'A', 'S'].indexOf(g);

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _grown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = _grown ? widget.to : widget.from;
    final (next, start, end) = _nextGrade(widget.to);
    Widget chip(String grade) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(AppRadius.full)),
      child: Text(
        '$grade ${IljuiGrade.stageName(grade)}',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF047857)),
      ),
    );
    return Scaffold(
      backgroundColor: AppColors.bgCard,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Iljui(
                key: ValueKey(g),
                size: 150,
                mood: IljuiMood.happy,
                stage: iljuiStageOf(g),
                motion: _grown ? IljuiMotion.jump : IljuiMotion.none,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  chip(widget.from),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.textTertiary),
                  ),
                  chip(widget.to),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                _rank(widget.to) - _rank(widget.from) > 1 ? '쑥 자랐어요!' : '한 단계 자랐어요!',
                style: AppTextStyles.h1,
              ),
              const SizedBox(height: 6),
              Text(
                '꾸준히 일하고 답해 준 덕분이에요.',
                style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
              ),
              if (next != null) ...[
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: AppColors.border, width: 1.5),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text('${IljuiGrade.stageName(next)}까지', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                          const Spacer(),
                          Text('${end - widget.score}점 더', style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: ((widget.score - start) / (end - start)).clamp(0, 1).toDouble()),
                          duration: AppMotion.draw,
                          curve: AppMotion.out,
                          builder: (_, v, __) => LinearProgressIndicator(
                            value: v,
                            minHeight: 10,
                            backgroundColor: AppColors.bgMuted,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Spacer(flex: 3),
              AppPrimaryButton(height: 54, onPressed: () => Navigator.pop(context), label: '좋아요'),
            ],
          ),
        ),
      ),
    );
  }
}
