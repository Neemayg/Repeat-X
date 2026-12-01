import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme.dart';

/// Haptics, used sparingly: selection for taps, success for finished work.
abstract final class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void soft() => HapticFeedback.lightImpact();
  static void success() => HapticFeedback.mediumImpact();
}

/// Pushes with the native iOS transition (edge swipe back, parallax).
Future<T?> pushPage<T>(BuildContext context, Widget page, {bool fullscreen = false}) =>
    Navigator.of(context).push<T>(CupertinoPageRoute<T>(builder: (_) => page, fullscreenDialog: fullscreen));

/// Staggered entrance for list items: a short fade and rise.
extension Entrance on Widget {
  Widget enter(int index, {double rise = 14}) => animate(delay: (36 * index.clamp(0, 10)).ms)
      .fadeIn(duration: 340.ms, curve: Motion.curve)
      .moveY(begin: rise, end: 0, duration: 420.ms, curve: Motion.curve);
}

/// Shrinks a little under the finger, like iOS buttons and cards.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.97, this.haptic = true});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              Haptics.soft();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: _down ? const Duration(milliseconds: 90) : Motion.medium,
        curve: _down ? Curves.easeOut : Motion.emphasized,
        child: AnimatedOpacity(
          opacity: _down ? 0.86 : 1,
          duration: Motion.fast,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A rounded (superellipse) surface. Tappable when [onTap] is set.
class RXCard extends StatelessWidget {
  const RXCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.radius = RX.radius,
    this.border = true,
  });
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsets padding;
  final Color? color;
  final double radius;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final box = DecoratedBox(
      decoration: ShapeDecoration(
        color: color ?? rx.surface,
        shape: RX.shape(r: radius, side: border && context.isDark ? rx.separator : null),
        shadows: context.isDark
            ? null
            : const [BoxShadow(color: Color(0x0F000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null && onLongPress == null) return box;
    return Pressable(onTap: onTap, onLongPress: onLongPress, child: box);
  }
}

/// A screen with an iOS large title that collapses into the bar on scroll.
class LargeTitlePage extends StatelessWidget {
  const LargeTitlePage({
    super.key,
    required this.title,
    required this.slivers,
    this.trailing,
    this.leading,
    this.previousTitle,
    this.bottom,
    this.titleHero,
  });
  final String title;
  final List<Widget> slivers;
  final Widget? trailing;
  final Widget? leading;
  final String? previousTitle;
  final Widget? bottom;

  /// When set, the large title flies in from a card with the same tag.
  final Object? titleHero;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final titleText = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    return Scaffold(
      backgroundColor: rx.bg,
      bottomNavigationBar: bottom,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: titleHero == null
                ? titleText
                : Hero(
                    tag: titleHero!,
                    flightShuttleBuilder: (_, anim, __, ___, ____) => Material(
                      type: MaterialType.transparency,
                      child: DefaultTextStyle(
                        style: RX.serif(30, weight: 560, color: rx.fg),
                        child: titleText,
                      ),
                    ),
                    child: Material(type: MaterialType.transparency, child: titleText),
                  ),
            middle: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            alwaysShowMiddle: false,
            previousPageTitle: previousTitle,
            leading: leading,
            trailing: trailing,
            backgroundColor: rx.bg.withValues(alpha: 0.8),
            border: Border(bottom: BorderSide(color: rx.separator, width: 0.5)),
            transitionBetweenRoutes: titleHero == null,
          ),
          ...slivers,
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 28)),
        ],
      ),
    );
  }
}

/// Small round icon button for navigation bars.
class BarButton extends StatelessWidget {
  const BarButton({super.key, required this.icon, required this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Semantics(
      button: true,
      label: tooltip,
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.only(left: 6),
          decoration: BoxDecoration(color: rx.raised, shape: BoxShape.circle),
          child: Icon(icon, size: 19, color: rx.tint),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onTap, this.icon, this.busy = false, this.busyLabel});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final enabled = onTap != null && !busy;
    return Pressable(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: Motion.medium,
        curve: Motion.curve,
        height: 54,
        decoration: ShapeDecoration(
          color: enabled || busy ? rx.primary : rx.raised,
          shape: RX.shape(r: 16),
        ),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.curve,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(a), child: child),
          ),
          child: Row(
            key: ValueKey(busy),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: rx.onPrimary),
                )
              else if (icon != null)
                Icon(icon, size: 20, color: enabled ? rx.onPrimary : rx.fg3),
              if (busy || icon != null) const SizedBox(width: 9),
              Text(
                busy ? (busyLabel ?? label) : label,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: enabled || busy ? rx.onPrimary : rx.fg3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tinted, lower-emphasis button.
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onTap, this.icon, this.busy = false, this.expand = false});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final row = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy)
        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: rx.tint))
      else if (icon != null)
        Icon(icon, size: 18, color: rx.tint),
      if (busy || icon != null) const SizedBox(width: 7),
      Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: rx.tint, letterSpacing: -0.2)),
    ]);
    return Pressable(
      onTap: busy ? null : onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(color: rx.tint.withValues(alpha: 0.13), shape: RX.shape(r: 13)),
        child: row,
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(20, 26, 20, 10)});
  final String text;
  final Widget? trailing;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: padding,
      child: Row(children: [
        Expanded(
          child: Text(text.toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.1, color: rx.fg3)),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// iOS segmented control in the app's colours.
class Segmented<T extends Object> extends StatelessWidget {
  const Segmented({super.key, required this.value, required this.items, required this.onChanged});
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        backgroundColor: rx.raised,
        thumbColor: context.isDark ? const Color(0xFF2C3446) : Colors.white,
        padding: const EdgeInsets.all(3),
        children: {
          for (final e in items.entries)
            e.key: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text(
                e.value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: e.key == value ? FontWeight.w600 : FontWeight.w500,
                  color: e.key == value ? rx.fg : rx.fg2,
                ),
              ),
            ),
        },
        onValueChanged: (v) {
          if (v == null) return;
          Haptics.tap();
          onChanged(v);
        },
      ),
    );
  }
}

