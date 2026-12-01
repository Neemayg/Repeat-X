import '../models/question.dart';

class TopicRank {
  const TopicRank({
    required this.topic,
    required this.paperCount,
    required this.questionCount,
    required this.usualMarks,
    required this.chips,
    required this.score,
  });
  final String topic;

  /// Distinct sources (papers, IMP lists, banks) the topic appeared in.
  final int paperCount;
  final int questionCount;
  final int usualMarks;
  final List<String> chips;
  final double score;
}

/// Topics ranked by the evidence behind them: each source counts once per
/// topic, weighted like questions (End Sem > MST > IMP > bank, recent > old).
List<TopicRank> rankTopics(List<Question> questions, {required int currentYear}) {
  final byTopic = <String, List<Question>>{};
  for (final q in questions) {
    if (q.topic == null || q.topic!.trim().isEmpty) continue;
    byTopic.putIfAbsent(q.topic!.trim(), () => []).add(q);
  }
  final ranks = <TopicRank>[];
  byTopic.forEach((topic, qs) {
    final asCluster = QuestionCluster(key: topic, variants: qs);
    ranks.add(TopicRank(
      topic: topic,
      paperCount: asCluster.paperCount,
      questionCount: clusterByKey(qs).length,
      usualMarks: asCluster.typicalMarks,
      chips: asCluster.chips,
      score: asCluster.score(currentYear),
    ));
  });
  ranks.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.topic.compareTo(b.topic);
  });
  return ranks;
}

/// Syllabus topics no question has been mapped to — the "don't miss" list.
List<String> neverAskedTopics(List<String> syllabusTopics, List<Question> questions) {
  final asked = questions.map((q) => q.topic?.trim().toLowerCase()).whereType<String>().toSet();
  return [for (final t in syllabusTopics) if (!asked.contains(t.trim().toLowerCase())) t];
}
