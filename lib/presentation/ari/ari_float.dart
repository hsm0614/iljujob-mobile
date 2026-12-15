import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import '../../data/services/ai_consent.dart';
import '../../data/services/ari_ask_service.dart';
import '../../data/services/client_tracking_service.dart';
import '../../data/services/screen_analytics_service.dart';
import '../../widget/app_ui.dart';
import 'ari_ask_sheet.dart';
import 'ari_guide.dart';

/// 떠 있는 아리(12-13 대표 "챗봇 말고 GPT처럼 떠 있는 봇 + 말풍선, 채팅 탭과 같이") — 시안 design/2026-12-13-ari-bot.
/// 구석의 얼굴 → 챙길 일이 생기면 말풍선 → [맡기기]를 누르면 뒤에서 아리에게 부탁하고 검은 알약(아일랜드)으로
/// '하는 중 → 확인할 게 있어요 / 다 했어요'를 보여 준다. 얼굴을 누르면 대화가 반쯤 올라온다(채팅 탭 아리 방과 같은 기록).
/// 메인 화면 body의 Stack 맨 위에 얹는다(자기가 Positioned). 채팅 탭에서는 빼고, 키보드가 뜨면 숨는다.
class AriFloat extends StatefulWidget {
  final bool worker;
  final bool Function(String route, Map<String, dynamic> args)? onOpen;
  /// 화면 오른쪽 아래 둥근 버튼(근무 탭 +)이 있는 탭에서 그 위로 올린다
  final double lift;
  const AriFloat({super.key, this.worker = false, this.onOpen, this.lift = 0});

  static const _bubbleMaxPerDay = 3;
  static const _kSide = 'ari_float_side', _kHidden = 'ari_float_hidden', _kDay = 'ari_float_day', _kSeen = 'ari_float_seen';

  /// 목록을 움직이는 동안만 접힌다(12-13 대표: 일 있으면 다 나오고 스크롤 땐 접힘). 메인 화면 body를 이걸로 감싼다
  static final scrolling = ValueNotifier(false);
  static Timer? _idle;
  /// 사람이 손으로 움직일 때만(UserScrollNotification) — 저절로 도는 띠·배너는 세지 않는다
  static bool onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    _idle?.cancel();
    if (n.direction != ScrollDirection.idle) {
      scrolling.value = true;
    } else {
      _idle = Timer(const Duration(milliseconds: 600), () => scrolling.value = false);
    }
    return false;
  }

  @override
  State<AriFloat> createState() => _AriFloatState();
}

enum _Phase { face, work, ask, done }

const _float = AppShadows.cardElevated; // 8% 한 겹(DESIGN.md)

/// 말풍선 글: (아리 제안 — 크게, 서버 사실 — 작게). "확인해 주세요"가 숙제처럼 들려서 맡기고 싶은 말로(12-13 Codex 채점)
(String, String) ariOffer(Map t) {
  final text = '${t['text']}'.trim().replaceAll(RegExp(r'[.]$'), '');
  final n = RegExp(r'\d+').firstMatch(text)?.group(0) ?? '';
  return switch ('${t['kind']}') {
    'applicants' => ('누가 좋아 보이는지 제가 볼까요?', '지원자 $n명이 답을 기다려요'),
    'records' => ('빠진 출퇴근, 제가 찾아 볼까요?', '끝난 근무 $n건'),
    'quiet' => ('지원이 왜 없는지 제가 볼까요?', '지원 없는 공고 $n개'),
    'ending' => ('곧 끝나는 공고, 어떤지 볼까요?', '하루 안에 끝나는 공고 $n개'),
    'contract' => ('계약서 안 쓴 사람, 찾아 드릴까요?', '계약서 없는 근무 $n건'),
    // 맡기면 물어보지 않고 누군지 찾아 준다 — '물어볼까요?'는 지키지 못할 약속이었다(12-13 impeccable)
    'absent' => ('누가 안 왔는지 찾아 볼까요?', text),
    'silent' || 'no_answer' => ('제가 물어볼까요?', text),
    'replace' => ('대신 올 사람, 찾아 볼까요?', text),
    // 알바생(12-13 대표): 일 찾기·근무 답
    'jobs' => ('저한테 맞는 걸 골라 드릴까요?', '근처 공고 $n개'),
    'answer' => ('어떤 근무인지 보여 드릴까요?', text),
    'checkin' => ('누군지 보여 드릴까요?', text),
    _ => ('제가 알아볼까요?', text),
  };
}

