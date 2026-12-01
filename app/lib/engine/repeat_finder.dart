import '../models/question.dart';

/// Decides which questions are "the same question asked again".
///
/// Two ways in:
/// - [groupOffline]: free and on-device. Tuned against the hand-labelled CAO
///   papers (eval/cao_ground_truth.json): pairwise precision ≈ 0.69, recall ≈ 0.60.
///   Its mistakes are mostly the same topic asked short and long ("What is
///   pipelining?" vs the 16-mark pipelining question).
/// - Gemini ([repeatGroupingPrompt]): catches rewordings that share few words
///   ("full form of RISC" vs "Differentiate RISC and CISC"); used when a key exists.
///
/// Either way the result is just a groupKey on each question, which the
/// student can change.

const _stop = {
  'a', 'an', 'the', 'of', 'in', 'on', 'for', 'with', 'and', 'to', 'is', 'are', 'be', 'by',
  'from', 'its', 'it', 'that', 'which', 'any', 'all', 'as', 'at', 'or', 'into', 'their',
  'this', 'these', 'those', 'you', 'your', 'what', 'how', 'why', 'when', 'where', 'explain',
  'describe', 'discuss', 'write', 'define', 'give', 'illustrate', 'elaborate', 'mention',
  'briefly', 'brief', 'detail', 'details', 'short', 'note', 'notes', 'about', 'following',
  'also', 'using', 'use', 'consider', 'suitable', 'example', 'examples', 'neat', 'diagram',
  'sketch', 'question', 'answer', 'marks', 'mark', 'draw', 'state', 'list', 'name',
  'different', 'various', 'types', 'type', 'basic', 'concept', 'concepts', 'each', 'one',
  'line', 'help',
};

String _stem(String w) {
  for (final suffix in const ['ing', 'es', 's', 'ed']) {
    if (w.length > 4 && w.endsWith(suffix)) return w.substring(0, w.length - suffix.length);
  }
  return w;
}

Set<String> contentTokens(String text) => RegExp(r'[a-z0-9]+')
    .allMatches(text.toLowerCase())
    .map((m) => m.group(0)!)
    .where((w) => w.length > 1 && !_stop.contains(w))
    .map(_stem)
    .toSet();

class OfflineGroupingConfig {
  const OfflineGroupingConfig({
    this.minSimilarity = 0.55,
    this.minSimilaritySameTopic = 0.2,
    this.maxMarksRatio = 8.0,
  });

  /// Word overlap (Jaccard) needed when the topics differ or are unknown.
  final double minSimilarity;

  /// Lower bar when both questions are tagged with the same syllabus topic.
  final double minSimilaritySameTopic;

  /// Never merge a 1-marker with a 16-marker: different questions.
  final double maxMarksRatio;
}

/// Returns questions with groupKey set. Questions in different units are never merged.
List<Question> groupOffline(List<Question> questions,
    {OfflineGroupingConfig config = const OfflineGroupingConfig()}) {
  final n = questions.length;
  final parent = List<int>.generate(n, (i) => i);
  int find(int x) {
    while (parent[x] != x) {
      parent[x] = parent[parent[x]];
      x = parent[x];
    }
    return x;
  }

  final tokens = [for (final q in questions) contentTokens(q.text)];
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final a = questions[i], b = questions[j];
      if (a.unit != b.unit) continue;
      if (a.marks > 0 && b.marks > 0) {
        final hi = a.marks > b.marks ? a.marks : b.marks;
        final lo = a.marks > b.marks ? b.marks : a.marks;
        if (hi / lo > config.maxMarksRatio) continue;
      }
      final inter = tokens[i].intersection(tokens[j]).length;
      final union = tokens[i].union(tokens[j]).length;
      if (union == 0) continue;
      final sim = inter / union;
      final sameTopic = a.topic != null && a.topic!.toLowerCase() == b.topic?.toLowerCase();
      if (sim >= config.minSimilarity || (sameTopic && sim >= config.minSimilaritySameTopic)) {
        parent[find(i)] = find(j);
      }
    }
  }
  return applyGroups(questions, [for (var i = 0; i < n; i++) find(i)]);
}

/// Gives each question a stable key built from its group's earliest question.
List<Question> applyGroups(List<Question> questions, List<Object> groupOf) {
  final keyFor = <Object, String>{};
  for (var i = 0; i < questions.length; i++) {
    keyFor.putIfAbsent(groupOf[i], () => 'g:${questions[i].id}');
  }
  return [
    for (var i = 0; i < questions.length; i++) questions[i].withGroup(keyFor[groupOf[i]]!),
  ];
}

/// Applies Gemini's grouping ({"groups": [[id, id], [id]]}). Ids it left out
/// stay on their own; unknown ids are ignored.
List<Question> applyModelGroups(List<Question> questions, Map<String, Object?> json) {
  final index = {for (var i = 0; i < questions.length; i++) questions[i].id: i};
  final groupOf = List<Object>.generate(questions.length, (i) => 'solo$i');
  var g = 0;
  for (final group in (json['groups'] as List? ?? const [])) {
    final ids = (group as List).map((e) => '$e').where(index.containsKey).toList();
    if (ids.length < 2) continue;
    final tag = 'm${g++}';
    for (final id in ids) {
      groupOf[index[id]!] = tag;
    }
  }
  return applyGroups(questions, groupOf);
}

/// Pairwise precision / recall of a grouping against labelled keys —
/// how the eval set scores any grouper.
({double precision, double recall}) scoreGrouping(List<Question> predicted, Map<String, String> truth) {
  var tp = 0, fp = 0, fn = 0;
  for (var i = 0; i < predicted.length; i++) {
    for (var j = i + 1; j < predicted.length; j++) {
      final p = predicted[i].groupKey == predicted[j].groupKey;
      final t = truth[predicted[i].id] == truth[predicted[j].id];
      if (p && t) tp++;
      if (p && !t) fp++;
      if (!p && t) fn++;
    }
  }
  return (
    precision: tp + fp == 0 ? 1.0 : tp / (tp + fp),
    recall: tp + fn == 0 ? 1.0 : tp / (tp + fn),
  );
}

String repeatGroupingPrompt(String unitTitle) => '''
These are exam questions from one subject's Unit "$unitTitle", collected from several
past papers, teacher IMP lists and question banks. Group questions that ask for the
same thing, even when worded differently or worth different marks
("What is the full form of RISC? Explain briefly." and "Differentiate RISC and CISC"
are the same; "distance vector routing" and "link state routing" are NOT).
Return only groups of 2 or more ids. Never invent ids. Each id may appear once.
''';

const Map<String, Object?> repeatGroupingSchema = {
  'type': 'OBJECT',
  'properties': {
    'groups': {
      'type': 'ARRAY',
      'items': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
    },
  },
  'required': ['groups'],
};
