import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_ask_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/ari_confirm_card.dart';
import '../screens/client_screen/client_main_screen.dart';
import '../screens/worker_screen/home_screen.dart';
import '../screens/worker_screen/labor_consult_screen.dart';

/// 아리에게 부탁하기(12-08 아리 비서·에이전트 C·F) — 입력창 한 줄 + 아래에서 올라오는 아리 시트(답·확인 카드).
/// 채팅 탭에 섞지 않는다(사장님↔알바생 채팅과 구분, 12-06 대표). 마이크는 OS 받아쓰기(키보드 마이크)를 쓴다.
/// 켜짐은 서버가 정한다(근무 칸과 같은 시범 가게 판정) — 꺼진 사람에겐 [AriAskBar]가 아무것도 그리지 않는다.
class AriAskBar extends StatefulWidget {
  final bool worker;

  /// 화면 열기를 부르는 쪽이 직접 처리하고 싶을 때(탭 바꾸기 등). true를 돌려주면 처리한 것
  final bool Function(String route, Map<String, dynamic> args)? onOpen;
  final EdgeInsetsGeometry margin;
  const AriAskBar({super.key, this.worker = false, this.onOpen, this.margin = const EdgeInsets.only(bottom: 12)});

  @override
  State<AriAskBar> createState() => _AriAskBarState();
}

class _AriAskBarState extends State<AriAskBar> {
  bool _on = false;

