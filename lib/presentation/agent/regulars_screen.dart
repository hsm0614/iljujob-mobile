import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../data/services/agent_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/app_motion.dart';

/// 일주 매니저: 단골 재고용 — "지난번 그 친구 또 부를까요?" 사장님이 고른 사람에게만 연락한다
class RegularsScreen extends StatefulWidget {
  final int jobId;
  const RegularsScreen({super.key, required this.jobId});
  @override
  State<RegularsScreen> createState() => _RegularsScreenState();
}

class _RegularsScreenState extends State<RegularsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  final _picked = <int>{};
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await RegularsApi.regulars(widget.jobId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _picked
          ..clear()
          ..addAll(rows.where((r) => r['invited'] != true).map((r) => (r['workerId'] as num).toInt()));
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      final n = await RegularsApi.invite(widget.jobId, _picked.toList());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n명에게 채팅으로 연락했어요. 답이 오면 알려 드릴게요')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // 토스형 (#719): 흰 바탕 사람 줄 — 첫 글자 동그라미 · 이름 굵게 · 함께 일한 횟수와 마지막 날.
  // 고른 사람은 파란 동그라미 체크, 이미 연락한 사람은 체크 대신 '연락함'(고를 수 없다 — _picked에 안 들어간다).
  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final allInvited = rows != null && rows.isNotEmpty && rows.every((r) => r['invited'] == true);
    return Scaffold(
      backgroundColor: AppColors.bgCard,
      appBar: AppBar(title: const Text('단골 알바생 다시 부르기')),
      body: _error != null
          ? Center(child: Text(_error!, style: AppTextStyles.body2))
          : rows == null
              ? const Center(child: CircularProgressIndicator())
              : rows.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('아직 다시 부를 알바생이 없어요.\n채용해서 함께 일한 알바생이 여기에 모여요.',
                            textAlign: TextAlign.center, style: _sub),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: Text('전에 함께 일한 알바생이에요. 고른 사람에게 이 공고를 채팅으로 알려요.', style: _sub),
                        ),
                        for (var i = 0; i < rows.length; i++) ...[
                          if (i > 0) const Divider(height: 1, indent: 78, endIndent: 20, color: AppColors.borderSub),
                          _row(rows[i]),
                        ],
                      ],
                    ),
      bottomNavigationBar: rows == null || rows.isEmpty
          ? null
          : allInvited
              ? const SafeArea(
                  minimum: EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 14),
                    child: Text('모두 연락했어요. 답이 오면 알려 드릴게요', textAlign: TextAlign.center, style: _sub),
                  ),
                )
              : AppBottomBar(
                  child: AppPrimaryButton(
                    label: '${_picked.length}명 다시 부르기',
                    loading: _sending,
                    onPressed: _picked.isEmpty ? null : _send,
                  ),
                ),
    );
  }

  static const _sub = TextStyle(fontSize: 14, color: AppColors.textSecondary, height: 1.45);

  Widget _row(Map<String, dynamic> r) {
    final id = (r['workerId'] as num).toInt();
    final invited = r['invited'] == true;
    final picked = !invited && _picked.contains(id);
    final name = r['name']?.toString().trim() ?? '';
    final last = r['lastDate']?.toString();
    final when = last == null || last.length < 10 ? '' : '${int.parse(last.substring(5, 7))}월 ${int.parse(last.substring(8, 10))}일';
    return Semantics(
      checked: invited ? null : picked,
      child: InkWell(
        onTap: invited ? null : () => setState(() => picked ? _picked.remove(id) : _picked.add(id)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.primaryLight, shape: BoxShape.circle),
              child: Text(name.isEmpty ? '?' : name.characters.first,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.primary)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name.isEmpty ? '알바생' : name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text('함께 일한 공고 ${r['times']}번${when.isEmpty ? '' : ' · 마지막 $when'}', style: _sub),
              ]),
            ),
            const SizedBox(width: 12),
            if (invited)
              const Text('연락함', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textSecondary))
            else
              AnimatedContainer(
                duration: AppMotion.fast,
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: picked ? AppColors.primary : AppColors.bgCard,
                  border: Border.all(color: picked ? AppColors.primary : AppColors.textDisabled, width: 2),
                ),
                child: picked ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : null,
              ),
          ]),
        ),
      ),
    );
  }
}
