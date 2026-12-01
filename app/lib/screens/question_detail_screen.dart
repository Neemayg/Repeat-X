import 'package:flutter/material.dart';

import '../models/question.dart';
import '../theme.dart';
import '../widgets/evidence.dart';

/// One repeated question: how often, where exactly, and every wording.
class QuestionDetailScreen extends StatelessWidget {
  const QuestionDetailScreen({super.key, required this.cluster});
  final QuestionCluster cluster;

  @override
  Widget build(BuildContext context) {
    final n = cluster.paperCount;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 4, 22, 28), children: [
        Text(cluster.canonicalText, style: RX.serif(24)),
        const SizedBox(height: 14),
        Wrap(spacing: 7, runSpacing: 6, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: RX.heat(n), borderRadius: BorderRadius.circular(7)),
            child: Text(n <= 1 ? 'ASKED ONCE' : 'ASKED IN $n PAPERS',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1A0E08))),
          ),
          if (cluster.unit != null) SourceChip('Unit ${cluster.unit}'),
          if (cluster.topic != null) SourceChip(cluster.topic!),
        ]),
        const SizedBox(height: 24),
        const _Label('WHERE IT WAS ASKED'),
        const SizedBox(height: 9),
        Container(
          decoration: BoxDecoration(
            color: RX.surface,
            border: Border.all(color: RX.line),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(children: [
            for (final (i, q) in cluster.variants.indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: i == cluster.variants.length - 1
                    ? null
                    : const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222838)))),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${q.source.label}${q.year == null ? '' : ' ${q.year}'} · Q${q.number}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    q.marks == 0 ? '—' : '${q.marks}${q.split.length > 1 ? ' · ${q.split.join('+')}' : ''}',
                    style: TextStyle(fontSize: 13, color: q.marks >= 10 ? RX.accent : RX.fg2),
                  ),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        const _Label('HOW IT WAS WORDED'),
        const SizedBox(height: 9),
        for (final q in cluster.variants)
          Container(
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: RX.surface,
              border: Border.all(color: RX.line),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 54,
                child: Text(q.chip, style: const TextStyle(fontSize: 11, color: RX.fg3)),
              ),
              Expanded(child: Text(q.text, style: RX.serif(14, weight: FontWeight.w400, color: const Color(0xFFC6CCDA)))),
            ]),
          ),
        const SizedBox(height: 18),
        const _Label('ANSWER IN YOUR NOTES'),
        const SizedBox(height: 9),
        const Text('Linking questions to the exact pages of your notes comes in Phase 4.',
            style: TextStyle(fontSize: 13, color: RX.fg3)),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: RX.fg3));
}
