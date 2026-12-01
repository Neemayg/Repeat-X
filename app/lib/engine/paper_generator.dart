import 'dart:math' as math;

import '../models/exam_format.dart';
import '../models/question.dart';

class PaperAlternative {
  const PaperAlternative({
    required this.letter,
    required this.marks,
    required this.unit,
    this.cluster,
    this.second,
  });

  /// "a" / "b" for internal choice, null otherwise.
  final String? letter;
  final int marks;
  final int? unit;

  /// The evidence behind this question; null means the slot needs an
  /// AI-drafted question (or more papers).
  final QuestionCluster? cluster;

  /// A long slot built from two shorter questions, printed as (i) and (ii)
  /// with the marks split — how End Sem 16-markers are often set (8 + 8).
  final QuestionCluster? second;

  bool get needsDraft => cluster == null;
  bool get isSplit => second != null;

  /// Marks of each part: [16] or [8, 8].
  List<int> get partMarks => isSplit ? [marks - marks ~/ 2, marks ~/ 2] : [marks];

  /// Stable id for this question in the paper, e.g. "12b".
  String id(int slotNumber) => '$slotNumber${letter ?? ''}';
}

class PaperSlot {
  const PaperSlot({required this.number, required this.alternatives});
  final int number;
  final List<PaperAlternative> alternatives;
}

class GeneratedSection {
  const GeneratedSection({required this.rule, required this.slots});
  final SectionRule rule;
  final List<PaperSlot> slots;
}

class GeneratedPaper {
  const GeneratedPaper({
    required this.format,
    required this.seed,
    required this.sections,
    required this.warnings,
  });
  final ExamFormat format;
  final int seed;
  final List<GeneratedSection> sections;
  final List<String> warnings;

  Iterable<PaperAlternative> get alternatives =>
      sections.expand((s) => s.slots).expand((s) => s.alternatives);
}

/// Builds a mock paper from ranked clusters, obeying the format's rules.
///
/// Selection is weighted-random among the strongest candidates, so each seed
/// gives a different but evidence-based paper; the same seed reproduces it.
class PaperGenerator {
  PaperGenerator({
    required this.currentYear,
    this.marksTolerance = 3.0,
    this.exactMarksBonus = 1.6,
    this.candidatePool = 4,
  });

  final int currentYear;

  /// A question usually worth m may fill a slot worth up to m × tolerance
  /// (3.0: a 2-marker can fill a 5-mark slot, a 5-marker cannot fill a 16).
  final double marksTolerance;
  final double exactMarksBonus;

  /// How many top candidates the random draw chooses between.
  final int candidatePool;