/// Selectable capsule used for filters.
class FilterPill extends StatelessWidget {
  const FilterPill({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Pressable(
      onTap: onTap,
      scale: 0.94,
      child: AnimatedContainer(
        duration: Motion.medium,
        curve: Motion.curve,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: ShapeDecoration(
          color: selected ? rx.primary : rx.raised,
          shape: const StadiumBorder(),
        ),
        child: Text(label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: selected ? rx.onPrimary : rx.fg2,
            )),
      ),
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color, this.filled = true});
  final String text;
  final Color? color;
  final bool filled;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final c = color ?? rx.fg2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: ShapeDecoration(
        color: filled ? c.withValues(alpha: 0.13) : null,
        shape: RX.shape(r: 6, side: filled ? null : c.withValues(alpha: 0.5)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c)),
    );
  }
}

/// Count that rolls up when it first appears.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.style});
  final int value;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: const Duration(milliseconds: 700),
        curve: Motion.curve,
        builder: (_, v, __) => Text('${v.round()}', style: style),
      );
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.value, required this.label, this.color});
  final int value;
  final String label;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Expanded(
      child: RXCard(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CountUp(value, style: RX.serif(28, weight: 560, color: color ?? rx.fg)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 12.5, color: rx.fg2)),
        ]),
      ),
    );
  }
}

/// Vertical heat bar beside a row.
class HeatRail extends StatelessWidget {
  const HeatRail(this.count, {super.key, this.height = 40});
  final int count;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
        width: 4,
        height: height,
        decoration: BoxDecoration(color: RX.heat(count), borderRadius: BorderRadius.circular(2)),
      );
}

/// A bar that grows to [fraction] when it appears.
class GrowBar extends StatelessWidget {
  const GrowBar({super.key, required this.fraction, required this.color, this.height = 6});
  final double fraction;
  final Color color;
  final double height;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Stack(children: [
        Container(height: height, color: rx.raised),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: fraction.clamp(0, 1)),
          duration: const Duration(milliseconds: 750),
          curve: Motion.curve,
          builder: (_, f, __) => FractionallySizedBox(
            widthFactor: f,
            child: Container(height: height, color: color),
          ),
        ),
      ]),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction});
  final IconData icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 76,
          height: 76,
          decoration: ShapeDecoration(color: rx.raised, shape: RX.shape(r: 24)),
          child: Icon(icon, size: 34, color: rx.tint),
        )
            .animate()
            .scale(begin: const Offset(0.8, 0.8), duration: 500.ms, curve: Motion.emphasized)
            .fadeIn(duration: 300.ms),
        const SizedBox(height: 20),
        Text(title, textAlign: TextAlign.center, style: RX.serif(24, color: rx.fg)),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.45, color: rx.fg2)),
        if (action != null) ...[
          const SizedBox(height: 22),
          SizedBox(width: 240, child: PrimaryButton(label: action!, icon: CupertinoIcons.add, onTap: onAction)),
        ],
      ]).animate().fadeIn(duration: 380.ms).moveY(begin: 10, end: 0, curve: Motion.curve),
    );
  }
}

/// A soft note in the flow of a page.
class NoteBanner extends StatelessWidget {
  const NoteBanner({super.key, required this.text, this.icon = CupertinoIcons.info_circle, this.color});
  final String text;
  final IconData icon;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final c = color ?? rx.fg2;
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: ShapeDecoration(color: c.withValues(alpha: 0.10), shape: RX.shape(r: 14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: c),
        const SizedBox(width: 9),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: rx.fg))),
      ]),
    );
  }
}

/// Bottom sheet with the app's shape and a drag handle.
Future<T?> showSheet<T>(BuildContext context, {required WidgetBuilder builder}) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: builder(ctx),
      ),
    );

/// Placeholder block that shimmers while content loads.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.height = 72, this.radius = RX.radius});
  final double height;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      height: height,
      decoration: ShapeDecoration(color: rx.surface, shape: RX.shape(r: radius)),
    ).animate(onPlay: (c) => c.repeat()).shimmer(duration: 1200.ms, color: rx.raised);
  }
}

/// Grouped settings-style list (iOS inset grouped).
class GroupedList extends StatelessWidget {
  const GroupedList({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return RXCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Padding(padding: const EdgeInsets.only(left: 16), child: Divider(color: rx.separator)),
          children[i],
        ],
      ]),
    );
  }
}

class GroupedRow extends StatelessWidget {
  const GroupedRow({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.destructive = false});
  final String title;
  final String? subtitle;
  final IconData? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(children: [
        if (leading != null) ...[
          Icon(leading, size: 20, color: destructive ? rx.danger : rx.tint),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 16, color: destructive ? rx.danger : rx.fg)),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(subtitle!, style: TextStyle(fontSize: 13, height: 1.35, color: rx.fg2)),
            ],
          ]),
        ),
        if (trailing != null) trailing! else if (onTap != null) Icon(CupertinoIcons.chevron_right, size: 16, color: rx.fg3),
      ]),
    );
    return onTap == null ? row : Pressable(onTap: onTap, scale: 0.985, child: row);
  }
}
