import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_ask_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/ari_confirm_card.dart';
import '../screens/client_screen/client_main_screen.dart';
import '../screens/worker_screen/home_screen.dart';
import '../screens/worker_screen/labor_consult_screen.dart';

/// 아리에게 부탁하기(12-08 아리 비서·에이전트 C·F) — 입력창 한 줄·떠 있는 아리 버튼 → 아리 대화방(답·확인 카드).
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

/// 아리 대화방을 연다(12-08 대표 "대화방으로 키우긴 해야지") — 입력칸·떠 있는 아리 버튼·아리 한 줄이 모두 같은 방으로.
/// 카드로 화면 열기를 고르면 방을 닫고 그 화면으로 간다([onOpen]이 먼저 처리할 수 있다).
Future<void> showAriAskSheet(
  BuildContext context, {
  bool worker = false,
  String? first,
  bool Function(String route, Map<String, dynamic> args)? onOpen,
}) async {
  if (!await ensureAiConsent(context) || !context.mounted) return; // 외부 AI 동의(12-08 Apple 5.1.2(i))
  final picked = await Navigator.of(context).push<(String, Map<String, dynamic>)>(
    MaterialPageRoute(builder: (_) => AriChatScreen(worker: worker, first: first)),
  );
  if (picked == null || !context.mounted) return;
  if (onOpen?.call(picked.$1, picked.$2) == true) return;
  ariOpenRoute(context, picked.$1, picked.$2);
}

/// 오른쪽 아래 떠 있는 아리(12-08 대표 "봇처럼 오른쪽 하단") — 시범 가게·그 직원에게만 보인다
class AriFab extends StatefulWidget {
  final bool worker;
  final bool Function(String route, Map<String, dynamic> args)? onOpen;
  const AriFab({super.key, this.worker = false, this.onOpen});

  @override
  State<AriFab> createState() => _AriFabState();
}

class _AriFabState extends State<AriFab> {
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
    return Semantics(
      button: true,
      label: '아리에게 부탁하기',
      child: GestureDetector(
        onTap: () => showAriAskSheet(context, worker: widget.worker, onOpen: widget.onOpen),
        child: AppPressScale(
          child: Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.bgCard,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFCFE2FF), width: 1.5),
              boxShadow: AppShadows.cardElevated,
            ),
            child: const Iljui(size: 44, mood: IljuiMood.happy),
          ),
        ),
      ),
    );
  }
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

/// 아리 대화방 한 화면(12-08) — 사장님·알바생 각각 한 방. 지난 대화는 서버에 90일 남고, 맨 위로 올리면 더 불러온다.
/// 사람 채팅 탭과 섞지 않는다(12-06 대표). 아리가 먼저 보낸 것(아침·저녁 정리, 빠진 퇴근 질문)도 여기 쌓인다.
class AriChatScreen extends StatefulWidget {
  final bool worker;
  final String? first;
  const AriChatScreen({super.key, this.worker = false, this.first});

  @override
  State<AriChatScreen> createState() => _AriChatScreenState();
}