  GeneratedPaper generate({
    required List<QuestionCluster> clusters,
    required ExamFormat format,
    int seed = 0,
  }) {
    final random = math.Random(seed);
    final used = <String>{};
    final warnings = <String>[];
    final sections = <GeneratedSection>[];
    var slotNumber = 1;
    final allowed = format.units.toSet();

    for (final rule in format.sections) {
      final slots = <PaperSlot>[];
      for (var i = 0; i < rule.printed; i++) {
        final int? targetUnit = switch (rule.unitPlan) {
          UnitPlan.onePerUnit => i < format.units.length ? format.units[i] : null,
          UnitPlan.spread => format.units[i % format.units.length],
          UnitPlan.pooled => null,
        };
        final alternatives = <PaperAlternative>[];
        for (var k = 0; k < rule.alternativesPerSlot; k++) {
          final letter = rule.alternativesPerSlot > 1 ? (k == 0 ? 'a' : 'b') : null;
          final args = (
            clusters: clusters,
            allowed: allowed,
            targetUnit: targetUnit,
            strict: rule.unitPlan == UnitPlan.onePerUnit,
          );
          QuestionCluster? second;
          var picked = rule.marks >= 10
              ? _pick(
                  clusters: args.clusters,
                  marks: rule.marks,
                  allowedUnits: args.allowed,
                  targetUnit: args.targetUnit,
                  strictUnit: args.strict,
                  used: used,
                  random: random,
                  fits: (c) => _isLong(c, rule.marks),
                )
              : null;
          if (picked == null && rule.marks >= 10) {
            // No real long question here: pair two mid-length ones, 8 + 8.
            final half = rule.marks ~/ 2;
            final first = _pick(
              clusters: clusters,
              marks: half,
              allowedUnits: allowed,
              targetUnit: targetUnit,
              strictUnit: args.strict,
              used: used,
              random: random,
              fits: (c) => _isMid(c, half),
            );
            if (first != null) {
              final other = _pick(
                clusters: clusters,
                marks: half,
                allowedUnits: allowed,
                targetUnit: first.unit,
                strictUnit: true,
                used: {...used, first.key},
                random: random,
                fits: (c) => _isMid(c, half),
              );
              if (other != null) {
                picked = first;
                second = other;
                used.add(other.key);
              }
            }
          }
          picked ??= _pick(
            clusters: clusters,
            marks: rule.marks,
            allowedUnits: allowed,
            targetUnit: targetUnit,
            strictUnit: rule.unitPlan == UnitPlan.onePerUnit,
            used: used,
            random: random,
          );
          if (picked != null) used.add(picked.key);
          if (picked == null) {
            warnings.add('${rule.name} Q$slotNumber${letter ?? ''}: no unused '
                '${rule.marks}-mark question for '
                '${targetUnit == null ? 'these units' : 'Unit $targetUnit'}.');
          }
          alternatives.add(PaperAlternative(
            letter: letter,
            marks: rule.marks,
            // A pooled gap still gets a unit, so a draft knows what to cover.
            unit: picked?.unit ?? targetUnit ?? format.units[i % format.units.length],
            cluster: picked,
            second: second,
          ));
        }
        slots.add(PaperSlot(number: slotNumber++, alternatives: alternatives));
      }
      sections.add(GeneratedSection(rule: rule, slots: slots));
    }
    return GeneratedPaper(format: format, seed: seed, sections: sections, warnings: warnings);
  }

  QuestionCluster? _pick({
    required List<QuestionCluster> clusters,
    required int marks,
    required Set<int> allowedUnits,
    required int? targetUnit,
    required bool strictUnit,
    required Set<String> used,
    required math.Random random,
    bool Function(QuestionCluster)? fits,
  }) {
    final available = clusters
        .where((c) => !used.contains(c.key))
        .where((c) => c.unit != null && allowedUnits.contains(c.unit))
        .where(fits ?? (c) => _plausible(c, marks))
        .toList();

    List<QuestionCluster> tier = available;
    if (targetUnit != null) {
      final inUnit = available.where((c) => c.unit == targetUnit).toList();
      // End Sem Part B: slot n must come from unit n — never borrow.
      if (strictUnit || inUnit.isNotEmpty) tier = inUnit;
    }
    if (tier.isEmpty) return null;

    tier.sort((a, b) => _rank(b, marks).compareTo(_rank(a, marks)));
    final pool = tier.take(candidatePool).toList();
    final weights = pool.map((c) => _rank(c, marks)).toList();
    final total = weights.fold(0.0, (a, b) => a + b);
    var r = random.nextDouble() * total;
    for (var i = 0; i < pool.length; i++) {
      r -= weights[i];
      if (r <= 0) return pool[i];
    }
    return pool.last;
  }

  /// Asked as a long answer before (at least 60% of the slot, e.g. 10 of 16).
  bool _isLong(QuestionCluster c, int marks) =>
      c.marksHistogram.containsKey(marks) || c.marksHistogram.keys.any((m) => m >= marks * 0.6);

  /// Fits one half of a split long question (e.g. 4–10 marks for an 8).
  bool _isMid(QuestionCluster c, int half) {
    final t = c.typicalMarks;
    return t >= half / 2 && t <= half * 1.25;
  }

  bool _plausible(QuestionCluster c, int marks) {
    if (c.marksHistogram.containsKey(marks)) return true;
    final t = c.typicalMarks;
    final ratio = math.max(t, marks) / math.max(1, math.min(t, marks));
    return ratio <= marksTolerance;
  }

  double _rank(QuestionCluster c, int marks) {
    var s = c.score(currentYear);
    if (c.marksHistogram.containsKey(marks)) {
      s *= exactMarksBonus;
    } else {
      final distance = (c.typicalMarks - marks).abs() / math.max(marks, 1);
      s *= math.max(0.35, 1.0 - 0.6 * distance);
    }
    return s;
  }
}
