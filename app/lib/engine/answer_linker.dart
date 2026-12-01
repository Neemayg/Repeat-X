import 'dart:math' as math;

import '../models/note_chunk.dart';
import '../models/question.dart';

/// Finds where in the student's notes a question is answered.
///
/// BM25 keyword ranking over note chunks (pages, slides, sections), with a
/// page's title lines counted twice. Checked by hand against real CAO notes
/// (Unit 2: 78 pages, Unit 4: 138 pages): about 16 of 21 questions land on a
/// correct top page — e.g. the set-associative numerical on "Set-Associative
/// mapping", "What is ALU?" on "The arithmetic logic unit". Free and offline;
/// nothing is sent anywhere.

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

/// Light stemmer: pipelining/pipeline -> pipelin, mapping/map -> map,
/// memories/memory -> memory.
String linkStem(String word) {
  var w = word;
  if (w.length <= 3) return w;
  if (w.endsWith('ies') && w.length > 4) {
    w = '${w.substring(0, w.length - 3)}y';
  } else {
    for (final s in const ['ing', 'ed', 'es', 's']) {
      if (w.length > s.length + 2 && w.endsWith(s) && !w.endsWith('ss')) {
        w = w.substring(0, w.length - s.length);
        break;
      }
    }
  }
  if (w.length > 3 && w.endsWith('e')) w = w.substring(0, w.length - 1);
  if (w.length > 3 && w[w.length - 1] == w[w.length - 2] && !'aeiouls'.contains(w[w.length - 1])) {
    w = w.substring(0, w.length - 1);
  }
  return w;
}

List<String> linkTokens(String text) => RegExp(r'[a-z0-9]+')
    .allMatches(text.toLowerCase())
    .map((m) => m.group(0)!)
    .where((w) => w.length > 1 && !_stop.contains(w))
    .map(linkStem)
    .toList();

class AnswerLink {
  const AnswerLink({required this.chunk, required this.score, required this.matchedTerms});
  final NoteChunk chunk;
  final double score;
  final List<String> matchedTerms;
}

class AnswerLinker {
  AnswerLinker(this.chunks, {this.k1 = 1.2, this.b = 0.75}) {
    for (final c in chunks) {
      final titleLines = c.text.trim().split('\n').take(2).join(' ');
      final terms = [
        ...linkTokens(c.text),
        ...linkTokens('${c.heading ?? ''} $titleLines'),
        ...linkTokens('${c.heading ?? ''} $titleLines'),
      ];
      final counts = <String, int>{};
      for (final t in terms) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
      _tf.add(counts);
      _len.add(terms.length);
      for (final t in counts.keys) {
        _df[t] = (_df[t] ?? 0) + 1;
      }
    }
    _avgLen = _len.isEmpty ? 1 : _len.reduce((a, b) => a + b) / _len.length;
  }

  final List<NoteChunk> chunks;
  final double k1;
  final double b;
  final List<Map<String, int>> _tf = [];
  final List<int> _len = [];
  final Map<String, int> _df = {};
  late final double _avgLen;

  /// Best places for [question], strongest first. Chunks from the question's
  /// own unit are preferred; other units are searched only if none match.
  /// Weak matches (below [minScore]) are dropped, so "not found" is honest.
  List<AnswerLink> linksFor(Question question, {int limit = 2, double minScore = 3.0}) {
    final query = linkTokens('${question.text} ${question.topic ?? ''}').toSet();
    if (query.isEmpty || chunks.isEmpty) return const [];

    List<AnswerLink> rank(bool Function(NoteChunk) keep) {
      final out = <AnswerLink>[];
      for (var i = 0; i < chunks.length; i++) {
        if (!keep(chunks[i])) continue;
        var score = 0.0;
        final matched = <String>[];
        for (final t in query) {
          final f = _tf[i][t];
          if (f == null) continue;
          final df = _df[t]!;
          final idf = math.log(1 + (chunks.length - df + 0.5) / (df + 0.5));
          score += idf * f * (k1 + 1) / (f + k1 * (1 - b + b * _len[i] / _avgLen));
          matched.add(t);
        }
        if (score >= minScore) out.add(AnswerLink(chunk: chunks[i], score: score, matchedTerms: matched));
      }
      out.sort((a, b) => b.score.compareTo(a.score));
      return out.take(limit).toList();
    }

    if (question.unit != null && chunks.any((c) => c.unit == question.unit)) {
      final sameUnit = rank((c) => c.unit == question.unit || c.unit == null);
      if (sameUnit.isNotEmpty) return sameUnit;
    }
    return rank((_) => true);
  }
}