class _AriFloatState extends State<AriFloat> {
  bool _on = false, _left = false; // 알바생은 왼쪽에서 시작 — 공고 줄 오른쪽 [지원하기]를 가리지 않게
  Map<String, dynamic>? _bubble; // 지금 띄운 챙길 일
  _Phase _phase = _Phase.face;
  String _say = '', _sub = '';
  // 늘 다 나와 있고 손으로 목록을 넘기는 동안만 끝에 접힌다(이때 26만 보임).
  // 12-13 반쯤 숨겨 봤다가 대표 "숨겨놓으면 오히려 안 쓸 것" — 가끔 버튼을 가리는 건 넘기면 비켜 주는 걸로 감수(FAB처럼)
  static const _peekTucked = 26.0;
  Map? _card; // 알약 [열기]로 바로 갈 화면 카드
  double _drag = 0;
  Timer? _back;

  static String get _today => DateTime.now().toString().substring(0, 10);

  @override
  void initState() {
    super.initState();
    AriAskService.todoCount.addListener(_check);
    _init();
  }

  @override
  void dispose() {
    AriAskService.todoCount.removeListener(_check);
    _back?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    final on = p.getString(AriFloat._kHidden) != _today && await AriAskService.enabled();
    if (!mounted) return;
    setState(() => (_on = on, _left = p.getBool(AriFloat._kSide) ?? widget.worker));
    if (on) _check();
  }

  /// 새 챙길 일이면 말풍선 — 하루 3번까지, 밤 10시~아침 8시는 숫자만
  Future<void> _check() async {
    if (!_on || _phase != _Phase.face) return;
    // 안 읽은 채팅은 채팅 탭 숫자가 이미 알린다 — 말풍선은 아리가 맡을 수 있는 일만
    final todos = AriAskService.todos.where((t) => t['kind'] != 'chat').toList();
    if (AriAskService.todoCount.value == 0 || todos.isEmpty) return mounted ? setState(() => _bubble = null) : null;
    final h = DateTime.now().hour;
    if (h >= 22 || h < 8) return;
    final p = await SharedPreferences.getInstance();
    final day = (p.getStringList(AriFloat._kDay) ?? const []);
    final n = day.isNotEmpty && day.first == _today ? int.tryParse(day.last) ?? 0 : 0;
    if (n >= AriFloat._bubbleMaxPerDay || p.getString(AriFloat._kSeen) == AriAskService.todoKey || !mounted) return;
    p.setStringList(AriFloat._kDay, [_today, '${n + 1}']);
    p.setString(AriFloat._kSeen, AriAskService.todoKey);
    setState(() => _bubble = todos.first);
    _log('ari_float_bubble', {'kind': todos.first['kind']});
  }

  /// 쓰이는지 보려고 남긴다(12-13 대표 "사람들이 쓰냐가 문제") — 사장님은 client_events, 알바생은 화면 분석
  void _log(String e, [Map<String, dynamic>? p]) {
    if (widget.worker) {
      ScreenAnalyticsService.instance.logEvent(e, params: p);
    } else {
      ClientTrackingService.instance.track(e, properties: p);
    }
  }

  void _later() {
    _log('ari_float_later', {'kind': _bubble?['kind']});
    setState(() => _bubble = null);
  }

  Future<void> _open({String? first}) async {
    setState(() => (_bubble = null, _phase = _Phase.face));
    _back?.cancel();
    await showAriAskSheet(context, worker: widget.worker, first: first, onOpen: widget.onOpen, half: true);
  }

  /// 알약 [열기] — 화면 카드면 그 화면으로 바로(한 번 덜 누르기, 12-13 impeccable), 아니면 대화
  void _go() {
    final c = _card;
    _log('ari_float_pill_go', {'screen': c?['route']});
    if (c != null && widget.onOpen?.call('${c['route']}', Map<String, dynamic>.from((c['args'] as Map?) ?? const {})) == true) {
      _back?.cancel();
      setState(() => (_phase = _Phase.face, _card = null));
      return;
    }
    _open();
  }

