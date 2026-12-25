import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../config/app_theme.dart';
import 'app_ui.dart';

/// 움직임 공용 (2026-10, 토스식). 원칙: 짧게(≤0.7초) · 한 화면에 한 번 · 정보가 늦게 보이게 하지 않는다.

/// 움직임 숫자 규칙 (2026-12-14, DESIGN.md '움직임'). 새 애니메이션은 이 값만 쓴다.
/// 들어올 땐 slow, 나갈 땐 fast. 튕김(emph)은 한 화면에 한 곳 — 결과·도착에만.
class AppMotion {
  AppMotion._();

  /// 눌림·닫힘·사라짐
  static const fast = Duration(milliseconds: 160);

  /// 내용 교체·색·체크
  static const base = Duration(milliseconds: 280);

  /// 등장·시트·카드·이동
  static const slow = Duration(milliseconds: 520);

  /// 차트 선·막대 차오름
  static const draw = Duration(milliseconds: 1200);

  /// 평소 곡선
  static const out = Cubic(.2, .8, .2, 1);

  /// 도착 한 곳만 — 살짝 넘쳤다 제자리
  static const emph = Cubic(.3, 1.35, .4, 1);

  /// 남은 시간 표시만
  static const linear = Curves.linear;

  /// 목록 차례 등장 간격 (빨리 지나갈 목록은 staggerFast)
  static const stagger = Duration(milliseconds: 70);
  static const staggerFast = Duration(milliseconds: 40);

  /// 누를 수 있는 것의 눌림 크기
  static const pressScale = .96;

  /// 기기 '움직임 줄이기'가 켜져 있으면 true — 이때는 애니메이션 없이 바로 보여 준다.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// 숫자가 0에서 올라가며 멈춘다 — 화면의 '큰 숫자 하나'에만 쓴다.
class AppCountUp extends StatelessWidget {
  final int value;
  final TextStyle style;
  final String suffix;
  const AppCountUp({
    super.key,
    required this.value,
    required this.style,
    this.suffix = '원',
  });

  static final _fmt = NumberFormat('#,###');

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: AppMotion.slow,
      curve: AppMotion.out,
      builder:
          (_, v, __) => Text('${_fmt.format(v.round())}$suffix', style: style),
    );
  }
}

/// 사진 받아 오는 동안 그 칸에 빛줄기가 왼쪽→오른쪽으로 흐른다 (2026-11-15). 회색 칸만 있으면 '멈춘 것'처럼 보였다.
class AppShimmer extends StatefulWidget {
  final double? width;
  final double? height;
  const AppShimmer({super.key, this.width, this.height});

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300), // 빛줄기 한 바퀴 주기 — 토큰 대신 그대로
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, __) {
      final v = _c.value * 1.6 - 0.3;
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: const [AppColors.bgMuted, AppColors.bgCard, AppColors.bgMuted],
            stops: [
              (v - 0.3).clamp(0.0, 1.0),
              v.clamp(0.0, 1.0),
              (v + 0.3).clamp(0.0, 1.0),
            ],
          ),
        ),
      );
    },
  );
}

/// Image.network 의 frameBuilder 로 쓴다: 받는 동안 빛줄기 → 다 받으면 0.22초에 걸쳐 나타난다.
/// 캐시에서 바로 오면(sync) 그대로. 부모가 크기를 정해 줘야 한다(width·height 또는 Stack expand).
Widget appImageFrame(BuildContext context, Widget child, int? frame, bool sync) {
  if (sync) return child;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      if (frame == null) const Positioned.fill(child: AppShimmer()),
      AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: AppMotion.base,
        curve: AppMotion.out,
        child: child,
      ),
    ],
  );
}

/// [on]이 꺼짐→켜짐으로 바뀌는 순간 [child] 뒤로 레이더 원이 두 번 퍼진다 (한 번만, 0.9초).
/// '오늘 일할 수 있어요'를 켰을 때 "이제 사장님에게 보여요"를 느끼게 (2026-11-15).
class AppRadarPulse extends StatefulWidget {
  final bool on;
  final Widget child;
  const AppRadarPulse({super.key, required this.on, required this.child});

