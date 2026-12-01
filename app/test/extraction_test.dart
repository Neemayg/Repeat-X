import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/extraction.dart';
import 'package:repeatx/models/question.dart';

/// What Gemini returns for the real CAO End Sem Nov 2024 scan, whose photo
/// cuts off Q14(a). Shortened to the parts the checks care about.
Map<String, Object?> es2024({bool withQ14a = false}) => {
      'examType': 'END_SEM',
      'year': 2024,
      'month': 11,
      'subjectCode': '23CSPE2007/21CS2007',
      'durationMinutes': 180,
      'maxMarks': 100,
      'sections': [
        {'name': 'Part A', 'printedCount': 10, 'marksEach': 2, 'choice': 'none'},
        {'name': 'Part B', 'printedCount': 5, 'marksEach': 16, 'choice': 'internalOr'},
      ],
      'questions': [
        for (var i = 1; i <= 10; i++)
          {'section': 'A', 'number': '$i', 'marks': 2, 'type': 'theory', 'text': 'Part A question $i', 'confidence': 0.95, 'unit': (i + 1) ~/ 2},
        {'section': 'B', 'number': '11a', 'choiceGroup': '11', 'marks': 16, 'split': [10, 6], 'type': 'theory', 'text': 'Define addressing mode and explain the different types of basic addressing modes with an example.', 'confidence': 0.96, 'unit': 1},
        {'section': 'B', 'number': '11b', 'choiceGroup': '11', 'marks': 16, 'split': [8, 8], 'type': 'mixed', 'text': 'Explain memory hierarchy in brief. How large is the system bus?', 'confidence': 0.9, 'unit': 1},
        {'section': 'B', 'number': '12a', 'choiceGroup': '12', 'marks': 16, 'split': [8, 8], 'type': 'theory', 'text': 'Tabulate RISC vs CISC; state rules for floating point addition.', 'confidence': 0.93, 'unit': 1},
        {'section': 'B', 'number': '12b', 'choiceGroup': '12', 'marks': 16, 'split': [10, 6], 'type': 'theory', 'text': 'Explain pipelining and compare it with serial processing.', 'confidence': 0.94, 'unit': 2},
        {'section': 'B', 'number': '13a', 'choiceGroup': '13', 'marks': 16, 'split': [8, 2, 2, 2, 2], 'type': 'mixed', 'text': 'Hardwired control unit; micro-programmed control numerical.', 'confidence': 0.9, 'unit': 3},
        {'section': 'B', 'number': '13b', 'choiceGroup': '13', 'marks': 16, 'type': 'theory', 'text': 'Instruction interpretation and execution for ADD R1, R2.', 'confidence': 0.92, 'unit': 3},
        if (withQ14a)
          {'section': 'B', 'number': '14a', 'choiceGroup': '14', 'marks': 16, 'type': 'theory', 'text': 'Some Unit 4 question.', 'confidence': 0.9, 'unit': 4},
        {'section': 'B', 'number': '14b', 'choiceGroup': '14', 'marks': 16, 'split': [8, 2, 2, 2, 2], 'type': 'mixed', 'text': 'Cache hit ratio with FIFO, LRU, direct and two-way set associative.', 'confidence': 0.62, 'unit': 4},
        {'section': 'B', 'number': '15a', 'choiceGroup': '15', 'marks': 16, 'split': [8, 8], 'type': 'theory', 'text': 'Bus interface; I/O channels vs I/O processors.', 'confidence': 0.9, 'unit': 5},
        {'section': 'B', 'number': '15b', 'choiceGroup': '15', 'marks': 16, 'split': [8, 8], 'type': 'mixed', 'text': 'DMA cycle stealing numerical.', 'confidence': 0.88, 'unit': 5},
      ],
      'warnings': <String>[],
    };

void main() {
  test('parses the real End Sem layout', () {
    final p = parsePaperExtraction(es2024(), paperId: 'p1', subjectId: 's1');
    expect(p.source, SourceKind.endSem);
    expect(p.year, 2024);
    expect(p.sections.fold(0, (s, x) => s + x.attemptableMarks), 100);
    expect(p.questions.length, 19);
    expect(p.questions.firstWhere((q) => q.number == '13a').split, [8, 2, 2, 2, 2]);
  });

  test('flags the cut-off Q14(a) and the blurry Q14(b)', () {
    final issues = validatePaper(parsePaperExtraction(es2024(), paperId: 'p1', subjectId: 's1'));
    final text = issues.map((i) => i.toString()).join('\n');
    expect(text, contains('Part B: found 9 of 10'));
    expect(text, contains('Q14 should have an (a) and a (b); found 1'));
    expect(issues.where((i) => i.questionNumber == '14b' && i.level == IssueLevel.check), isNotEmpty);
  });

  test('a complete, clean paper only gets the End Sem unit hint', () {
    final json = es2024(withQ14a: true);
    final qs = (json['questions'] as List).cast<Map<String, Object?>>();
    qs.firstWhere((q) => q['number'] == '14b')['confidence'] = 0.95;
    final issues = validatePaper(parsePaperExtraction(json, paperId: 'p1', subjectId: 's1'));
    expect(issues.where((i) => i.level == IssueLevel.check), isEmpty, reason: issues.join('\n'));
    // 12a is RISC/CISC (Unit 1) in Q12's Unit 2 slot — real 2024 paper does this; only a hint.
    final hint = issues.singleWhere((i) => i.questionNumber == '12a');
    expect(hint.level, IssueLevel.info);
    expect(issues.where((i) => i.questionNumber == '12b'), isEmpty);
  });

  test('sub-marks that do not add up are flagged', () {
    final json = es2024(withQ14a: true);
    (json['questions'] as List).cast<Map<String, Object?>>().firstWhere((q) => q['number'] == '11a')['split'] = [10, 8];
    final issues = validatePaper(parsePaperExtraction(json, paperId: 'p1', subjectId: 's1'));
    expect(issues.any((i) => i.questionNumber == '11a' && i.message.contains('add up to 18')), isTrue);
  });

  test('two photos of the same paper are detected as duplicates', () {
    final a = parsePaperExtraction(es2024(), paperId: 'a', subjectId: 's');
    final b = parsePaperExtraction(es2024(withQ14a: true), paperId: 'b', subjectId: 's');
    expect(looksLikeSamePaper(a, b), isTrue);
    final other = parsePaperExtraction({
      ...es2024(),
      'year': 2023,
    }, paperId: 'c', subjectId: 's');
    expect(looksLikeSamePaper(a, other), isFalse);
  });
}
