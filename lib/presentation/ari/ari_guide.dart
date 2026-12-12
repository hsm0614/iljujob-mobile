import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_ask_service.dart';
import '../../widget/app_ui.dart';
import '../screens/client_screen/applicant_management_screen.dart'
    show ariOpenApplicantsJob;
import 'ari_assignment_screen.dart';

/// 아리가 화면에서 같이 해 주기(12-11 대표 "채팅 내려가서 도움 주는, 지금 제어하는 것처럼") — 시안 design/2026-12-11-ari-together.
/// ① 출퇴근 대신 적기: 채팅이 내려가고 → 근무 › 출퇴근 → 그 근무 → 시각·이유를 채운다.
/// 저장([확인 요청]·[고치기])은 사장님이 누른다. 움직이는 동안 화면을 만지면 바로 멈추고, 채운 값은 그대로 둔다.
/// ② 지원자 같이 보기: 지원자 칸 → 그 공고 → 지원한 순서대로 한 분씩 짚으며 확인된 사실만 말한다(순위·추천 없음).
class AriGuide extends ChangeNotifier {
  AriGuide._(this._overlay, this.args);

  /// 서버 카드의 guide + 대화 카드 {msg, card}.
  /// record(write_record): {id(배정), name, in?, out?} · applicants(review_applicants): {job_id}
  final Map<String, dynamic> args;
  final OverlayState _overlay;
  late final OverlayEntry _entry;
  Timer? _hide;

  String text = '';
  bool auto = true; // 아리가 움직이는 중
  bool top = false;
  Offset? pointer;
  bool pressed = false;
  bool hidden = false; // 다른 화면·시트에 다녀오는 동안
  List<(String, VoidCallback)> actions = const []; // 같이 보는 동안의 버튼(마지막이 파란 글씨)

  static AriGuide? _current;
  static final _spots = <String, BuildContext>{};
  static final _lit = ValueNotifier<String?>(null); // 파란 테두리를 두른 자리

  bool get _live => identical(_current, this);
  bool get going => _live && auto;
  String get name => '${args['name'] ?? '직원'}';

  /// 지금 아리가 화면에 나와 있다 — 저절로 뜨는 안내(AI 응대 소개·별점)는 이때 띄우지 않는다
  static bool get active => _current != null;

