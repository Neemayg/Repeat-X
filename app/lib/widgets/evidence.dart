import 'package:flutter/material.dart';

import '../models/question.dart';
import '../theme.dart';
import '../ui/components.dart';

/// Provenance chip: one past paper, e.g. "ES ’24".
class SourceChip extends StatelessWidget {
  const SourceChip(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Tag(text);
}

class MarksTag extends StatelessWidget {
  const MarksTag(this.marks, {super.key});
  final int marks;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Tag(marks == 0 ? '? m' : '$marks m', color: marks >= 10 ? rx.tint : rx.fg2, filled: false);
  }
}

String timesLabel(int papers) => papers <= 1 ? 'once' : '$papers×';

/// One ranked question: heat rail, wording, repeat count, sources, usual marks.
class ClusterRow extends StatelessWidget {
  const ClusterRow({super.key, required this.cluster, required this.onTap, this.maxChips = 3});
  final QuestionCluster cluster;
  final VoidCallback onTap;
  final int maxChips;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final n = cluster.paperCount;
    final chips = cluster.chips;
    return Pressable(
      onTap: onTap,
      scale: 0.985,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 3.5, decoration: BoxDecoration(color: RX.heat(n), borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  cluster.canonicalText,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: RX.serif(16.5, weight: 420, height: 1.3, color: n > 1 ? rx.fg : rx.fg2),
                ),
                const SizedBox(height: 9),
                Wrap(spacing: 6, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(
                    timesLabel(n),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n > 1 ? RX.heat(n) : rx.fg3),
                  ),
                  for (final c in chips.take(maxChips)) SourceChip(c),
                  if (chips.length > maxChips) Tag('+${chips.length - maxChips}'),
                  MarksTag(cluster.typicalMarks),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
