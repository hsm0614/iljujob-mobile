import 'package:flutter/material.dart';
import 'dart:convert';
import '../../../config/constants.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../config/messages.dart';
import '../../../config/app_theme.dart';
import '../../../widget/app_ui.dart';
import '../../../widget/profile_view_parts.dart';
import '../../../utils/profile_completeness.dart';

class WorkerProfileScreen extends StatefulWidget {
  final int workerId;

  /// 열린 곳에 따라 아래 버튼이 다르다(12-06 시안) — 둘 다 없으면 버튼 없음.
  /// · 지원자 관리: [onHire] → [이 사람 쓸게요] (근무 제안 시트)
  /// · 주변·추천: [onChat] → [채팅하기]
  /// · 채팅방 '프로필 보기': 둘 다 안 넘긴다(뒤로 가면 그 채팅이다)
  final VoidCallback? onHire;
  final VoidCallback? onChat;

  const WorkerProfileScreen({
    super.key,
    required this.workerId,
    this.onHire,
    this.onChat,
  });

  @override
  State<WorkerProfileScreen> createState() => _WorkerProfileScreenState();
}

class _WorkerProfileScreenState extends State<WorkerProfileScreen> {
  Map<String, dynamic>? profile;
  List<Map<String, dynamic>> experiences = [];
  List<Map<String, dynamic>> licenses = [];
  bool isLoading = true;
  bool isBlocked = false;

  /// 이력서 열람 동의 여부 (워커가 프로필에서 체크한 값)
  bool canViewResume = false;

  int _activityScore = 0;

  @override
  void initState() {
    super.initState();
    _fetchProfile(widget.workerId);
  }

  /// 서버에서 내려오는 열람 동의 플래그 파싱
  bool _parseResumeFlag(dynamic flag) {
    if (flag == null) return false;
    if (flag is bool) return flag;
    if (flag is num) return flag == 1;

    if (flag is String) {
      final upper = flag.toUpperCase();
      return upper == '1' || upper == 'Y' || upper == 'YES' || upper == 'TRUE';
    }
    return false;
  }

  Future<void> _fetchProfile(int workerId) async {
    // 토큰을 붙인다 — 서버가 이력서 열람 동의를 요청자 기준으로 판정하고, 토큰 없으면 이름을 가려 보낸다
    Future<dynamic> getJson(String path) async {
      try {
        final res = await AuthenticatedHttpClient.get(
          Uri.parse('$baseUrl$path'),
        );
        return res.statusCode == 200 ? jsonDecode(res.body) : null;
      } catch (_) {
        return null;
      }
    }

    final r = await Future.wait([
      getJson('/api/worker/profile?id=$workerId'),
      getJson('/api/worker/experiences?workerId=$workerId'),
      getJson('/api/worker/licenses?workerId=$workerId'),
      getJson('/api/worker/activity-score?workerId=$workerId'),
    ]);
    if (!mounted) return;
    setState(() {
      if (r[0] is Map) {
        profile = Map<String, dynamic>.from(r[0]);
        canViewResume = _parseResumeFlag(profile!['resume_consent']);
      }
      if (r[1] is List) experiences = List<Map<String, dynamic>>.from(r[1]);
      if (r[2] is List) licenses = List<Map<String, dynamic>>.from(r[2]);
      if (r[3] is Map) {
        _activityScore = (r[3]['total_score'] as num?)?.toInt() ?? 0;
      }
      isLoading = false;
    });
  }

  // 성별은 남에게 보이지 않는다(12-06 대표). 나이는 [더 보기] 안에만.
  String? get _age {
    final y = int.tryParse(
      (profile?['birth_year'] ?? '')
          .toString()
          .padRight(4)
          .substring(0, 4)
          .trim(),
    );
    return y != null && y > 1900 ? '${DateTime.now().year - y}세' : null;
  }

