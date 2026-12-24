import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../data/services/ari_ask_service.dart';
import 'app_kit.dart';
import 'app_ui.dart';

/// 아리 확인 카드 하나의 모양(12-08 아리 비서·에이전트 B) — 무엇을·누구에게·언제 + [보내기] [고치기] [안 해요].
/// 아리가 사람에게 보내거나 기록을 바꾸는 일은 예외 없이 이 카드를 거친다. 서버는 실행하지 않고 카드 데이터만 준다.
/// card: { type: 'confirm'|'open', title, lines: [[이름, 값]], button, request?: {method, path, body}, route?, args?, edit?: {route, args} }
/// - request가 있으면 [button]을 누를 때 기존 API를 부른다(근무 칸 가격 402도 그대로 — 그 안내를 카드에 보여 준다)
/// - route만 있으면 그 화면을 연다([onOpen])
typedef AriOpen = void Function(String route, Map<String, dynamic> args);

class AriConfirmCard extends StatefulWidget {
  final Map<String, dynamic> card;
  final AriOpen onOpen;

  /// 보내기가 끝났을 때(목록 새로 고침 등)
  final VoidCallback? onDone;

  /// 대화방에서 카드가 굳을 때: 'sent'(보냄) | 'skipped'(안 함). 처음 그릴 때는 card['state']를 따른다
  final ValueChanged<String>? onState;
  const AriConfirmCard({super.key, required this.card, required this.onOpen, this.onDone, this.onState});

  @override
  State<AriConfirmCard> createState() => _AriConfirmCardState();
}

class _AriConfirmCardState extends State<AriConfirmCard> {
  late bool _done = widget.card['state'] == 'sent', _dismissed = widget.card['state'] == 'skipped';
  bool _busy = false;
  String? _error, _result;

  Map<String, dynamic> get c => widget.card;
  Map<String, dynamic> _args(Object? v) => (v as Map?)?.cast<String, dynamic>() ?? const {};

  Future<void> _primary() async {
    final request = c['request'] as Map?;
    if (request == null) {
      widget.onOpen('${c['route']}', _args(c['args']));
      return;
    }
    setState(() => (_busy = true, _error = null));
    try {
      final response = await AriAskService.runCard(request);
      if (!mounted) return;
      if (c['action'] == 'phone_interview') _result = response['message']?.toString();
      setState(() => (_busy = false, _done = true));
      widget.onDone?.call();
      widget.onState?.call('sent');
    } catch (e) {
      if (mounted) setState(() => (_busy = false, _error = '$e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          '안 함 · ${c['title'] ?? ''}',
          style: AppTextStyles.caption.copyWith(color: AppColors.textTertiary),
        ),
      );
    }
    final lines = ((c['lines'] as List?) ?? const []).whereType<List>().where((l) => l.length >= 2).toList();
    // 화면에서 같이 할 수 있는 일(guide)이면 아리가 그 화면에서 이어 한다([고치기] 자리)
    final guide = c['guide'] as Map?;
    if (c['type'] == 'open') {
      return Align(
        alignment: Alignment.centerLeft,
        child: _Pill('${c['button'] ?? '열기'}', gray: true, onTap: () => widget.onOpen(guide == null ? '${c['route']}' : 'guide', _args(guide ?? c['args']))),
      );
    }
    final edit = guide == null ? c['edit'] as Map? : {'route': 'guide', 'args': guide};
    final quote = '${c['quote'] ?? ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 아리가 써 온 초안 — 상자 대신 왼쪽 줄 하나(12-11 대화 시안)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(15, 2, 0, 2),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: AppColors.border, width: 3))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${c['title'] ?? ''}', style: KitText.cardTitle),
              const SizedBox(height: 4),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 76,
                        child: Text('${l[0]}', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
                      ),
                      Expanded(
                        child: Text(
                          '${l[1]}',
                          style: AppTextStyles.body1.copyWith(
                            color: l[0] == '주의' ? AppColors.error : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (quote.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(quote, style: AppTextStyles.body1.copyWith(color: AppColors.textBody, height: 1.65)),
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: AppTextStyles.body1.copyWith(color: AppColors.error)),
          ),
        const SizedBox(height: 10),
        if (_done)
          _result != null
              ? Text(_result!, style: AppTextStyles.body1)
              : AppStatusChip(const {'phone_interview': '요청함', 'edit_job': '바꿈', 'change_contract': '보냄 · 알바생 확인 기다림'}[c['action']] ?? '보냄')
        else
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Pill('${c['button'] ?? '보내기'}', busy: _busy, onTap: _busy ? null : _primary),
              if (edit != null)
                TextButton(
                  onPressed: () => widget.onOpen('${edit['route']}', _args(edit['args'])),
                  child: Text(guide == null ? '고치기' : '화면에서 같이 적기', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
                ),
              TextButton(
                onPressed:
                    _busy
                        ? null
                        : () {
                          setState(() => _dismissed = true);
                          widget.onState?.call('skipped');
                        },
                child: Text('안 해요', style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary)),
              ),
            ],
          ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// 알약 버튼 — 아리 대화 속 보내기(파랑)·열기(회색)
class _Pill extends StatelessWidget {
  final String label;
  final bool gray, busy;
  final VoidCallback? onTap;
  const _Pill(this.label, {this.gray = false, this.busy = false, this.onTap});

  @override
  Widget build(BuildContext context) => AppPressScale(
    child: FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: const StadiumBorder(),
        elevation: 0,
        backgroundColor: gray ? AppColors.bgMuted : AppColors.primary,
        foregroundColor: gray ? AppColors.textPrimary : Colors.white,
        textStyle: AppTextStyles.btnLg,
      ),
      child:
          busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
              : Text(label),
    ),
  );
}

/// 아리 표시(12-08 아리 비서·에이전트 E) — 앱 곳곳의 AI 버튼을 '아리' 얼굴 하나로(일주이 얼굴 + '아리가'·'아리 추천')
class AriMark extends StatelessWidget {
  final String label;
  const AriMark([this.label = '아리가', Key? key]) : super(key: key);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Iljui(size: 20, mood: IljuiMood.happy),
      const SizedBox(width: 4),
      Text(label, style: AppTextStyles.caption.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
    ],
  );
}