class _AriChatScreenState extends State<AriChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <Map<String, dynamic>>[]; // 오래된 것부터
  bool _loading = true, _busy = false, _older = true, _loadingOlder = false;

  List<(String, String)> get _chips =>
      widget.worker
          ? const [('다음 근무 언제?', '다음 근무 언제야?'), ('이번 달 몇 시간?', '이번 달 몇 시간 일했어?'), ('내 지원 현황', '내 지원 어떻게 됐어?')]
          : const [
            ('오늘 누가 와?', '오늘 누가 와?'),
            ('빈 근무 찾기', '빈 근무 있어?'),
            ('근무 넣기', '근무 넣어 줘'),
            ('공고 올리기', '알바 공고 올려 줘'),
            ('이번 달 인건비', '이번 달 급여 보여 줘'),
          ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _loadOlder();
    });
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await AriAskService.chat();
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(m);
        _older = m.length >= 30;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => (_loading = false, _older = false));
    }
    if (widget.first != null) _send(widget.first!);
  }

  Future<void> _loadOlder() async {
    final firstId = _msgs.isEmpty ? null : _msgs.first['id'];
    if (!_older || _loadingOlder || firstId is! int) return;
    _loadingOlder = true;
    try {
      final m = await AriAskService.chat(before: firstId);
      if (!mounted) return;
      setState(() {
        _msgs.insertAll(0, m);
        _older = m.length >= 30;
      });
    } catch (_) {
      _older = false;
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.length < 2 || _busy) return;
    final mine = <String, dynamic>{'role': 'me', 'text': text};
    setState(() {
      _msgs.add(mine);
      _busy = true;
      _ctrl.clear();
    });
    _toEnd();
    try {
      final r = await AriAskService.ask(text, const []); // 기억은 서버가 방에서 꺼낸다
      final saved =
          ((r['messages'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _msgs.remove(mine);
        _msgs.addAll(
          saved.isNotEmpty
              ? saved
              : [
                mine,
                {'role': 'ari', 'text': '${r['answer'] ?? ''}', 'cards': r['cards'] ?? const []},
              ],
        );
      });
    } catch (e) {
      if (mounted) setState(() => _msgs.add({'role': 'ari', 'text': '$e', 'local': true}));
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  void _open(String route, Map<String, dynamic> args) => Navigator.pop(context, (route, args));

  Future<void> _clear() async {
    final ok = await showAppSheet(
      context,
      title: '아리와 나눈 대화를 모두 지울까요?',
      message: '지운 대화는 되돌릴 수 없어요. 대화는 90일이 지나면 저절로 지워져요.',
      confirmLabel: '모두 지우기',
      cancelLabel: '그대로 두기',
      destructive: true,
    );
    if (!ok) return;
    try {
      await AriAskService.clearChat();
      if (!mounted) return;
      setState(() {
        _msgs.clear();
        _older = false;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _bubble(Map<String, dynamic> m) {
    if (m['role'] == 'me') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(16)),
          child: Text('${m['text']}', style: AppTextStyles.body1.copyWith(color: Colors.white)),
        ),
      );
    }
    final cards = ((m['cards'] as List?) ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AriSay(mood: IljuiMood.normal, size: 40, motion: IljuiMotion.none, text: '${m['text']}'),
        const SizedBox(height: 10),
        for (final c in cards)
          AriConfirmCard(
            key: ValueKey('${m['id']}_${c['id']}'),
            card: c,
            onOpen: _open,
            onState:
                m['id'] == null
                    ? null
                    : (s) {
                      c['state'] = s; // 위로 올렸다 내려와도 그대로
                      AriAskService.cardState(m['id'], c['id'], s).catchError((_) {});
                    },
          ),
      ],
    );
  }

  Widget _chipRow() => SizedBox(
    height: 40,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        for (final (label, ask) in _chips)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ActionChip(
              label: Text(label, style: AppTextStyles.body2),
              backgroundColor: AppColors.bgCard,
              side: const BorderSide(color: AppColors.border),
              onPressed: _busy ? null : () => _send(ask),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final empty = !_loading && _msgs.isEmpty;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('아리'),
        actions: [
          if (_msgs.isNotEmpty)
            IconButton(tooltip: '대화 지우기', icon: const Icon(Icons.delete_outline_rounded), onPressed: _clear),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child:
                _loading
                    ? const Center(child: Iljui(size: 48, mood: IljuiMood.normal, animate: true))
                    : empty
                    ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                      children: [
                        AriSay(
                          mood: IljuiMood.happy,
                          motion: IljuiMotion.wave,
                          blue: true,
                          size: 48,
                          text:
                              widget.worker
                                  ? '안녕하세요, 아리예요. 내 근무·이번 달 시간·내 지원을 물어보세요.'
                                  : '안녕하세요, 아리예요. 근무·직원·공고 일을 말하듯 적어 주세요. 사람에게 보내는 일은 확인 카드를 눌러야 보내요.',
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (label, ask) in _chips)
                              ActionChip(
                                label: Text(label, style: AppTextStyles.body2),
                                backgroundColor: AppColors.bgCard,
                                side: const BorderSide(color: AppColors.border),
                                onPressed: () => _send(ask),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text('대화는 90일 동안 남고, 위 휴지통으로 지울 수 있어요.', style: AppTextStyles.caption),
                      ],
                    )
                    : ListView.builder(
                      controller: _scroll,
                      reverse: true, // 새 말이 아래, 위로 올리면 지난 대화
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      itemCount: _msgs.length + (_busy ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (_busy && i == 0) {
                          return const Padding(
                            padding: EdgeInsets.only(top: 4, bottom: 8),
                            child: Row(
                              children: [
                                Iljui(size: 32, mood: IljuiMood.normal, animate: true),
                                SizedBox(width: 8),
                                Text('아리가 보는 중…', style: AppTextStyles.body2),
                              ],
                            ),
                          );
                        }
                        return _bubble(_msgs[_msgs.length - 1 - (i - (_busy ? 1 : 0))]);
                      },
                    ),
          ),
          if (!empty) _chipRow(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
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
    );
  }
}
