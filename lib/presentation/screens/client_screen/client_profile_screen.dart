import 'dart:convert';
import 'package:iljujob/widget/app_ui.dart';
import 'package:flutter/material.dart';
import '../../../config/constants.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/services/authenticated_http_client.dart';
import '../../../config/messages.dart';
import '../../../config/app_theme.dart';
import '../../../widget/profile_view_parts.dart';

class ClientProfileScreen extends StatefulWidget {
  final int clientId; // <-- 반드시 int PK!

  /// 열린 곳에 따라 아래 버튼이 다르다(12-06 시안) — 둘 다 없으면 버튼 없음(채팅방에서 열 때).
  /// 모집 중 공고가 있으면 [onViewJobs] → [공고 보기], 없으면 [onChat] → [채팅하기].
  final VoidCallback? onViewJobs;
  final VoidCallback? onChat;
  const ClientProfileScreen({
    super.key,
    required this.clientId,
    this.onViewJobs,
    this.onChat,
  });

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  Map<String, dynamic>? profile;
  bool isLoading = true;
  bool isBlocked = false;
  @override
  void initState() {
    super.initState();
    _checkBlockStatus(); // ← 이거 추가
    _fetchProfile();
  }

  Future<void> _fetchProfile() async {
    final url = Uri.parse(
      '$baseUrl/api/client/public-profile?id=${widget.clientId}',
    );
    try {
      final response = await AuthenticatedHttpClient.get(url);
      if (response.statusCode == 200) {
        setState(() {
          profile = jsonDecode(response.body);
          isLoading = false;
        });
      } else {
        debugPrint('불러오기 실패: ${response.body}');
        if (mounted) setState(() => isLoading = false);
        _showError(Msg.server);
      }
    } catch (e) {
      debugPrint('네트워크 오류: $e');
      if (mounted) setState(() => isLoading = false);
      _showError(Msg.network);
    }
  }

  Future<void> _checkBlockStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId') ?? 0;

    final url = Uri.parse(
      '$baseUrl/api/user-block/check?userId=$userId&targetId=${widget.clientId}&targetType=client',
    );