  /// [open]은 탭을 바꾸는 일(work_records · applicants)
  static Future<void> start(
    NavigatorState nav,
    Map<String, dynamic> args, {
    required ValueChanged<String> open,
  }) async {
    final applicants = args['kind'] == 'applicants';
    final id = int.tryParse('${args[applicants ? 'job_id' : 'id']}'),
        overlay = nav.overlay;
    if (id == null || overlay == null) return;
    _current?.end();
    final g = _current = AriGuide._(overlay, args);
    g._entry = OverlayEntry(builder: (_) => _GuideLayer(g));
    overlay.insert(g._entry);
    GestureBinding.instance.pointerRouter.addGlobalRoute(g._touched);
    g.say(applicants ? '지원자 칸을 열고 있어요' : '출퇴근 칸을 열고 있어요');
    await g.wait(600); // 채팅이 내려가는 동안
    await g.tap(applicants ? 'nav_applicants' : 'nav_work');
    if (!g.going) return;
    open(applicants ? 'applicants' : 'work_records');
    if (applicants) {
      ariOpenApplicantsJob.value = id; // 지원자 칸이 그 공고의 지원자 화면을 연다 → [forJob]
      await g.wait(8000);
      if (g.going) g.quit('지원자를 못 불러왔어요. 다시 말해 주세요');
      return;
    }
    await g.wait(900);
    await g.tap('rec_$id'); // 오늘·어제 근무면 그 줄을 짚는다(더 옛것은 목록에 없어 바로 연다)
    if (!g.going || !nav.mounted) return;
    g.say('${g.name}님 출퇴근을 적고 있어요', top: true);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => AriAssignmentScreen(id: id, guide: g),
      ),
    );
  }

  /// 그 공고 지원자를 같이 보러 가는 중이면 그 안내를 넘겨받는다
  static AriGuide? forJob(int jobId) {
    final g = _current;
    return g != null &&
            g.going &&
            g.args['kind'] == 'applicants' &&
            '${g.args['job_id']}' == '$jobId'
        ? g
        : null;
  }

  /// 같이 보기: 자리 하나를 짚고 말한다. 움직이는 건 사장님이 [다음 분]을 누를 때뿐이라 만져도 멈추지 않는다
  void show(
    String t, {
    required String spot,
    required List<(String, VoidCallback)> actions,
  }) {
    if (!_live) return;
    auto = false;
    pointer = null;
    this.actions = actions;
    _lit.value = spot;
    say(t);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _spots[spot];
      if (c != null && c.mounted)
        Scrollable.ensureVisible(
          c,
          alignment: 0.1,
          duration: const Duration(milliseconds: 300),
        );
    });
  }

  /// 다른 화면에 다녀오는 동안 잠깐 숨는다
  Future<void> away(Future<void> Function() go) async {
    hidden = true;
    if (_live) notifyListeners();
    await go();
    hidden = false;
    if (_live) notifyListeners();
  }

  void say(String t, {bool? top}) {
    if (!_live) return;
    text = t;
    this.top = top ?? this.top;
    notifyListeners();
  }

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  /// 손가락이 그 자리로 가서 한 번 누르는 모습. 자리가 안 보이면 그냥 지나간다. 멈췄으면 false
  Future<bool> tap(String spot) async {
    for (var i = 0; i < 8 && going && _spots[spot] == null; i++) {
      await wait(150);
    }
    final c = _spots[spot];
    if (!going) return false;
    if (c == null || !c.mounted) return true;
    await Scrollable.ensureVisible(
      c,
      alignment: 0.5,
      duration: const Duration(milliseconds: 250),
    );
    if (!going || !c.mounted) return going;
    final box = c.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return true;
    pointer = box.localToGlobal(box.size.center(Offset.zero));
    _lit.value = spot;
    notifyListeners();
    await wait(850);
    if (!going) return false;
    pressed = true;
    notifyListeners();
    await wait(180);
    pressed = false;
    _lit.value = null;
    notifyListeners();
    return going;
  }

  /// 다 채웠다 — 이제 사장님이 누를 차례
  void ready() {
    if (!going) return;
    auto = false;
    pointer = null;
    _lit.value = 'fix_ok';
    say('다 적었어요. 맞으면 파란 버튼을 눌러 주세요', top: true);
  }

  /// 사장님이 눌러 저장됐다 — 대화 속 카드도 '보냄'으로
  void saved() {
    if (args['msg'] != null && args['card'] != null) {
      AriAskService.cardState(
        args['msg'],
        args['card'],
        'sent',
      ).catchError((_) {});
    }
    end();
  }

  /// 더 할 수 없을 때(이미 정정 중·불러오기 실패·멈춤) 한마디 하고 물러난다
  void quit(String why) {
    if (!_live) return;
    auto = false;
    pointer = null;
    _lit.value = null;
    actions = const [];
    say(why);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), end);
  }

  void _touched(PointerEvent e) {
    if (e is PointerDownEvent && going) quit('멈췄어요. 직접 하셔도 돼요');
  }

  void end() {
    if (!_live) return;
    _current = null;
    _hide?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    // 화면이 닫히는 도중(dispose)에도 불린다 — 테두리·띠는 다음 그림에서 지운다
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _lit.value = null;
      if (_overlay.mounted) _entry.remove();
    });
    WidgetsBinding.instance.scheduleFrame();
  }
}

/// 아리가 짚을 수 있는 자리. 짚는 동안 파란 테두리를 두른다(자리 크기는 그대로)
class AriSpot extends StatefulWidget {
  final String id;
  final Widget child;
  const AriSpot(this.id, {super.key, required this.child});

  @override
  State<AriSpot> createState() => _AriSpotState();
}

class _AriSpotState extends State<AriSpot> {
  @override
  void initState() {
    super.initState();
    AriGuide._spots[widget.id] = context;
  }

  @override
  void didUpdateWidget(covariant AriSpot old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    if (identical(AriGuide._spots[old.id], context))
      AriGuide._spots.remove(old.id);
    AriGuide._spots[widget.id] = context;
  }

