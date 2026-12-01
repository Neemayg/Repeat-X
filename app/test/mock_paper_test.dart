import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/ai/prompts.dart';
import 'package:repeatx/engine/mock_paper.dart';
import 'package:repeatx/engine/paper_generator.dart';
import 'package:repeatx/models/exam_format.dart';
import 'package:repeatx/models/question.dart';
import 'package:repeatx/models/syllabus.dart';

import 'ground_truth.dart';

void main() {
  final real = loadCaoGroundTruth();
  final generator = PaperGenerator(currentYear: 2026);

  test('every slot of a real-data End Sem prints a question', () {
    final paper = generator.generate(clusters: clusterByKey(real), format: ExamFormat.endSem, seed: 3);
    for (final s in paper.sections) {
      for (final slot in s.slots) {
        for (final a in slot.alternatives) {
          final parts = printedParts(a, slot.number, const {});
          expect(parts, isNotEmpty);
          expect(parts.fold(0, (sum, p) => sum + p.marks), a.marks, reason: 'marks add up for Q${a.id(slot.number)}');
        }
      }
    }
  });

  group('gaps and AI drafts', () {
    // Only Unit 1 questions exist, so MST-2 (Units 3–4) is all gaps.
    final unit1 = real.where((q) => q.unit == 1).toList();
    final paper = generator.generate(clusters: clusterByKey(unit1), format: ExamFormat.mst2);
    const syllabus = Syllabus(units: [
      SyllabusUnit(number: 3, title: 'Processor organisation', topics: ['Pipelining', 'Hazards']),
      SyllabusUnit(number: 4, title: 'Memory', topics: ['Cache mapping', 'Virtual memory']),
    ]);
    final requests = draftRequests(paper, syllabus: syllabus, questions: unit1);

    test('each empty slot becomes one draft request with its unit topics', () {
      expect(requests.length, ExamFormat.mst2.questionsNeeded);
      expect(requests.map((r) => r.id).toSet().length, requests.length);
      final q1 = requests.firstWhere((r) => r.id == '1');
      expect(q1.marks, 2);
      expect(q1.topics, isNotEmpty);
      expect(syllabus.units.map((u) => u.title), contains(q1.unitTitle));
    });

    test('the prompt names every gap and forbids answers', () {
      final prompt = draftQuestionsPrompt(
        subject: 'CAO',
        gaps: requests,
        examplesByUnit: const {3: ['[5 marks] Explain pipeline hazards.']},
        alreadyInPaper: const [],
      );
      for (final r in requests) {
        expect(prompt, contains('id ${r.id}:'));
      }
      expect(prompt, contains('no answers'));
    });

    test('drafts are kept only for slots that asked, and print as AI drafts', () {
      final drafts = parseDrafts({
        'drafts': [
          {'id': '1', 'text': 'Define pipeline throughput.'},
          {'id': '99', 'text': 'Not asked for.'},
          {'id': '2', 'text': '  '},
        ]
      }, requests.map((r) => r.id));
      expect(drafts.keys, ['1']);
      final slot = paper.sections.first.slots.first;
      final parts = printedParts(slot.alternatives.single, slot.number, drafts);
      expect(parts.single.isDraft, isTrue);
      expect(parts.single.text, 'Define pipeline throughput.');
    });
  });
}