  /// 말풍선 [맡기기] — 대화를 열지 않고 뒤에서 부탁한다. 답은 아리 방에 그대로 쌓인다
  Future<void> _delegate(Map<String, dynamic> t) async {
    if (!await ensureAiConsent(context) || !mounted) return;
    final fact = ariOffer(t).$2;
    _log('ari_float_delegate', {'kind': t['kind']});
    setState(() => (_bubble = null, _phase = _Phase.work, _say = '알아보는 중', _sub = fact));
    AriAskService.seeTodos();
    String say, sub;
    _Phase next;
    try {
      final r = await AriAskService.ask('${t['ask']}');
      final list = (r['cards'] as List?) ?? const [];
      _card = list.whereType<Map>().where((c) => c['type'] == 'open' && c['route'] != null).firstOrNull;
      final cards = list.isNotEmpty;
      // 알약 = 찾은 것(답 첫 문장, 짧을 때만) + 누를 것(첫 카드 버튼) — '사장님 차례'만으론 뭘 할지 몰랐다(12-13 Codex)
      final first = '${r['answer'] ?? ''}'.split(RegExp(r'(?<=[.?!])\s|\n')).first.trim().replaceAll(RegExp(r'[.]$'), '');
      final btn = list.map((c) => c is Map ? '${c['button'] ?? ''}' : '').firstWhere((b) => b.isNotEmpty, orElse: () => '');
      next = cards ? _Phase.ask : _Phase.done;
      say = first.isNotEmpty && first.length <= 14 ? first : (cards ? '확인할 게 있어요' : '다 봤어요');
      sub = cards ? (btn.isNotEmpty ? '[$btn] 누르면 돼요' : fact) : '$fact · 눌러서 답 보기';
    } catch (_) {
      next = _Phase.done;
      say = '지금은 못 했어요';
      sub = '눌러서 다시 물어보기';
    }
    if (!mounted) return;
    setState(() => (_phase = next, _say = say, _sub = sub));
    AriAskService.loadTodos(force: true);
    if (next == _Phase.done) _back = Timer(const Duration(seconds: 5), () => mounted ? setState(() => _phase = _Phase.face) : null);
  }