  @override
  void dispose() {
    if (identical(AriGuide._spots[widget.id], context))
      AriGuide._spots.remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: AriGuide._lit,
    child: widget.child,
    builder:
        (_, lit, child) => lit == widget.id ? _Glow(child: child!) : child!,
  );
}

/// 짚은 자리: 파란 테두리 + 바깥으로 숨 쉬는 빛(시안 design/2026-12-11-ari-together의 pu, 1.4초). 자리 크기는 그대로
class _Glow extends StatefulWidget {
  final Widget child;
  const _Glow({required this.child});
  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.of(context).disableAnimations
        ? _c.value = 0.5
        : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (_, child) {
      final t = Curves.easeInOut.transform(_c.value);
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.primary, width: 3),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.14),
              spreadRadius: 3 + 7 * t,
              blurRadius: 0,
            ),
          ],
        ),
        child: child,
      );
    },
  );
}

/// 아리가 움직이는 동안 살짝 통통 튄다(시안 bo)
class _Bob extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Bob({required this.on, required this.child});
  @override
  State<_Bob> createState() => _BobState();
}

class _BobState extends State<_Bob> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  void _sync() {
    final go = widget.on && !MediaQuery.of(context).disableAnimations;
    if (go && !_c.isAnimating) _c.repeat(reverse: true);
    if (!go && _c.isAnimating) _c.animateTo(0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Bob old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder:
        (_, child) => Transform.translate(
          offset: Offset(0, -4 * Curves.easeInOut.transform(_c.value)),
          child: child,
        ),
  );
}

class _GuideLayer extends StatelessWidget {
  final AriGuide g;
  const _GuideLayer(this.g);

  static const _dot = 38.0;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: g,
    builder: (context, _) {
      final pad = MediaQuery.paddingOf(context),
          still = MediaQuery.of(context).disableAnimations;
      if (g.hidden) return const SizedBox.shrink();
      final p = g.pointer;
      return Stack(
        children: [
          if (p != null)
            AnimatedPositioned(
              key: const ValueKey('pointer'),
              duration: Duration(milliseconds: still ? 0 : 750),
              curve: const Cubic(.4, 0, .2, 1),
              left: p.dx - _dot / 2,
              top: p.dy - _dot / 2,
              child: IgnorePointer(
                child: AnimatedScale(
                  scale: g.pressed ? 0.65 : 1,
                  duration: const Duration(milliseconds: 140),
                  child: Container(
                    width: _dot,
                    height: _dot,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withValues(alpha: 0.3),
                      border: Border.all(color: AppColors.primary, width: 3),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            top: g.top ? pad.top + 8 : null,
            bottom: g.top ? null : pad.bottom + (g.actions.isEmpty ? 70 : 16),
            child: TweenAnimationBuilder<double>(
              key: ValueKey(g.text),
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder:
                  (_, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, 30 * (1 - t)),
                      child: child,
                    ),
                  ),
              child: Semantics(
                liveRegion: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: AppColors.bgCard,
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppShadows.cardElevated,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            _Bob(
                              on: g.auto,
                              child: const Iljui(
                                size: 32,
                                mood: IljuiMood.happy,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                g.text,
                                style: AppTextStyles.body1.copyWith(
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            // 움직이는 동안은 어디를 눌러도 멈춘다 — 이 버튼은 그걸 알려 주는 자리
                            TextButton(
                              onPressed:
                                  g.auto
                                      ? () => g.quit('멈췄어요. 직접 하셔도 돼요')
                                      : g.end,
                              child: Text(g.auto ? '멈추기' : '닫기'),
                            ),
                          ],
                        ),
                        if (g.actions.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: 8,
                              bottom: 4,
                              right: 6,
                            ),
                            child: Row(
                              children: [
                                for (final (i, (label, go))
                                    in g.actions.indexed) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child:
                                          i == g.actions.length - 1
                                              ? FilledButton(
                                                onPressed: go,
                                                child: Text(
                                                  label,
                                                  maxLines: 1,
                                                  softWrap: false,
                                                ),
                                              )
                                              : OutlinedButton(
                                                onPressed: go,
                                                child: Text(
                                                  label,
                                                  maxLines: 1,
                                                  softWrap: false,
                                                ),
                                              ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
