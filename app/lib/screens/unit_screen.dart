import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../engine/topic_ranking.dart';
import '../models/question.dart';
import '../models/syllabus.dart';
import '../theme.dart';
import '../ui/components.dart';
import '../widgets/evidence.dart';
import 'questions_screen.dart';

/// One unit: its mark mix, topics ranked by how often they were asked, and
/// syllabus topics that have never been asked yet.
class UnitScreen extends StatelessWidget {
  const UnitScreen({super.key, required this.unit, required this.questions, required this.subjectId, this.syllabusUnit});
  final int unit;
  final List<Question> questions;
  final String subjectId;
  final SyllabusUnit? syllabusUnit;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final inUnit = questions.where((q) => q.unit == unit).toList();
    final clusters = clusterByKey(inUnit);
    final ranking = rankTopics(inUnit, currentYear: DateTime.now().year);
    final missing = neverAskedTopics(syllabusUnit?.topics ?? const [], inUnit);
    final sources = inUnit.map((q) => q.paperId).toSet().length;
    int mix(bool Function(int) f) => clusters.where((c) => f(c.typicalMarks)).length;
    final title = syllabusUnit?.title ?? 'Unit $unit';
    final maxPapers = ranking.isEmpty ? 1 : ranking.map((t) => t.paperCount).reduce((a, b) => a > b ? a : b);

    return LargeTitlePage(
      title: 'Unit $unit',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: RX.serif(22, weight: 500, color: rx.fg2)),
              const SizedBox(height: 4),
              Text('${clusters.length} distinct questions from $sources sources',
                  style: TextStyle(fontSize: 13.5, color: rx.fg3)),
            ]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Row(children: [
              StatTile(value: mix((m) => m > 0 && m <= 2), label: '2-markers'),
              const SizedBox(width: 10),
              StatTile(value: mix((m) => m > 2 && m < 10), label: '5-markers'),
              const SizedBox(width: 10),
              StatTile(value: mix((m) => m >= 10), label: 'long (10–16)', color: RX.heat(5)),
            ]).enter(0),
          ),
        ),
        const SliverToBoxAdapter(child: SectionLabel('Topics, most asked first')),
        if (ranking.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: NoteBanner(text: 'No topics yet. Add the syllabus so questions can be matched to topics.'),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: ranking.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final t = ranking[i];
                return RXCard(
                  onTap: () => pushPage(
                    context,
                    QuestionsScreen(questions: inUnit, subjectId: subjectId, topic: t.topic, title: t.topic, previousTitle: 'Unit $unit'),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  child: Row(children: [
                    HeatRail(t.paperCount, height: 54),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(t.topic, style: RX.serif(17.5, color: rx.fg))),
                          Text(timesLabel(t.paperCount),
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: RX.heat(t.paperCount))),
                        ]),
                        const SizedBox(height: 8),
                        GrowBar(fraction: t.paperCount / maxPapers, color: RX.heat(t.paperCount), height: 4),
                        const SizedBox(height: 8),
                        Wrap(spacing: 5, runSpacing: 4, children: [
                          for (final c in t.chips.take(4)) SourceChip(c),
                          Tag('${t.questionCount} q · ~${t.usualMarks} m', filled: false),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 4),
                    Icon(CupertinoIcons.chevron_right, size: 16, color: rx.fg3),
                  ]),
                ).enter(i + 1);
              },
            ),
          ),
        if (missing.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionLabel('Don’t miss · never asked yet')),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: RXCard(
                color: rx.warn.withValues(alpha: 0.10),
                border: false,
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final m in missing) Tag(m, color: rx.warn),
                ]),
              ),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
          sliver: SliverToBoxAdapter(
            child: SoftButton(
              label: 'All questions in this unit',
              icon: CupertinoIcons.list_bullet,
              expand: true,
              onTap: () => pushPage(
                context,
                QuestionsScreen(questions: questions, subjectId: subjectId, initialUnit: unit, title: 'Unit $unit', previousTitle: 'Unit $unit'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