  Future<void> _hideToday() async {
    _log('ari_float_hide');
    (await SharedPreferences.getInstance()).setString(AriFloat._kHidden, _today);
    if (!mounted) return;
    setState(() => _on = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('오늘은 아리를 숨겼어요. 채팅 탭에 있어요.')));
  }

  void _dragEnd(DragEndDetails _) async {
    final w = MediaQuery.sizeOf(context).width;
    final x = (_left ? 14 + 29 : w - 14 - 29) + _drag;
    final left = x < w / 2;
    setState(() => (_left = left, _drag = 0));
    (await SharedPreferences.getInstance()).setBool(AriFloat._kSide, left);
  }

  @override
  Widget build(BuildContext context) {
    if (!_on || AriGuide.active || MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    final b = _bubble;
    // 좌우 여백은 안쪽(말풍선·알약·얼굴)에서 준다 — 숨은 얼굴이 누를 수 있는 영역 밖으로 밀려 안 눌렸다(12-13)
    const pad = EdgeInsets.symmetric(horizontal: 14);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 12 + widget.lift,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: _left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (c, a) => ScaleTransition(
              scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
              alignment: _left ? Alignment.bottomLeft : Alignment.bottomRight,
              child: FadeTransition(opacity: a, child: c),
            ),
            child: b == null ? const SizedBox.shrink() : Padding(key: ValueKey(b['text']), padding: pad, child: _Bubble(todo: b, left: _left, onLater: _later, onGo: () => _delegate(b))),
          ),
          const SizedBox(height: 10),
          Transform.translate(
            offset: Offset(_drag, 0),
            child: GestureDetector(
              onHorizontalDragUpdate: (d) => setState(() => _drag += d.delta.dx),
              onHorizontalDragEnd: _dragEnd,
              onLongPress: _phase == _Phase.face ? _hideToday : null,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                // SizeTransition은 그림자를 네모로 자른다 — 크기·투명도로
                transitionBuilder: (c, a) => ScaleTransition(scale: Tween(begin: 0.7, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), alignment: _left ? Alignment.centerLeft : Alignment.centerRight, child: FadeTransition(opacity: a, child: c)),
                layoutBuilder: (cur, prev) => Stack(clipBehavior: Clip.none, alignment: _left ? Alignment.centerLeft : Alignment.centerRight, children: [...prev, if (cur != null) cur]),
                child: _phase == _Phase.face ? _face(canTuck: b == null && _drag == 0) : Padding(key: ValueKey(_phase), padding: pad, child: _island()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 접힘 = 화면 끝에 반쯤 숨은 얼굴. 챙길 일이 없을 때나 목록을 움직이는 동안만(말풍선·끌기 중엔 다 나온다)
  Widget _face({bool canTuck = false}) => ListenableBuilder(
    key: const ValueKey('face'),
    listenable: Listenable.merge([AriAskService.todoCount, AriFloat.scrolling]),
    builder: (_, __) {
      final n = AriAskService.todoCount.value;
      final tucked = canTuck && AriFloat.scrolling.value;
      final peek = tucked ? _peekTucked : null; // null = 다 나옴
      return Semantics(
      button: true,
      label: n > 0 ? '아리, 챙길 일 $n개. 길게 누르면 오늘은 숨겨요' : '아리에게 묻기. 길게 누르면 오늘은 숨겨요',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          _log('ari_float_face', {'n': n});
          _open();
        },
        child: Builder(
          builder: (_) {
            final d = tucked ? 46.0 : 58.0;
            // 숨을 땐 [peek] 폭 상자에 얼굴 안쪽만 보이게(나머지는 화면 밖), 다 나오면 여백 14
            final edge = _left ? Alignment.centerRight : Alignment.centerLeft;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              width: peek ?? d + 14,
              height: d,
              padding: peek != null ? EdgeInsets.zero : (_left ? const EdgeInsets.only(left: 14) : const EdgeInsets.only(right: 14)),
              child: OverflowBox(
                minWidth: d,
                maxWidth: d,
                alignment: edge,
                child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: d,
                    height: d,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.bgCard,
                      shape: BoxShape.circle,
                      boxShadow: _float, // DESIGN.md: 그림자 0.08 이하·테두리와 같이 안 씀(12-13 design-review)
                    ),
                    child: Iljui(size: d * 0.76, mood: n > 0 ? IljuiMood.happy : IljuiMood.normal, animate: !tucked),
                  ),
                  if (n > 0)
                    Positioned(
                      top: -3,
                      // 숫자는 화면 안쪽에 — 접혔을 때도 보이게
                      left: _left ? null : -3,
                      right: _left ? -3 : null,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: const Color(0xFFF04452), borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white, width: 2)),
                        child: Text('$n', style: AppTextStyles.captionBold.copyWith(color: Colors.white, height: 1)),
                      ),
                    ),
                ],
              ),
              ),
            );
          },
        ),
      ),
    );
    },
  );

  /// 검은 알약 — 하는 중(점 셋) · 확인할 게 있어요[보기] · 다 했어요 ✓
  Widget _island() {
    final work = _phase == _Phase.work;
    return Semantics(
      key: ValueKey(_phase),
      button: !work,
      liveRegion: true,
      label: '아리. $_say. $_sub',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: work ? null : () => _open(),
        child: Container(
          height: 58,
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 28),
          padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
          decoration: BoxDecoration(
            color: AppColors.textPrimary,
            borderRadius: BorderRadius.circular(29),
            boxShadow: _float,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: Iljui(size: 36, mood: work ? IljuiMood.normal : IljuiMood.happy, animate: work),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_say, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
                    Text(_sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.caption.copyWith(color: Colors.white.withValues(alpha: 0.72), height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (work)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.primaryMid))
              else if (_phase == _Phase.ask)
                GestureDetector(
                  onTap: _go,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
                    child: Text(_card != null ? '열기' : '보기', style: AppTextStyles.btnSm.copyWith(color: Colors.white)),
                  ),
                )
              else
                Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> todo;
  final bool left;
  final VoidCallback onLater, onGo;
  const _Bubble({required this.todo, required this.left, required this.onLater, required this.onGo});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          bottom: -6,
          left: left ? 22 : null,
          right: left ? null : 22,
          child: Transform.rotate(angle: 0.785, child: Container(width: 14, height: 14, color: AppColors.bgCard)),
        ),
        Container(
          width: 280,
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 12),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(18),
            boxShadow: _float,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 작게 사실, 크게 아리 제안. 낱말 단위로만 줄바꿈(keepWords) — '주세/요'처럼 꺾이던 것
              Text(keepWords('아리 · ${ariOffer(todo).$2}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.captionBold.copyWith(color: AppColors.primaryDark)),
              const SizedBox(height: 3),
              Text(keepWords(ariOffer(todo).$1), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, height: 1.45)),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(child: _btn('나중에', AppColors.bgMuted, AppColors.textBody, onLater)),
                  const SizedBox(width: 6),
                  Expanded(child: _btn('맡기기', AppColors.primary, Colors.white, onGo)),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _btn(String t, Color bg, Color fg, VoidCallback f) => Material(
    color: bg,
    borderRadius: BorderRadius.circular(11),
    child: InkWell(
      onTap: f,
      borderRadius: BorderRadius.circular(11),
      child: SizedBox(height: 44, child: Center(child: Text(t, style: AppTextStyles.btnSm.copyWith(color: fg)))),
    ),
  );
}