  @override
  State<AppRadarPulse> createState() => _AppRadarPulseState();
}

class _AppRadarPulseState extends State<AppRadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900), // 원 두 개가 퍼지는 맥박 주기 — 토큰 대신 그대로
  );

  @override
  void didUpdateWidget(AppRadarPulse old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      for (final delay in const [0.0, 0.3])
        AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final t = ((_c.value - delay) / (1 - delay)).clamp(0.0, 1.0);
            if (t == 0 || t == 1) return const SizedBox.shrink();
            return IgnorePointer(
              child: Container(
                width: 24 + 72 * t,
                height: 24 + 72 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.5 * (1 - t)),
                    width: 2,
                  ),
                ),
              ),
            );
          },
        ),
      widget.child,
    ],
  );
}

/// 숫자가 늘어나는 순간 한 번 톡 커졌다 돌아온다 (사장님 홈 지원·답장 대기). 처음 그릴 땐 가만히.
class AppBumpNumber extends StatefulWidget {
  final int value;
  final TextStyle style;
  const AppBumpNumber({super.key, required this.value, required this.style});

  @override
  State<AppBumpNumber> createState() => _AppBumpNumberState();
}

class _AppBumpNumberState extends State<AppBumpNumber>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.slow,
  );
  late final Animation<double> _s = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.35).chain(CurveTween(curve: AppMotion.out)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.35, end: 1.0).chain(CurveTween(curve: AppMotion.emph)), weight: 65),
  ]).animate(_c);

  @override
  void didUpdateWidget(AppBumpNumber old) {
    super.didUpdateWidget(old);
    if (widget.value > old.value && !AppMotion.reduced(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _s,
    child: Text('${widget.value}', style: widget.style),
  );
}

/// 목록 줄이 처음 그려질 때 아래에서 살짝 떠오른다. [index]마다 40ms씩 늦게, 8번째부터는 같이.
/// 스크롤로 새로 들어오는 줄엔 다시 재생되지 않게 처음 그려질 때 한 번만.
class AppFadeSlideIn extends StatefulWidget {
  final int index;
  final Widget child;
  const AppFadeSlideIn({super.key, required this.index, required this.child});

  @override
  State<AppFadeSlideIn> createState() => _AppFadeSlideInState();
}

class _AppFadeSlideInState extends State<AppFadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.base,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: AppMotion.out,
  );

  @override
  void initState() {
    super.initState();
    if (widget.index >= 8) {
      _c.value = 1; // 화면 밖에서 스크롤로 들어오는 줄은 바로
    } else {
      Future.delayed(AppMotion.staggerFast * widget.index, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _t,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(_t),
        child: widget.child,
      ),
    );
  }
}