    try {
      final response = await AuthenticatedHttpClient.get(url);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          isBlocked = data['isBlocked'] == true;
        });
      }
    } catch (e) {
      debugPrint('block status fetch failed: $e');
    }
  }

  Future<void> _toggleBlockStatus() async {
    if (!isBlocked) {
      final ok = await showAppSheet(
        context,
        title: '이 기업을 차단할까요?',
        message: '차단하면 이 기업의 공고와 채팅이 보이지 않아요.',
        confirmLabel: '차단하기',
        cancelLabel: '취소',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getInt('userId') ?? 0;

    final url = Uri.parse(
      '$baseUrl/api/user-block/${isBlocked ? 'unblock' : 'block'}',
    );
    try {
      final response = await AuthenticatedHttpClient.postJson(
        url,
        body: {
          'userId': userId,
          'targetId': widget.clientId,
          'targetType': 'client',
        },
      );

      if (response.statusCode == 200) {
        setState(() {
          isBlocked = !isBlocked;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isBlocked ? '차단했어요.' : '차단을 풀었어요.')),
        );
      } else {
        debugPrint('차단 요청 실패: ${response.body}');
        _showError(Msg.server);
      }
    } catch (e) {
      debugPrint('네트워크 오류: $e');
      _showError(Msg.network);
    }
  }

  Future<void> _showReportDialog(String targetType, int targetId) async {
    final r = await showReportSheet(
      context,
      title: '이 사용자를 신고할까요?',
      reasons: const [
        '음란하거나 부적절한 콘텐츠',
        '폭력 또는 위협적인 언행',
        '욕설/혐오/차별 표현',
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
        content: Text(
          response.statusCode == 200
              ? '신고를 접수했어요. 검토 후 24시간 이내에 조치할게요.'
              : Msg.server,
        ),
      ),
    );
  }

  String _resolveImageUrl(String? url) {
    if (url == null || url.trim().isEmpty) return '';
    return url.startsWith('http')
        ? url
        : '$baseUrl/${url.replaceFirst(RegExp(r'^/+'), '')}';
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // 신고·차단은 ⋯ 안으로 (알바생 프로필과 같게)
  void _showMoreSheet() {
    showModalBottomSheet(
      context: context,
      builder:
          (ctx) => SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppSheetHeader('더보기'),
                AppSheetTile(
                  title: '신고하기',
                  onTap: () {
                    Navigator.pop(ctx);
                    _showReportDialog('client', widget.clientId);
                  },
                ),
                AppSheetTile(
                  title: isBlocked ? '차단 풀기' : '차단하기',
                  destructive: !isBlocked,
                  onTap: () {
                    Navigator.pop(ctx);
                    _toggleBlockStatus();
                  },
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
    );
  }

  String _s(String k) => (profile![k] ?? '').toString().trim();

  // 서버가 아직 안 준 칸은 null — 그 칸만 숨긴다
  int? _int(String k) => int.tryParse('${profile![k] ?? ''}');

  List<String> _strings(String k) => [
    for (final e in (profile![k] is List ? profile![k] as List : const []))
      if (e.toString().trim().isNotEmpty) e.toString().trim(),
  ];

  /// 후기 요약 { count, topTags[], recent[] } — 칸 이름·모양이 조금 달라도 깨지지 않게 읽는다
  ({int count, List<(String, String?)> tags, List<(String, String)> recent})
  get _reviews {
    final r = profile!['reviewSummary'];
    if (r is! Map) return (count: 0, tags: const [], recent: const []);
    String pick(Map m, List<String> keys) {
      for (final k in keys) {
        final v = m[k];
        if (v != null && v.toString().trim().isNotEmpty)
          return v.toString().trim();
      }
      return '';
    }

    final tags = <(String, String?)>[];
    for (final t in (r['topTags'] is List ? r['topTags'] as List : const [])) {
      if (t is Map) {
        final name = pick(t, ['tag', 'label', 'name']);
        if (name.isNotEmpty)
          tags.add((
            name,
            pick(t, ['count', 'n']).isEmpty ? null : pick(t, ['count', 'n']),
          ));
      } else if (t.toString().trim().isNotEmpty) {
        tags.add((t.toString().trim(), null));
      }
    }
    final recent = <(String, String)>[];
    for (final e in (r['recent'] is List ? r['recent'] as List : const [])) {
      if (e is! Map) continue;
      final text = pick(e, ['comment', 'text']);
      if (text.isEmpty) continue;
      final job = pick(e, ['jobTitle', 'job_title', 'title']);
      final when =
          DateTime.tryParse(
            pick(e, ['createdAt', 'created_at', 'date']),
          )?.toLocal();
      recent.add((
        text,
        [
          if (job.isNotEmpty) job,
          if (when != null) '${when.month}월',
        ].join(' · '),
      ));
    }
    return (
      count: int.tryParse('${r['count'] ?? ''}') ?? 0,
      tags: tags,
      recent: recent.take(2).toList(),
    );
  }

  /// 위: 가게 사진·이름·안심기업·소개 한 줄 + 실제 기록(0은 숫자로 보이지 않는다)
  Widget _header() {
    final logo = _s('logo_url');
    final verified = profile!['is_certified_company'].toString() == '1';
    final company = _s('company_name');
    final desc = _s('description');
    final hired = _int('hiredCount') ?? _int('hire_count') ?? 0;
    final reviewCount = _reviews.count;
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
                backgroundImage:
                    logo.isNotEmpty
                        ? NetworkImage(_resolveImageUrl(logo))
                        : null,
                child:
                    logo.isEmpty
                        ? const Icon(
                          Icons.storefront_outlined,
                          size: 30,
                          color: AppColors.textTertiary,
                        )
                        : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      company.isEmpty ? '이름 없는 가게' : company,
                      style: AppTextStyles.h2,
                    ),
                    if (verified)
                      const JobSignalBadge(
                        label: '안심기업',
                        signal: JobSignal.trust,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              desc,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body1.copyWith(
                color: AppColors.textPrimary,
                height: 1.6,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (verified)
            const ProfileFact(
              icon: Icons.verified_user_outlined,
              text: '사업자등록증을 확인한 가게예요',
              trust: true,
            ),
          if (verified) const SizedBox(height: 6),
          ProfileFact(
            icon: hired > 0 ? Icons.people_outline_rounded : Icons.eco_outlined,
            text: hired > 0 ? '알바일주에서 알바생 $hired명을 뽑았어요' : '알바일주에서 처음 사람을 구해요',
          ),
          if (reviewCount > 0) ...[
            const SizedBox(height: 6),
            ProfileFact(
              icon: Icons.star_outline_rounded,
              text: '알바생 후기 $reviewCount개',
            ),
          ],
        ],
      ),
    );
  }

  int get _openJobs => _int('openJobsCount') ?? 0;

  Widget _locationBlock() {
    final area = _s('area');
    final works = _strings('categories');
    final open = _int('openJobsCount');
    return ProfileKvBlock(
      rows: [
        if (area.isNotEmpty)
          (
            '위치',
            Text(
              area,
              style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary),
            ),
          ),
        if (works.isNotEmpty) ('하는 일', profileTags(works)),
        if (open != null)
          (
            '모집 중',
            open > 0
                ? Text(
                  '공고 $open개',
                  style: AppTextStyles.body1.copyWith(
                    color: AppColors.textPrimary,
                  ),
                )
                : Text('지금은 없어요', style: AppTextStyles.body1),
          ),
      ],
    );
  }

  Widget _reviewBlock() {
    final r = _reviews;
    return Container(
      width: double.infinity,
      color: AppColors.bgCard,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('알바생 후기 ${r.count}', style: AppTextStyles.h3),
          if (r.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final (t, n) in r.tags) ProfileTag(t, count: n)],
            ),
          ],
          for (final (text, meta) in r.recent)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.only(top: 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.bgMuted)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: AppTextStyles.body1.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(meta, style: AppTextStyles.body2),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget? _cta() {
    if (_openJobs > 0 && widget.onViewJobs != null) {
      return AppPrimaryButton(
        label: _openJobs > 1 ? '모집 중 공고 $_openJobs개 보기' : '공고 보기',
        onPressed: widget.onViewJobs,
      );
    }
    if (_openJobs == 0 && widget.onChat != null)
      return AppPrimaryButton(label: '채팅하기', onPressed: widget.onChat);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cta = isLoading || profile == null || isBlocked ? null : _cta();
    final manager = profile == null ? '' : _s('manager_name');
    final desc = profile == null ? '' : _s('description');
    final posted = profile == null ? null : _int('job_count');
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      bottomNavigationBar: cta == null ? null : AppBottomBar(child: cta),
      appBar: AppBar(
        title: const Text('가게 정보'),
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
              ? const AppSkeletonList(rows: 4)
              : profile == null
              ? const AppEmptyState(
                icon: Icons.storefront_outlined,
                title: '가게 정보를 불러오지 못했어요',
                message: '잠시 후 다시 시도해 주세요.',
              )
              : ListView(
                padding: EdgeInsets.only(
                  bottom: 16 + MediaQuery.of(context).padding.bottom,
                ),
                children: [
                  _header(),
                  _locationBlock(),
                  if (_reviews.count > 0) _reviewBlock(),
                  ProfileMore(
                    sections: [
                      if (manager.isNotEmpty) ('담당자', profileItem(manager)),
                      if (posted != null)
                        ('지금까지 올린 공고', profileItem('$posted개')),
                      if (desc.isNotEmpty)
                        (
                          '가게 소개',
                          Text(
                            desc,
                            style: AppTextStyles.body1.copyWith(
                              color: AppColors.textPrimary,
                              height: 1.6,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
    );
  }
}
