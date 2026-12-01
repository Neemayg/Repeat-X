import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/repeat_finder.dart';
import 'package:repeatx/models/question.dart';

import 'ground_truth.dart';

void main() {
  final labelled = loadCaoGroundTruth();
  final truth = {for (final q in labelled) q.id: q.groupKey!};
  final unlabelled = [for (final q in labelled) q.withGroup(null)];

  test('offline grouping scores on the labelled CAO papers', () {
    final grouped = groupOffline(unlabelled);
    final s = scoreGrouping(grouped, truth);
    // ignore: avoid_print
    print('offline repeat-finder on CAO: precision ${s.precision.toStringAsFixed(2)}, '
        'recall ${s.recall.toStringAsFixed(2)}');
    expect(s.precision, greaterThanOrEqualTo(0.65));
    expect(s.recall, greaterThanOrEqualTo(0.55));
  });

  test('the most repeated CAO question is found across papers', () {
    final grouped = groupOffline(unlabelled);
    String key(String id) => grouped.firstWhere((q) => q.id == id).groupKey!;
    expect(key('ES-2023-11/11a'), key('ES-2024-11/11a'));
    expect(key('ES-2023-11/11a'), key('MST1-NEW/B4'));
    expect(key('ES-2023-11/3'), key('ES-2024-11/2')); // "What is instruction register?"
    final cluster = clusterByKey(grouped).firstWhere((c) => c.key == key('ES-2023-11/11a'));
    expect(cluster.paperCount, greaterThanOrEqualTo(3));
  });

  test('questions from different units are never merged', () {
    final grouped = groupOffline(unlabelled);
    for (final c in clusterByKey(grouped)) {
      expect(c.variants.map((q) => q.unit).toSet().length, 1, reason: c.canonicalText);
    }
  });

  test('model groups are applied, unknown ids ignored', () {
    final qs = unlabelled.take(4).toList();
    final out = applyModelGroups(qs, {
      'groups': [
        [qs[0].id, qs[2].id, 'not-a-real-id'],
        [qs[3].id],
      ],
    });
    expect(out[0].groupKey, out[2].groupKey);
    expect(out[1].groupKey, isNot(out[0].groupKey));
    expect(out[3].groupKey, isNot(out[0].groupKey));
  });

  test('a perfect grouping scores 1.0', () {
    final s = scoreGrouping(labelled, truth);
    expect(s.precision, 1.0);
    expect(s.recall, 1.0);
  });
}