/// 완료 화면 (지원·출근 확정·후기 등). 스낵바 한 줄로 지나가던 좋은 순간을 전체 화면으로.
/// 체크가 튀어나오고 → 제목·설명이 올라온다. 결과: 'primary' · 'secondary' · null(닫기)
Future<String?> showAppSuccess(
  BuildContext context, {
  required String title,
  String? message,
  List<(String, String)> facts = const [],
  required String primaryLabel,
  String? secondaryLabel,
  // 일주이 표정·움직임(12-07 알바생 순간들). motion이 none이면 예전처럼 깡충 + 체크 배지
  IljuiMood mood = IljuiMood.happy,
  IljuiMotion motion = IljuiMotion.none,
}) {
  HapticFeedback.mediumImpact();
  return Navigator.of(context).push<String>(
    PageRouteBuilder(
      opaque: true,
      transitionDuration: AppMotion.base,
      pageBuilder:
          (_, __, ___) => _AppSuccessPage(
            title: title,
            message: message,
            facts: facts,
            primaryLabel: primaryLabel,
            secondaryLabel: secondaryLabel,
            mood: mood,
            motion: motion,
          ),
      transitionsBuilder:
          (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

class _AppSuccessPage extends StatefulWidget {
  final String title;
  final String? message;
  final List<(String, String)> facts;
  final String primaryLabel;
  final String? secondaryLabel;
  final IljuiMood mood;
  final IljuiMotion motion;
  const _AppSuccessPage({
    required this.title,
    this.message,
    required this.facts,
    required this.primaryLabel,
    this.secondaryLabel,
    required this.mood,
    required this.motion,
  });

  @override
  State<_AppSuccessPage> createState() => _AppSuccessPageState();
}

class _AppSuccessPageState extends State<_AppSuccessPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    // 여러 조각을 잇는 순서표 전체 길이. 도착 튕김 조각(0~45%)이 약 slow(400ms)라 그대로 둔다.
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) _c.value = 1; // 움직임 줄이기 켠 분은 다 그려진 채로
  }

  Animation<double> _seg(double a, double b, [Curve c = AppMotion.out]) =>
      CurvedAnimation(parent: _c, curve: Interval(a, b, curve: c));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final own = widget.motion != IljuiMotion.none; // 일주이가 직접 움직이면 깡충·체크는 뺀다
    // 이 화면의 튕김(emph)은 도착 한 곳 — 일주이가 직접 톡 튀면(own) 바깥 크기는 차분하게
    final pop = _seg(0, 0.45, own ? AppMotion.out : AppMotion.emph);
    final draw = _seg(0.2, 0.55);
    final hop = own ? kAlwaysDismissedAnimation : _seg(0.45, 0.8, AppMotion.out);
    final text = _seg(0.35, 0.8);
    final rest = _seg(0.55, 1);
    final face = MediaQuery.sizeOf(context).height < 640 ? 72.0 : 120.0; // 짧은 화면은 근무 내용이 먼저 보이게

    Widget rise(Animation<double> a, Widget child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(a),
        child: child,
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.bgCard,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: '닫기',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              // 글자가 크거나 날짜가 많으면 가운데만 스크롤, 버튼은 늘 아래에(12-25: 320·큰 글씨에서 급여·버튼이 잘렸다)
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: box.maxWidth),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
              // 신남 일주이가 튀어나와 한 번 깡충 + 체크 배지 (2026-11 리브랜딩)
              ScaleTransition(
                scale: pop,
                child: AnimatedBuilder(
                  animation: hop,
                  builder:
                      (_, child) => Transform.translate(
                        offset: Offset(0, -18 * math.sin(math.pi * hop.value)),
                        child: child,
                      ),
                  child: SizedBox(
                    width: face,
                    height: face,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Iljui(size: face, mood: widget.mood, motion: widget.motion),
                        if (!own) Positioned(
                          right: 0,
                          bottom: 4,
                          child: Container(
                            width: face * 0.3,
                            height: face * 0.3,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.bgCard, width: 3),
                            ),
                            child: AnimatedBuilder(
                              animation: draw,
                              builder:
                                  (_, __) => CustomPaint(
                                    painter: _CheckPainter(draw.value),
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: face < 100 ? 16 : 28),
              rise(
                text,
                Text(
                  keepWords(widget.title),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h1,
                ),
              ),
              if (widget.message != null) ...[
                const SizedBox(height: 10),
                rise(
                  text,
                  Text(
                    keepWords(widget.message!),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body1.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
              if (widget.facts.isNotEmpty) ...[
                SizedBox(height: face < 100 ? 16 : 28),
                rise(
                  rest,
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.bgMuted,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Column(
                      children: [
                        for (final (k, v) in widget.facts)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 64,
                                  child: Text(k, style: AppTextStyles.body2),
                                ),
                                Expanded(
                                  child: Text(
                                    v,
                                    textAlign: TextAlign.right,
                                    style: AppTextStyles.body1.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              FadeTransition(
                opacity: rest,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppPressScale(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 54),
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, 'primary'),
                          child: Text(widget.primaryLabel),
                        ),
                      ),
                    ),
                    if (widget.secondaryLabel != null) ...[
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'secondary'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        child: Text(widget.secondaryLabel!),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  final double t;
  _CheckPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final w = size.width;
    final path =
        Path()
          ..moveTo(w * 0.28, w * 0.52)
          ..lineTo(w * 0.44, w * 0.67)
          ..lineTo(w * 0.73, w * 0.37);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.085
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}
