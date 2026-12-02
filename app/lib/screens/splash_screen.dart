import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The opening moment: three paper sheets rise and fan out, a heat dot lands
/// on the top one (the question that repeats), and the wordmark settles in.
/// Then it fades into the app. Tap to skip; much shorter with Reduce Motion.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.next});
  final Widget next;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _go();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.of(context).disableAnimations) _c.duration = const Duration(milliseconds: 500);
      _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 520),
      pageBuilder: (_, __, ___) => widget.next,
      transitionsBuilder: (_, a, __, child) {
        final t = CurvedAnimation(parent: a, curve: Motion.curve);
        return FadeTransition(
          opacity: t,
          child: ScaleTransition(scale: Tween(begin: 1.03, end: 1.0).animate(t), child: child),
        );
      },
    ));
  }

  /// Progress of a sub-animation running from [start] to [end] (0–1) of the whole.
  double _seg(double start, double end, {Curve curve = Motion.curve}) =>
      curve.transform(((_c.value - start) / (end - start)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      backgroundColor: rx.bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: Center(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final rise = _seg(0.0, 0.42, curve: Motion.emphasized);
              final fan = _seg(0.22, 0.62, curve: Motion.emphasized);
              final dot = _seg(0.5, 0.72, curve: Curves.elasticOut);
              final word = _seg(0.55, 0.9);
              final out = _seg(0.9, 1.0);
              return Opacity(
                opacity: 1 - out * 0.15,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 160,
                    height: 150,
                    child: Stack(alignment: Alignment.center, children: [
                      for (var i = 0; i < 3; i++) _sheet(context, i, rise, fan),
                      // The heat dot: the question that keeps coming back.
                      Positioned(
                        top: 34 - 18 * rise,
                        right: 44,
                        child: Transform.scale(
                          scale: dot,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: RX.heat(5),
                              shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: RX.heat(5).withValues(alpha: 0.5), blurRadius: 14 * dot)],
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 26),
                  Opacity(
                    opacity: word,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - word)),
                      child: Text(
                        'RepeatX',
                        style: RX.serif(40, weight: 600, color: rx.fg).copyWith(letterSpacing: 2.5 - 3.3 * word),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Opacity(
                    opacity: _seg(0.68, 0.95),
                    child: Text('Know what your exams repeat', style: TextStyle(fontSize: 14.5, color: rx.fg2)),
                  ),
                ]),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sheet(BuildContext context, int i, double rise, double fan) {
    final rx = context.rx;
    // Back sheets first; the front one ends upright.
    final angle = (i - 2) * 0.16 * fan;
    final dx = (i - 2) * 16.0 * fan;
    final dy = 60 * (1 - rise) + (2 - i) * 4.0;
    final opacity = (rise * 1.4 - (2 - i) * 0.15).clamp(0.0, 1.0);
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(dx, dy),
        child: Transform.rotate(
          angle: angle,
          alignment: Alignment.bottomCenter,
          child: Container(
            width: 92,
            height: 118,
            padding: const EdgeInsets.fromLTRB(13, 16, 13, 12),
            decoration: ShapeDecoration(
              color: Color.lerp(rx.paper, rx.paperLine, (2 - i) * 0.18),
              shape: RX.shape(r: 9),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: context.isDark ? 0.45 : 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: i == 2
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final w in const [0.85, 0.6, 0.75, 0.5, 0.7])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: FractionallySizedBox(
                          widthFactor: w * math.min(1.0, rise * 1.2),
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(color: rx.paperLine, borderRadius: BorderRadius.circular(3)),
                          ),
                        ),
                      ),
                  ])
                : null,
          ),
        ),
      ),
    );
  }
}
