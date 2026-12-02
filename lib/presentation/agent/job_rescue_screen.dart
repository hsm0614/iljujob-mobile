import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/app_theme.dart';
import '../../data/services/agent_service.dart';
import '../../data/services/screen_analytics_service.dart';
import '../../widget/app_ui.dart';

/// 일주 매니저 2호: 지원 0명 공고 — 원인과 고친 안, [이대로 고치기] 한 번 (2026-11-12)
class JobRescueScreen extends StatefulWidget {
  final int jobId;
  const JobRescueScreen({super.key, required this.jobId});

  @override
  State<JobRescueScreen> createState() => _JobRescueScreenState();
}

class _JobRescueScreenState extends State<JobRescueScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _saving = false;
  bool _usePay = true;
  bool _useRewrite = true;
  bool _decided = false; // 고쳤거나 [그냥 둘게요] — 아니면 나갈 때 dismiss로 센다

  void _log(String name, [Map<String, Object?>? extra]) =>
      ScreenAnalyticsService.instance.logEvent(name, params: {'job_id': widget.jobId, ...?extra});

  @override
  void dispose() {
    if (!_decided && _data != null) _log('job_revive_dismiss', {'via': 'back'});
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await AgentService.jobRescue(widget.jobId);
      if (mounted) setState(() => _data = d);
      _log('job_revive_view', {'has_rewrite': d['rewrite'] != null ? 1 : 0, 'rank': (d['exposure'] as Map?)?['rank']});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  List<Map<String, dynamic>> get _diagnoses => (_data?['diagnoses'] as List? ?? []).cast<Map<String, dynamic>>();
  int? get _suggestedPay {
    for (final d in _diagnoses) {
      final a = d['action'];
      if (a is Map && a['type'] == 'raise_pay') return (a['pay'] as num?)?.toInt();
    }
    return null;
  }

  String? get _rewrite => _data?['rewrite'] as String?;

  String? get _exposureLine {
    final e = _data?['exposure'];
    if (e is! Map) return null;
    final rank = (e['rank'] as num?)?.round(), total = (e['total'] as num?)?.round();
    if (rank == null || total == null || total < 2) return null;
    final nearby = (e['nearbyWorkers'] as num?)?.toInt();
    return '주변 공고 $total개 중 $rank번째로 보여요${nearby == null ? '' : ' · 30km 안 활동 알바생 $nearby명'}';
  }

  Future<void> _apply() async {
    setState(() => _saving = true);
    try {
      await AgentService.applyJobRescue(
        widget.jobId,
        pay: _usePay ? _suggestedPay : null,
        description: _useRewrite ? _rewrite : null,
      );
      _decided = true;
      _log('job_revive_apply', {'pay': _usePay && _suggestedPay != null ? 1 : 0, 'rewrite': _useRewrite && _rewrite != null ? 1 : 0});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('공고를 고쳤어요.')));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // 근처 알바생에게 알리기 — 홈 공고 관리 '긴급 호출'과 같은 화면·같은 인자
  Future<void> _openNearby(String title) async {
    final clientId = (await SharedPreferences.getInstance()).getInt('userId');
    if (clientId == null || !mounted) return;
    Navigator.pushNamed(context, '/nearby-workers',
        arguments: {'jobId': widget.jobId, 'clientId': clientId, 'jobTitle': title});
  }

  // 토스형 (#719): 회색 바탕 + 흰 카드. 공고는 작게, 진단이 주인공. 아래 [그냥 둘게요 회색 1 : 이대로 고치기 파랑 2]
  @override
  Widget build(BuildContext context) {
    final canApply = (_usePay && _suggestedPay != null) || (_useRewrite && _rewrite != null);
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('공고 살리기'), backgroundColor: AppColors.bgPage, surfaceTintColor: Colors.transparent),
      bottomNavigationBar: _data != null && (_suggestedPay != null || _rewrite != null)
          ? AppBottomBar(
              child: Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.bgMuted,
                        foregroundColor: AppColors.textBody,
                        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      onPressed: () {
                        _decided = true;
                        _log('job_revive_dismiss', {'via': 'button'});
                        Navigator.pop(context, false);
                      },
                      child: const Text('그냥 둘게요'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: AppPrimaryButton(label: '이대로 고치기', loading: _saving, onPressed: canApply ? _apply : null)),
              ]),
            )
          : null,
      body: _error != null
          ? AppEmptyState(icon: Icons.error_outline, title: _error!, actionLabel: '다시 시도', onAction: _load, secondaryAction: true)
          : _data == null
              ? const AppSkeletonList(rows: 4)
              : _body(),
    );
  }

  static const _detail = TextStyle(fontSize: 15, color: AppColors.textBody, height: 1.5);
  static const _label = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary);

  Widget _card(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Material(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );

  Widget _check(bool on) => AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? AppColors.primary : AppColors.bgCard,
      border: Border.all(color: on ? AppColors.primary : AppColors.textDisabled, width: 2),
    ),
    child: on ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
  );

  /// AI 글의 '하는 일:' 같은 줄을 작은 굵은 머리글로 — 화면에서만 나눠 그린다(저장하는 글은 그대로)
  Widget _rewriteView(String text) {
    final parts = <Widget>[];
    for (final raw in text.trim().split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final isHead = line.endsWith(':') && line.length <= 20;
      if (isHead) {
        parts.add(Padding(
          padding: EdgeInsets.only(top: parts.isEmpty ? 0 : 12, bottom: 2),
          child: Text(line.substring(0, line.length - 1).trim(), style: _label),
        ));
      } else {
        parts.add(Text(line, style: _detail.copyWith(color: AppColors.textPrimary)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: parts);
  }

  Widget _body() {
    final job = _data!['job'] as Map<String, dynamic>;
    final title = job['title']?.toString() ?? '';
    final diagnoses = _diagnoses;
    const bold = TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textBody)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: '본 사람 '),
                TextSpan(text: '${job['views']}명', style: bold),
                const TextSpan(text: ' · 지원 '),
                TextSpan(text: '${job['applicants']}명', style: bold),
              ]),
              style: const TextStyle(fontSize: 15, color: AppColors.textBody),
            ),
            // 노출 현황(사장님 홈 공고 카드와 같은 숫자, 서버 lib/jobExposure.js)
            if (_exposureLine != null) ...[
              const SizedBox(height: 2),
              Text(_exposureLine!, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            ],
          ]),
        ),
        if (diagnoses.isEmpty)
          const AppEmptyState(icon: Icons.check_circle_outline, title: '지금은 고칠 점이 없어요', message: '지원자가 들어오고 있어요.')
        else
          _card([
            for (var i = 0; i < diagnoses.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 20, endIndent: 20, color: AppColors.borderSub),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(diagnoses[i]['title']?.toString() ?? '', style: AppTextStyles.h3),
                  const SizedBox(height: 4),
                  // 서버 detail에 줄바꿈(\n·)이 올 수 있다 — 그대로 보인다
                  Text(diagnoses[i]['detail']?.toString() ?? '', style: _detail),
                  if (diagnoses[i]['code'] == 'LOW_VIEWS') ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 40,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryLight,
                          foregroundColor: AppColors.primary,
                          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _openNearby(title),
                        child: const Text('근처 알바생에게 알리기'),
                      ),
                    ),
                  ],
                ]),
              ),
            ],
          ]),
        if (_suggestedPay != null)
          _card([
            InkWell(
              onTap: () => setState(() => _usePay = !_usePay),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  _check(_usePay),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('${job['payType']} ${job['pay']}원 → $_suggestedPay원',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  ),
                ]),
              ),
            ),
          ]),
        if (_rewrite != null)
          _card([
            InkWell(
              onTap: () => setState(() => _useRewrite = !_useRewrite),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 1), child: _check(_useRewrite)),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('설명을 이렇게 바꾸기', style: AppTextStyles.h3),
                      SizedBox(height: 2),
                      Text('급여·시간은 그대로, 글만 다듬었어요.', style: _detail),
                    ]),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // 지금 → 바꾼 안 (위아래로 — 폰 폭에선 나란히 두면 한 줄이 너무 짧다)
                if ((job['description']?.toString() ?? '').trim().isNotEmpty) ...[
                  const Text('지금', style: _label),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.only(left: 10),
                    decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.border, width: 2))),
                    child: Text(job['description'].toString().trim(), style: _detail),
                  ),
                  const SizedBox(height: 14),
                  const Text('바꾼 안', style: _label),
                  const SizedBox(height: 4),
                ],
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
                  child: _rewriteView(_rewrite!),
                ),
              ]),
            ),
          ]),
      ],
    );
  }
}
