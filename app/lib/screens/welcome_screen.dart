import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../main.dart';
import '../theme.dart';
import '../ui/components.dart';
import 'subjects_screen.dart';

/// First launch only: three short pages, then straight into the app.
/// No sign-up and no key — everything works on the phone.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _copy = [
    ('Find what your exams repeat', 'Add past MST and End Sem papers. RepeatX shows which questions keep coming back — and exactly where.'),
    ('Every question, sorted by unit', 'Your syllabus, papers, IMP lists and notes land in Units 1–5, with the 2, 5 and 16-mark mix of each.'),
    ('Practise the real paper', 'Generate MST-1, MST-2 and End Sem papers in your college’s format, from the questions that matter most.'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    Haptics.success();
    await ServicesScope.of(context).keys.savePref('onboarded', '1');
    if (!mounted) return;
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: Motion.slow,
      pageBuilder: (_, __, ___) => const SubjectsScreen(),
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Motion.curve),
        child: child,
      ),
    ));
  }

  void _next() {
    if (_page == _copy.length - 1) {
      _start();
    } else {
      _pages.nextPage(duration: Motion.slow, curve: Motion.curve);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      backgroundColor: rx.bg,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerRight,
            child: AnimatedOpacity(
              opacity: _page < _copy.length - 1 ? 1 : 0,
              duration: Motion.medium,
              child: CupertinoButton(
                onPressed: _page < _copy.length - 1 ? _start : null,
                child: Text('Skip', style: TextStyle(color: rx.fg2, fontSize: 16)),
              ),
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _copy.length,
              onPageChanged: (i) {
                Haptics.tap();
                setState(() => _page = i);
              },
              itemBuilder: (_, i) => _Page(index: i, title: _copy[i].$1, body: _copy[i].$2, active: _page == i),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < _copy.length; i++)
              AnimatedContainer(
                duration: Motion.medium,
                curve: Motion.curve,
                margin: const EdgeInsets.symmetric(horizontal: 3.5),
                width: _page == i ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: _page == i ? rx.fg : rx.fg3.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 10),
            child: PrimaryButton(
              label: _page == _copy.length - 1 ? 'Get started' : 'Continue',
              onTap: _next,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(CupertinoIcons.lock_fill, size: 12, color: rx.fg3),
              const SizedBox(width: 5),
              Text('Free · works offline · your files stay on this phone',
                  style: TextStyle(fontSize: 12.5, color: rx.fg3)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.index, required this.title, required this.body, required this.active});
  final int index;
  final String title;
  final String body;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          height: 270,
          child: active
              ? switch (index) {
                  0 => const _RepeatsArt(),
                  1 => const _UnitsArt(),
                  _ => const _PaperArt(),
                }
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 34),
        Text(title, textAlign: TextAlign.center, style: RX.serif(31, weight: 560, color: rx.fg)),
        const SizedBox(height: 12),
        Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.45, color: rx.fg2)),
      ]),
    );
  }
}

/// Question rows sliding in with their repeat counts.
class _RepeatsArt extends StatelessWidget {
  const _RepeatsArt();
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    const rows = [
      ('Explain addressing modes with examples', 4, 'ES ’24 · ES ’23 · MST1'),
      ('Differentiate RISC and CISC', 3, 'ES ’24 · MST1 ’23'),
      ('Set-associative cache mapping', 3, 'ES ’23 · MST2'),
      ('What is an ALU?', 2, 'ES ’24 · ES ’23'),
    ];
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (final (i, r) in rows.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RXCard(
            padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
            child: Row(children: [
              HeatRail(r.$2, height: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: RX.serif(15, color: rx.fg)),
                  const SizedBox(height: 3),
                  Text(r.$3, style: TextStyle(fontSize: 11.5, color: rx.fg3)),
                ]),
              ),
              Text('${r.$2}×', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: RX.heat(r.$2))),
            ]),
          ),
        ).animate(delay: (120 * i).ms).fadeIn(duration: 400.ms).moveX(begin: 30, end: 0, curve: Motion.curve),
    ]);
  }
}

/// Five unit bars growing to their question counts.
class _UnitsArt extends StatelessWidget {
  const _UnitsArt();
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    const units = [('Introduction', 0.9, 4), ('CPU', 0.62, 3), ('Control unit', 0.45, 2), ('Memory', 0.8, 5), ('I/O', 0.35, 2)];
    return RXCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, u) in units.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 13),
            child: Row(children: [
              SizedBox(width: 22, child: Text('${i + 1}', style: RX.serif(17, color: rx.fg2))),
              SizedBox(width: 92, child: Text(u.$1, style: TextStyle(fontSize: 13.5, color: rx.fg))),
              Expanded(child: GrowBar(fraction: u.$2, color: RX.heat(u.$3), height: 9)),
            ]),
          ).animate(delay: (90 * i).ms).fadeIn(duration: 350.ms),
      ]),
    );
  }
}

/// A paper sheet rising with its printed questions.
class _PaperArt extends StatelessWidget {
  const _PaperArt();
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    Widget line(double w, {double h = 7}) => Container(
          width: w,
          height: h,
          margin: const EdgeInsets.only(bottom: 9),
          decoration: BoxDecoration(color: rx.paperLine, borderRadius: BorderRadius.circular(4)),
        );
    return Center(
      child: Container(
        width: 210,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: ShapeDecoration(
          color: rx.paper,
          shape: RX.shape(r: 10),
          shadows: const [BoxShadow(color: Color(0x33000000), blurRadius: 30, offset: Offset(0, 14))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Center(child: Text('End Semester', style: RX.serif(16, weight: 600, color: rx.paperInk))),
          const SizedBox(height: 4),
          Center(child: Text('Max. Marks: 100 · 3 h', style: TextStyle(fontSize: 10, color: rx.paperSoft))),
          const SizedBox(height: 14),
          Text('PART A', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 1, color: rx.paperInk)),
          const SizedBox(height: 8),
          line(160), line(120), line(150),
          const SizedBox(height: 6),
          Text('PART B', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 1, color: rx.paperInk)),
          const SizedBox(height: 8),
          line(165), line(140), line(100),
        ]),
      )
          .animate()
          .moveY(begin: 60, end: 0, duration: 650.ms, curve: Motion.emphasized)
          .fadeIn(duration: 400.ms)
          .then()
          .shimmer(duration: 1100.ms, color: Colors.white.withValues(alpha: 0.5)),
    );
  }
}