  @override
  void initState() {
    super.initState();
    AriAskService.enabled().then((v) {
      if (mounted && v) setState(() => _on = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_on) return const SizedBox.shrink();
    final hint = widget.worker ? '아리에게 묻기 · "내일 몇 시야?"' : '아리에게 부탁하기 · "내일 홀 2명 구해 줘"';
    return Padding(
      padding: widget.margin,
      child: Semantics(
        button: true,
        label: '아리에게 부탁하기',
        child: GestureDetector(
          onTap: () => showAriAskSheet(context, worker: widget.worker, onOpen: widget.onOpen),
          child: AppPressScale(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: const Color(0xFFCFE2FF), width: 1.5),
              ),
              child: Row(
                children: [
                  const Iljui(size: 28, mood: IljuiMood.happy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                  const Icon(Icons.mic_none_rounded, size: 20, color: AppColors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAriAskSheet(
  BuildContext context, {
  bool worker = false,
  String? first,
  bool Function(String route, Map<String, dynamic> args)? onOpen,
}) async {
  if (!await ensureAiConsent(context) || !context.mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
  final picked = await showModalBottomSheet<(String, Map<String, dynamic>)>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.bgPage,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _AriAskSheet(worker: worker, first: first),
  );
  if (picked == null || !context.mounted) return;
  if (onOpen?.call(picked.$1, picked.$2) == true) return;
  ariOpenRoute(context, picked.$1, picked.$2);
}

/// 아리 카드의 화면 이름 → 앱 화면. 서버 lib/ariTools.js OWNER_SCREENS·WORKER_SCREENS와 같은 이름
void ariOpenRoute(BuildContext context, String route, Map<String, dynamic> args) {
  final nav = Navigator.of(context);
  // 근무 칸 하위 탭: 0 근무표 · 2 출퇴근 · 3 직원 · 4 급여 (WorkTab.initialTab)
  const workSub = {'work_week': 0, 'work_today': 2, 'work_records': 2, 'work_staff': 3, 'work_pay': 4};
  if (workSub.containsKey(route)) {
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => ClientMainScreen(initialTabIndex: 1, workSubtab: workSub[route])),
      (_) => false,
    );
  } else if (route == 'applicants') {
    nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const ClientMainScreen(initialTabIndex: 0)), (_) => false);
  } else if (route == 'job_post') {
    // 공고 올리기 화면을 채워서 연다(저장·게시는 사장님이 그 화면에서)
    nav.pushNamed(
      '/post_job',
      arguments: {
        'workSlot': {
          if (args['work_date'] != null) 'date': args['work_date'],
          if (args['start_time'] != null) 'start': args['start_time'],
          if (args['end_time'] != null) 'end': args['end_time'],
          if (args['hourly_wage'] != null) 'wage': args['hourly_wage'],
          if (args['title'] != null) 'role': args['title'],
        },
      },
    );
  } else if (route == 'my_work' || route == 'my_applications' || route == 'interview_prep') {
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => HomeScreen(initialTabIndex: route == 'my_work' ? 0 : 1)),
      (_) => false,
    );
  } else if (route == 'labor_consult') {
    nav.push(MaterialPageRoute(builder: (_) => const LaborConsultScreen()));
  }
}

class _Turn {
  final bool me;
  final String text;
  final List<Map<String, dynamic>> cards;
  _Turn(this.me, this.text, [this.cards = const []]);
}

class _AriAskSheet extends StatefulWidget {
  final bool worker;
  final String? first;
  const _AriAskSheet({required this.worker, this.first});

  @override
  State<_AriAskSheet> createState() => _AriAskSheetState();
}

class _AriAskSheetState extends State<_AriAskSheet> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  bool _busy = false;

  List<String> get _examples =>
      widget.worker
          ? const ['내일 몇 시야?', '이번 달 몇 시간 일했어?', '내 지원 어떻게 됐어?', '주휴수당 받을 수 있어?']
          : const ['오늘 누가 와?', '빈 근무 있어?', '내일 10시~4시 근무 넣어 줘', '홀 2명 구해 줘'];

  @override
  void initState() {
    super.initState();
    if (widget.first != null) WidgetsBinding.instance.addPostFrameCallback((_) => _send(widget.first!));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.length < 2 || _busy) return;
    // 이번 부탁 안에서만 기억(최근 6턴)
    final history =
        _turns
            .map((t) => {'role': t.me ? 'me' : 'ari', 'text': t.text})
            .toList()
            .reversed
            .take(6)
            .toList()
            .reversed
            .toList();
    setState(() {
      _turns.add(_Turn(true, text));
      _busy = true;
      _ctrl.clear();
    });
    _toEnd();
    try {
      final r = await AriAskService.ask(text, history);
      final cards = ((r['cards'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (mounted) setState(() => _turns.add(_Turn(false, '${r['answer'] ?? ''}', cards)));
    } catch (e) {
      if (mounted) setState(() => _turns.add(_Turn(false, '$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  void _open(String route, Map<String, dynamic> args) => Navigator.pop(context, (route, args));

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .82,
        child: Column(
          children: [
            const SizedBox(height: 12),
            AppSheetHeader(
              widget.worker ? '아리에게 묻기' : '아리에게 부탁하기',
              subtitle: widget.worker ? '내 근무·이번 달 시간·내 지원을 물어보세요' : '아리는 확인 카드를 보여 주고, 누르셔야 해요',
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (_turns.isEmpty) ...[
                    AriSay(
                      mood: IljuiMood.happy,
                      motion: IljuiMotion.wave,
                      blue: true,
                      size: 48,
                      text: widget.worker ? '무엇이 궁금해요? 아래처럼 물어보세요.' : '무엇을 도와드릴까요? 말하듯 적어 주세요.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in _examples)
                          ActionChip(
                            label: Text(e, style: AppTextStyles.body2),
                            backgroundColor: AppColors.bgCard,
                            side: const BorderSide(color: AppColors.border),
                            onPressed: () => _send(e),
                          ),
                      ],
                    ),
                  ],
                  for (final t in _turns) ...[
                    if (t.me)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10, left: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(16)),
                          child: Text(t.text, style: AppTextStyles.body1.copyWith(color: Colors.white)),
                        ),
                      )
                    else ...[
                      AriSay(mood: IljuiMood.normal, size: 40, motion: IljuiMotion.none, text: t.text),
                      const SizedBox(height: 10),
                      for (final c in t.cards) AriConfirmCard(key: ValueKey(c), card: c, onOpen: _open),
                    ],
                  ],
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Iljui(size: 32, mood: IljuiMood.normal, animate: true),
                          SizedBox(width: 8),
                          Text('아리가 보는 중…', style: AppTextStyles.body2),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: widget.first == null,
                        maxLength: 300,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '말하듯 적어 주세요 (키보드 마이크로 말해도 돼요)',
                          filled: true,
                          fillColor: AppColors.bgCard,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '보내기',
                      onPressed: _busy ? null : () => _send(_ctrl.text),
                      icon: const Icon(Icons.arrow_upward_rounded),
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
