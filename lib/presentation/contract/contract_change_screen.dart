import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/contract_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import 'contract_sheets.dart';

/// 알바생: 사장님이 아리로 보낸 '바뀐 계약서 확인'(12-24 #2122). 알림 data.action='contract_change'(changeId)로 열린다.
/// 서명하기 전까지는 지금 계약·근무 시간이 그대로다 — 서명이 곧 동의.
class ContractChangeScreen extends StatefulWidget {
  final int id;
  /// 답하기 전에 사장님과 이야기하기 — 대화방을 아는 화면에서 열었을 때만
  final VoidCallback? onChat;
  const ContractChangeScreen({super.key, required this.id, this.onChat});

  @override
  State<ContractChangeScreen> createState() => _ContractChangeScreenState();
}

class _ContractChangeScreenState extends State<ContractChangeScreen> {
  Map<String, dynamic>? _c;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await ContractService.change(widget.id);
      if (mounted) setState(() => (_c = c, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    final m = ScaffoldMessenger.of(context);
    try {
      await action();
      m.showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _accept() async {
    final impUid = await verifyIdentityForSigning(context);
    if (impUid == null || !mounted) return;
    await _run(() => ContractService.acceptChange(widget.id, identityImpUid: impUid), '바뀐 계약서에 서명했어요.');
  }

  Future<void> _reject() async {
    final ok = await showAppSheet(context,
        title: '안 바꿀까요?', message: '지금 계약서와 근무 시간 그대로 일해요. 사장님께 알려 드려요.', confirmLabel: '안 바꿀래요', cancelLabel: '닫기');
    if (ok && mounted) await _run(() => ContractService.rejectChange(widget.id), '안 바꾸기로 사장님께 알렸어요.');
  }

  static const _doneText = {
    'accepted': '서명했어요. 바뀐 시간으로 일해요.',
    'rejected': '안 바꾸기로 했어요. 지금 계약 그대로예요.',
    'void': '사장님이 취소했거나 근무가 시작돼서 바꿀 수 없어요. 지금 계약 그대로예요.',
  };

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final pending = c?['status'] == 'pending';
    final html = '${c?['html'] ?? ''}';
    final lines = ((c?['lines'] as List?) ?? const []).whereType<List>().where((l) => l.length >= 2 && l[0] != '알바생'); // 본인 이름 줄은 알바생에게 필요 없다
    return Scaffold(
      appBar: AppBar(title: const Text('바뀐 계약서 확인')),
      body: c == null
          ? (_error == null
              ? const AppSkeletonList()
              : AppEmptyState(icon: Icons.description_outlined, title: _error!, secondaryAction: true, actionLabel: '다시 불러오기', onAction: _load))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: [
                Text('사장님이 근무를 바꾸자고 해요', style: AppTextStyles.h3),
                const SizedBox(height: 16),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 76, child: Text('${l[0]}', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary))),
                      Expanded(child: Text('${l[1]}', style: AppTextStyles.body1)),
                    ]),
                  ),
                const SizedBox(height: 6),
                Text(
                  keepWords(pending ? '서명하면 위 내용으로 바뀌어요. 서명하기 전까지는 지금 계약서와 근무 시간 그대로예요.' : _doneText[c['status']] ?? ''),
                  style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
                ),
                if (html.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppTextLink('바뀐 계약서 전체 보기',
                        onPressed: () => showContractPreview(context, html, closeLabel: '닫기')),
                  ),
              ],
            ),
      bottomNavigationBar: pending
          ? AppBottomBar(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AppPrimaryButton(onPressed: _busy ? null : _accept, loading: _busy, label: '본인인증하고 서명'),
                Wrap(alignment: WrapAlignment.center, children: [
                  if (widget.onChat != null)
                    AppTextLink('채팅으로 조율하기', onPressed: _busy ? null : widget.onChat),
                  AppTextLink('안 바꿀래요', gray: true, onPressed: _busy ? null : _reject),
                ]),
              ]),
            )
          : null,
    );
  }
}
