import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/paper_generator.dart';
import 'package:repeatx/models/exam_format.dart';
import 'package:repeatx/models/question.dart';

import 'ground_truth.dart';

void main() {
  group('Exam formats (confirmed SRM rules)', () {
    test('MST-1 and MST-2: 5×2 + any 4 of 5×5 = 30 marks, 90 min', () {
      for (final f in [ExamFormat.mst1, ExamFormat.mst2]) {
        expect(f.totalMarks, 30);
        expect(f.durationMinutes, 90);
        expect(f.questionsNeeded, 10);
      }
      expect(ExamFormat.mst1.units, [1, 2]);
      expect(ExamFormat.mst2.units, [3, 4]);
    });

    test('End Sem: 10×2 + 5×16 with (a)/(b) = 100 marks, 20 questions printed', () {
      expect(ExamFormat.endSem.totalMarks, 100);
      expect(ExamFormat.endSem.durationMinutes, 180);
      expect(ExamFormat.endSem.questionsNeeded, 20);
    });

    test('formats survive a JSON round trip', () {
      final back = ExamFormat.fromJson(ExamFormat.endSem.toJson());
      expect(back.totalMarks, 100);
      expect(back.sections[1].choice, ChoiceKind.internalOr);
    });
  });

  group('Ranking on real CAO papers', () {
    final clusters = clusterByKey(loadCaoGroundTruth());

    test('addressing modes is asked in 4 distinct papers and ranks first', () {
      final addressing = clusters.firstWhere((c) => c.key == 'addressing_modes');
      expect(addressing.paperCount, 4);
      final ranked = [...clusters]..sort((a, b) => b.score(2026).compareTo(a.score(2026)));
      expect(ranked.first.key, 'addressing_modes');
    });

    test('a question repeated inside one paper counts that paper once', () {
      final perf = clusters.firstWhere((c) => c.key == 'cpu_performance_equation');
      expect(perf.variants.length, 2);
      expect(perf.paperCount, 1);
    });

    test('provenance chips are one per paper', () {
      final ir = clusters.firstWhere((c) => c.key == 'instruction_register');
      expect(ir.chips, ['ES ’24', 'ES ’23']);
    });
  });

  group('Paper generation on real CAO papers', () {
    final clusters = clusterByKey(loadCaoGroundTruth());
    final generator = PaperGenerator(currentYear: 2026);

    test('End Sem Part B: Qn draws (a) and (b) from Unit n, no warnings', () {
      for (var seed = 0; seed < 20; seed++) {
        final paper = generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: seed);
        final partB = paper.sections[1];
        expect(partB.slots.length, 5);
        for (var i = 0; i < 5; i++) {
          final slot = partB.slots[i];
          expect(slot.number, 11 + i);
          expect(slot.alternatives.map((a) => a.letter), ['a', 'b']);
          for (final alt in slot.alternatives) {
            expect(alt.needsDraft, isFalse, reason: 'seed $seed Q${slot.number}');
            expect(alt.unit, i + 1);
          }
        }
        expect(paper.warnings, isEmpty);
      }
    });

    test('no question appears twice in one paper', () {
      for (var seed = 0; seed < 20; seed++) {
        final paper = generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: seed);
        final keys = [
          for (final a in paper.alternatives.where((a) => !a.needsDraft)) ...[a.cluster!.key, if (a.isSplit) a.second!.key]
        ];
        expect(keys.toSet().length, keys.length);
      }
    });

    test('short questions (2 or 5 marks only) never fill a 16-mark slot', () {
      for (var seed = 0; seed < 20; seed++) {
        final paper = generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: seed);
        for (final alt in paper.sections[1].slots.expand((s) => s.alternatives)) {
          final c = alt.cluster!;
          if (alt.isSplit) {
            // Two halves of 8: each must be a real mid-length question, same unit.
            expect(alt.partMarks, [8, 8]);
            expect(c.typicalMarks, greaterThanOrEqualTo(4), reason: 'seed $seed: ${c.canonicalText}');
            expect(alt.second!.typicalMarks, greaterThanOrEqualTo(4));
            expect(alt.second!.unit, c.unit);
          } else {
            expect(c.marksHistogram.containsKey(16) || c.typicalMarks * 3 >= 16, isTrue,
                reason: 'seed $seed: ${c.canonicalText}');
          }
        }
      }
    });

    test('MST-1 stays inside Units 1–2 and MST-2 inside Units 3–4', () {
      for (var seed = 0; seed < 10; seed++) {
        final mst1 = generator.generate(clusters: clusters, format: ExamFormat.mst1, seed: seed);
        final mst2 = generator.generate(clusters: clusters, format: ExamFormat.mst2, seed: seed);
        for (final a in mst1.alternatives.where((a) => !a.needsDraft)) {
          expect([1, 2], contains(a.cluster!.unit));
        }
        for (final a in mst2.alternatives.where((a) => !a.needsDraft)) {
          expect([3, 4], contains(a.cluster!.unit));
        }
      }
    });

    test('same seed reproduces a paper; different seeds vary it', () {
      String fingerprint(GeneratedPaper p) =>
          p.alternatives.map((a) => a.cluster?.key ?? '-').join('|');
      final a = generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: 7);
      final b = generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: 7);
      expect(fingerprint(a), fingerprint(b));
      final variants = {
        for (var s = 0; s < 10; s++)
          fingerprint(generator.generate(clusters: clusters, format: ExamFormat.endSem, seed: s)),
      };
      expect(variants.length, greaterThan(1));
    });
  });

  group('Splitting long questions', () {
    Question q(String id, int unit, int marks, {String? paper}) => Question(
        id: id, paperId: paper ?? 'p$id', source: SourceKind.endSem, number: '1', marks: marks, text: 'Question $id', unit: unit);
    final generator = PaperGenerator(currentYear: 2026);
    const oneSlot = ExamFormat(id: 'x', name: 'X', units: [1], durationMinutes: 60, sections: [
      SectionRule(name: 'B', instruction: '', printed: 1, marks: 16, unitPlan: UnitPlan.onePerUnit),
    ]);

    test('a real 16-marker is used whole', () {
      final paper = generator.generate(clusters: clusterByKey([q('a', 1, 16), q('b', 1, 8), q('c', 1, 8)]), format: oneSlot);
      final alt = paper.alternatives.single;
      expect(alt.isSplit, isFalse);
      expect(alt.cluster!.key, 'solo:a');
    });

    test('with only 8-markers, two of them make an 8 + 8 question', () {
      final paper = generator.generate(clusters: clusterByKey([q('b', 1, 8), q('c', 1, 7)]), format: oneSlot);
      final alt = paper.alternatives.single;
      expect(alt.isSplit, isTrue);
      expect(alt.partMarks, [8, 8]);
      expect({alt.cluster!.key, alt.second!.key}, {'solo:b', 'solo:c'});
    });

    test('2-markers are never padded into a 16', () {
      final paper = generator.generate(clusters: clusterByKey([q('d', 1, 2), q('e', 1, 2)]), format: oneSlot);
      expect(paper.alternatives.single.needsDraft, isTrue);
      expect(paper.warnings, hasLength(1));
    });
  });
}
