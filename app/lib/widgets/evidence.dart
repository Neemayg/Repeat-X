import 'package:flutter/material.dart';

import '../models/question.dart';
import '../theme.dart';

/// Shared pieces for showing evidence: provenance chips and the heat rail.
class SourceChip extends StatelessWidget {
  const SourceChip(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: RX.raised, borderRadius: BorderRadius.circular(5)),
        child: Text(text, style: const TextStyle(fontSize: 11.5, color: Color(0xFFC6CCDA))),
      );
}

class MarksTag extends StatelessWidget {
  const MarksTag(this.marks, {super.key});
  final int marks;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: marks >= 10 ? const Color(0xFF4A4434) : RX.line),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(marks == 0 ? '?m' : '${marks}m',
            style: TextStyle(fontSize: 11.5, color: marks >= 10 ? RX.accent : RX.fg2)),
      );
}

String timesLabel(int papers) => papers <= 1 ? 'once' : '$papers×';

/// One ranked question: heat rail, wording, count, source chips, usual marks.
class ClusterRow extends StatelessWidget {
  const ClusterRow({super.key, required this.cluster, required this.onTap, this.maxChips = 2});
  final QuestionCluster cluster;
  final VoidCallback onTap;
  final int maxChips;

  @override
  Widget build(BuildContext context) {
    final n = cluster.paperCount;
    final chips = cluster.chips;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222838)))),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 3, decoration: BoxDecoration(color: RX.heat(n), borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cluster.canonicalText,
                    style: RX.serif(16, weight: FontWeight.w400, color: n > 1 ? RX.fg : const Color(0xFFC6CCDA))),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(timesLabel(n),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: n > 1 ? RX.heat(n) : RX.fg2)),
                  for (final c in chips.take(maxChips)) SourceChip(c),
                  if (chips.length > maxChips)
                    Text('+${chips.length - maxChips}', style: const TextStyle(fontSize: 11.5, color: RX.fg2)),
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