  Future<void> _block(String targetType, int targetId) async {
    if (isBlocked) return;
    final ok = await showAppSheet(
      context,
      title: '이 알바생을 차단할까요?',
      message: '차단하면 채팅과 지원을 더 주고받을 수 없어요.',
      confirmLabel: '차단하기',
      cancelLabel: '취소',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final response = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/user-block/block'),
      body: {
        'userId': prefs.getInt('userId') ?? 0,
        'targetId': targetId,
        'targetType': targetType,
      },
    );
    if (!mounted) return;
    if (response.statusCode == 200) setState(() => isBlocked = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(response.statusCode == 200 ? '차단했어요.' : Msg.server),
      ),
    );
  }

  // 신고·차단은 자주 쓰는 게 아니다 — 앱바에 빨간 신고·검정 차단 아이콘이 늘 떠 있던 것을 ⋯ 하나로
  void _showMoreSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder:
          (ctx) => AppSheetFrame(
            title: '더보기',
            bodyPadding: const EdgeInsets.only(top: 4, bottom: 30),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSheetTile(
                  title: '신고하기',
                  onTap: () {
                    Navigator.pop(ctx);
                    _showReportDialog('worker', widget.workerId);
                  },
                ),
                AppSheetTile(
                  title: isBlocked ? '차단한 알바생이에요' : '차단하기',
                  destructive: !isBlocked,
                  onTap:
                      isBlocked
                          ? null
                          : () {
                            Navigator.pop(ctx);
                            _block('worker', widget.workerId);
                          },
                ),
              ],
            ),
          ),
    );
  }

  Future<void> _showReportDialog(String targetType, int targetId) async {
    final r = await showReportSheet(
      context,
      title: '이 사용자를 신고할까요?',
      reasons: const [
        '음란물 또는 불쾌한 콘텐츠',
        '폭력성 또는 위협적인 언행',
        '욕설/혐오 발언/차별',
        '허위 정보 또는 사기 의심',
        '기타',
      ],
    );
    if (r == null || !mounted) return;

    final prefs = await SharedPreferences.getInstance();
    final reporterId = prefs.getInt('userId') ?? 0;
    final reporterType = prefs.getString('userType');

    final response = await AuthenticatedHttpClient.postJson(
      Uri.parse('$baseUrl/api/user-report'),
      body: {
        'reporterId': reporterId,
        if (reporterType != null && reporterType.isNotEmpty)
          'reporterType': reporterType,
        'targetId': targetId,
        'targetType': targetType,
        'reasonCategory': r.reason,
        'reasonDetail': r.detail,
      },
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(response.statusCode == 200 ? '신고를 접수했어요.' : Msg.server),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cta =
        isLoading || isBlocked || profile == null
            ? null
            : widget.onHire != null
            ? AppPrimaryButton(label: '이 사람 쓸게요', onPressed: widget.onHire)
            : widget.onChat != null
            ? AppPrimaryButton(label: '채팅하기', onPressed: widget.onChat)
            : null;
    return Scaffold(
      bottomNavigationBar: cta == null ? null : AppBottomBar(child: cta),
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('알바생 프로필'),
        actions: [
          IconButton(
            tooltip: '신고·차단',
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: _showMoreSheet,
          ),
        ],
      ),
      body:
          isLoading
              ? const AppSkeletonList(rows: 3, avatar: true)
              : profile == null
              ? AppEmptyState(
                icon: Icons.person_off_outlined,
                title: '프로필을 불러오지 못했어요',
                message: '잠시 후 다시 시도해 주세요.',
                actionLabel: '다시 시도',
                onAction: () {
                  setState(() => isLoading = true);
                  _fetchProfile(widget.workerId);
                },
              )
              : ListView(
                padding: EdgeInsets.only(
                  bottom: 16 + MediaQuery.of(context).padding.bottom,
                ),
                children: [_header(), ..._body()],
              ),
    );
  }

  String _s(String k) => (profile![k] ?? '').toString().trim();

  // '물류,기타'·'["토","일"]' 같은 목록 문자열을 리스트로
  List<String> _list(String k) =>
      _s(k)
          .replaceAll(RegExp(r'[\[\]"]'), '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && e != 'null')
          .toList();

  /// 위: 사진·이름·자기소개 + 실제 기록 세 줄(숫자 상자 없음)
  Widget _header() {
    final img = _s('profile_image_url');
    final completed = int.tryParse('${profile!['completed_count'] ?? 0}') ?? 0;
    final good = int.tryParse('${profile!['eval_good'] ?? 0}') ?? 0;
    final intro = canViewResume ? _s('introduction') : '';
    final percent = profileCompleteness(profile!).percent;
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: AppColors.bgMuted,
                backgroundImage: img.isNotEmpty ? NetworkImage(img) : null,
                child:
                    img.isEmpty
                        ? const Icon(
                          Icons.person_rounded,
                          size: 32,
                          color: AppColors.textTertiary,
                        )
                        : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Row(
                  children: [
                    // 지원한 사장님에겐 이미 공개된 이름 — 가리면 기계 같았다(토큰 없는 조회는 서버가 가린다)
                    Flexible(
                      child: Text(
                        _s('name'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppGradeBadge(score: _activityScore),
                  ],
                ),
              ),
            ],
          ),
          if (intro.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              intro,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body1.copyWith(
                color: AppColors.textPrimary,
                height: 1.6,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (good > 0)
            ProfileFact(
              icon: Icons.favorite_border_rounded,
              text: '사장님 $good명이 또 부르고 싶대요',
              trust: true,
            ),
          const SizedBox(height: 6),
          ProfileFact(
            icon: Icons.work_outline_rounded,
            text: completed > 0 ? '알바일주에서 $completed번 일했어요' : '알바일주 첫 근무 전이에요',
          ),
          const SizedBox(height: 6),
          // 이력서를 공개하지 않은 사람은 칸이 안 내려와 낮게 나오므로 보이지 않는다
          if (canViewResume)
            ProfileFact(
              icon: Icons.person_outline_rounded,
              text: '프로필 $percent% 채웠어요',
              meter: percent / 100,
            ),
        ],
      ),
    );
  }

  /// 하고 싶은 일 → 일할 수 있는 날 → 경력(수정 화면 순서) 한 판 + [더 보기]
  List<Widget> _body() {
    const week = ['월', '화', '수', '목', '금', '토', '일'];
    final rawDays = _list('available_days');
    // 글자로: 토·일 (서버가 '토요일'로 줘도 첫 글자로 맞춘다)
    final days = [
      for (final d in week)
        if (rawDays.any((x) => x.startsWith(d))) d,
    ].join('·');
    final work = canViewResume ? _list('desired_work') : <String>[];
    final times = _s('available_times');
    final expSummary =
        experiences.isEmpty
            ? ''
            : '${(experiences.first['place'] ?? '').toString().trim()}${experiences.length > 1 ? ' 외 ${experiences.length - 1}곳' : ''}';
    final strengths = [..._list('strengths'), ..._list('traits')];
    final history = (profile!['work_history'] as List?) ?? const [];

    String md(String ymd) {
      final d = DateTime.tryParse(ymd);
      return d == null ? '' : '${d.month}월 ${d.day}일';
    }

    final rows = <(String, Widget)>[
      if (canViewResume) ...[
        if (work.isNotEmpty) ('하고 싶은 일', profileTags(work)),
        if (days.isNotEmpty)
          (
            '일할 수 있는 날',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  days,
                  style: AppTextStyles.body1.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                if (times.isNotEmpty)
                  Text(
                    times,
                    style: AppTextStyles.body2.copyWith(fontSize: 14),
                  ),
              ],
            ),
          ),
        if (expSummary.isNotEmpty)
          (
            '경력',
            Text(
              expSummary,
              style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary),
            ),
          ),
      ],
    ];
    final more = <(String, Widget)>[
      if (_age != null) ('나이', profileItem(_age!)),
      if (canViewResume && strengths.isNotEmpty)
        ('잘하는 점', profileTags(strengths)),
      if (canViewResume && experiences.isNotEmpty)
        (
          '경력',
          Column(
            children: [
              for (final e in experiences)
                profileItem(
                  [e['place'], e['description']]
                      .where((x) => (x ?? '').toString().trim().isNotEmpty)
                      .join(' · '),
                  (e['duration'] ?? '').toString(),
                ),
            ],
          ),
        ),
      if (canViewResume && licenses.isNotEmpty)
        (
          '자격증',
          Column(
            children: [
              for (final l in licenses)
                profileItem(
                  (l['name'] ?? '').toString(),
                  (l['issued_at'] ?? '').toString(),
                ),
            ],
          ),
        ),
      if (history.isNotEmpty)
        (
          '알바일주에서 한 일',
          Column(
            children: [
              for (final h in history)
                profileItem(
                  (h['title'] ?? '').toString(),
                  md((h['work_date'] ?? '').toString()),
                ),
            ],
          ),
        ),
      if (_lastActive() case final a?) ('최근 접속', profileItem(a)),
    ];
    return [
      ProfileKvBlock(
        rows: rows,
        empty: ProfileEmptyBox(
          canViewResume
              ? '아직 하고 싶은 일·일할 수 있는 날을 적지 않았어요.\n${widget.onHire != null ? '쓰기 전에 ' : ''}채팅에서 물어보세요.'
              : '이력서를 공개하지 않은 알바생이에요.\n채팅에서 물어보세요.',
        ),
      ),
      ProfileMore(sections: more),
    ];
  }

  String? _lastActive() {
    final t =
        DateTime.tryParse('${profile!['last_active_at'] ?? ''}')?.toLocal();
    if (t == null) return null;
    final d = DateTime.now().difference(t).inDays;
    if (d <= 0) return '오늘 접속';
    if (d < 30) return '$d일 전 접속';
    return '한 달 넘게 접속 안 함';
  }
}
