import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/topic_ranking.dart';

import 'ground_truth.dart';

void main() {
  final questions = loadCaoGroundTruth();

  test('Unit 1’s top CAO topics are addressing modes and functional units, 4 papers each', () {
    final ranks = rankTopics(questions.where((q) => q.unit == 1).toList(), currentYear: 2026);
    expect(ranks.take(2).map((r) => r.topic).toSet(), {'Addressing modes', 'Functional units'});
    expect(ranks.take(2).every((r) => r.paperCount == 4), isTrue);
    final addressing = ranks.firstWhere((r) => r.topic == 'Addressing modes');
    expect(addressing.usualMarks, anyOf(10, 16));
  });

  test('Unit 4 cache mapping outranks one-off topics', () {
    final ranks = rankTopics(questions.where((q) => q.unit == 4).toList(), currentYear: 2026);
    expect(ranks.first.topic, 'Cache memory mapping methods');
    expect(ranks.first.paperCount, greaterThanOrEqualTo(3));
  });

  test('never-asked syllabus topics form the don’t-miss list', () {
    final unit4 = questions.where((q) => q.unit == 4).toList();
    final missing = neverAskedTopics(const [
      'Semiconductor memory (static and dynamic)',
      'Associative memory',
      'Cache memory mapping methods',
      'Organization of a cache memory unit',
      'Fetch and write mechanisms',
      'Virtual memory',
    ], unit4);
    expect(missing, ['Organization of a cache memory unit', 'Fetch and write mechanisms']);
  });
}
