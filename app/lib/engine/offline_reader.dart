import 'dart:math' as math;

import '../models/syllabus.dart';
import 'file_kind.dart';

/// Reads papers, syllabi and question lists from plain text (typed files or
/// on-device OCR) with no AI and no network.
///
/// It produces the same JSON shapes as the Gemini prompts, so everything after
/// it — parsing, review, ranking — is shared. It is less accurate than Gemini on
/// messy photos, so every question it returns is marked for a quick check on
/// the Review screen.
class OfflineReader {
  OfflineReader({this.syllabus}) : _tagger = syllabus == null ? null : UnitTagger(syllabus);
  final Syllabus? syllabus;
  final UnitTagger? _tagger;

  static final _part = RegExp(r'^\s*(?:PART|SECTION)\s*[-–—:]*\s*([AB])\b', caseSensitive: false);
  static final _spec = RegExp(r'(\d{1,2})\s*[x×*X#]\s*(\d{1,2})');
  static final _numbered = RegExp(r'^\s*(?:Q\.?\s*)?(\d{1,2})\s*[\.\):]?\s*(?:([ab])\s*[\.,]?\s*\)\s*)?(.*)$');
  static final _alt = RegExp(r'^\s*\(?([ab])\s*[\.,]?\s*\)\s*(.*)$');
  static final _or = RegExp(r'^\(?\s*OR\s*\)?$', caseSensitive: false);
  static final _marks = RegExp(r'[\[\(]\s*(\d{1,2})\s*(?:M|marks?)?\s*[\]\)]\s*$|(\d{1,2})\s*marks?\s*$', caseSensitive: false);
  static final _noise = RegExp(r'\bCLO\s*\d\b|\bCO\s*\d\b|\bBT\s*L?\d\b', caseSensitive: false);
  static final _verbStart = RegExp(
    // Table junk before the question: "<T | How …", "| 3 | What …".
    r'^[^A-Za-z]*(?:[A-Za-z]{1,2}[^A-Za-z]+)?'
    r'((?:what|why|how|explain|define|differentiate|distinguish|draw|calculate|compute|design|write|name|compare|'
    r'describe|discuss|list|state|find|consider|convert|evaluate|derive|give|illustrate|justify|mention|perform|show|'
    r'tabulate|which|identify|select|match|briefly|elaborate|determine|analy[sz]e)\b|an?\s+\w+\s+(?:has|consists|is)\b)',
    caseSensitive: false,
  );

  /// Exam type from the printed header, else the file-name hint.
  static String examType(String text, ExamHint? hint) {
    final head = text.length > 1500 ? text.substring(0, 1500) : text;
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(head);
    if (has(r'end\s*-?\s*sem|duration\s*:?\s*3\s*h|max\.?\s*marks\s*:?\s*100')) return 'END_SEM';
    if (has(r'(test|mst)\s*[-–]?\s*(ii|11|i1|2)\b')) return 'MST2';
    if (has(r'(test|mst)\s*[-–]?\s*(i|1|l)\b')) return 'MST1';
    return switch (hint) {
      ExamHint.endSem => 'END_SEM',
      ExamHint.mst1 => 'MST1',
      ExamHint.mst2 => 'MST2',
      null => 'OTHER',
    };
  }

  /// Paper text -> the paper-extraction JSON used by `parsePaperExtraction`.
  Map<String, Object?> paper(String text, {ExamHint? examHint, int? unitHint}) {
    final exam = examType(text, examHint);
    var r = _numberedQuestions(text);
    // Tables and photos often lose the question numbers: fall back to
    // splitting where a question verb starts a line.
    if (r.questions.length < 5) {
      final byVerb = _verbQuestions(text);
      if (byVerb.length > r.questions.length) r = (sections: r.sections, questions: byVerb);
    }
    final sectionMarks = {for (final s in r.sections) s.name: s.marks};
    final questions = <Map<String, Object?>>[];
    for (final q in r.questions) {
      var body = q.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      var marks = 0;
      if (exam == 'END_SEM' && q.n >= 11) marks = 16;
      final m = marks > 0 ? null : _marks.firstMatch(body);
      if (m != null) {
        marks = int.parse(m.group(1) ?? m.group(2)!);
        body = body.substring(0, m.start).trim();
      }
      if (marks == 0) marks = sectionMarks[q.section] ?? 0;
      if (exam == 'END_SEM' && marks == 0) marks = q.n <= 10 ? 2 : 16;
      if (body.length < 6) continue;

      int? unit;
      String? topic;
      if (exam == 'END_SEM' && q.n >= 11 && q.n <= 15) unit = q.n - 10; // Q11 = Unit 1 … Q15 = Unit 5
      final tag = _tagger?.tag(body);
      if (tag != null) {
        unit ??= tag.unit;
        topic = tag.topic;
      }
      unit ??= unitHint;
      questions.add({
        'section': q.section,
        'number': '${q.n}${q.alt ?? ''}',
        'choiceGroup': q.alt == null ? null : '${q.n}',
        'marks': marks,
        'type': RegExp(r'\d').allMatches(body).length >= 3 &&
                RegExp(r'calculate|find|compute|how many|evaluate', caseSensitive: false).hasMatch(body)
            ? 'numerical'
            : 'theory',
        'text': body,
        'confidence': 0.4,
        'unit': unit,
        'topic': topic,
      });
    }
    final year = RegExp(r'\b(20[12]\d)\b').firstMatch(text.length > 1200 ? text.substring(0, 1200) : text);
    return {
      'examType': exam,
      'year': year == null ? null : int.parse(year.group(1)!),
      'sections': [
        for (final s in r.sections)
          {'name': s.name, 'printedCount': s.count, 'marksEach': s.marks, 'choice': 'none'},
      ],
      'questions': questions,
      'warnings': ['Read on the phone without AI — please check each question.'],
    };
  }

  ({List<_Section> sections, List<_RawQ> questions}) _numberedQuestions(String text) {
    final sections = <_Section>[];
    final out = <_RawQ>[];
    _RawQ? cur;
    var last = 0;
    var newSection = false;
    // (a) OR (b): a "b)" only starts the alternative after an OR line (or, when
    // OCR lost the OR, when it opens with its own part "i."). Otherwise it is a
    // sub-item such as "b) Switches" and belongs to the current question.
    var orPending = false;
    final hasOr = text.split('\n').any((l) => _or.hasMatch(l.replaceAll(_noise, '').trim()));
    final mainAlt = RegExp(r'^\s*\(?b\s*[\.,]?\s*\)\s*(?:i\b|\(i\))');
    void close() {
      if (cur != null && cur!.text.trim().isNotEmpty) out.add(cur!);
      cur = null;
    }

    for (final raw in text.split('\n')) {
      final line = raw.replaceAll(_noise, '').trim();
      if (line.isEmpty) continue;
      final p = _part.firstMatch(line);
      if (p != null) {
        close();
        sections.add(_Section('Part ${p.group(1)!.toUpperCase()}'));
        newSection = true;
        final s = _spec.firstMatch(line); // "PART A:(5*1)" on one line
        if (s != null) _applySpec(sections.last, s);
        continue;
      }
      final s = _spec.firstMatch(line);
      if (s != null && sections.isNotEmpty && sections.last.marks == 0 && line.length < 40) {
        _applySpec(sections.last, s);
        continue;
      }
      if (_or.hasMatch(line)) {
        orPending = true;
        continue;
      }
      final q = _numbered.firstMatch(line);
      if (q != null) {
        final n = int.parse(q.group(1)!);
        final body = q.group(3) ?? '';
        // Accept the next number, allowing one lost to OCR — or a jump where a
        // part or the page starts (Part B begins at Q11 even if Q10 was missed;
        // a photo of page 2 starts mid-paper).
        final next = n > last && (n <= last + 2 || ((newSection || last == 0) && n <= last + 15));
        if (next && (body.length > 3 || q.group(2) != null)) {
          close();
          last = n;
          newSection = false;
          orPending = false;
          cur = _RawQ(n, q.group(2), sections.isEmpty ? '' : sections.last.name, body);
          continue;
        }
      }
      final a = _alt.firstMatch(line);
      final c = cur;
      final isAlt = a != null &&
          c != null &&
          ((a.group(1) == 'b' && c.alt != 'b' && (orPending || !hasOr || (c.alt == 'a' && mainAlt.hasMatch(line)))) ||
              (a.group(1) == 'a' && c.alt == null && c.text.trim().length < 4));
      if (isAlt) {
        orPending = false;
        final section = c.section;
        close();
        cur = _RawQ(last, a.group(1), section, a.group(2) ?? '');
        continue;
      }
      if (cur != null) cur!.text += ' $line';
    }
    close();
    return (sections: sections, questions: out);
  }

  List<_RawQ> _verbQuestions(String text) {
    final out = <_RawQ>[];
    _RawQ? cur;
    var section = 'Part A';
    for (final raw in text.split('\n')) {
      final line = raw.replaceAll(_noise, '').trim().replaceAll(RegExp(r'^\|+|\|+$'), '').trim();
      if (line.isEmpty) continue;
      final p = _part.firstMatch(line);
      if (p != null) {
        section = 'Part ${p.group(1)!.toUpperCase()}';
        continue;
      }
      if (out.isNotEmpty && RegExp(r'part\s*[-–]?\s*b|answer any', caseSensitive: false).hasMatch(line)) {
        section = 'Part B';
      }
      final m = _verbStart.firstMatch(line);
      if (m != null) {
        if (cur != null) out.add(cur);
        cur = _RawQ(out.length + 1, null, section, line.substring(m.end - m.group(1)!.length));
      } else if (cur != null && line.length > 3) {
        cur.text += ' $line';
      }
    }
    if (cur != null) out.add(cur);
    return [for (final q in out) if (q.text.length > 12) q];
  }

  /// Syllabus text ("UNIT-I  INTRODUCTION  Evolution of…-Computer Types-…").
  static Syllabus syllabusFrom(String text) {
    final unitRe = RegExp(r'^\s*UNIT\s*[-–:.]?\s*([IVX]+|\d)\b[\s:.\-–]*(.*)$', caseSensitive: false, multiLine: true);
    final matches = unitRe.allMatches(text).toList();
    final units = <SyllabusUnit>[];
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final number = _roman(m.group(1)!);
      if (number == null || units.any((u) => u.number == number)) continue;
      final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
      final lines = [
        if (m.group(2)!.trim().isNotEmpty) m.group(2)!.trim(),
        ...text.substring(m.end, end).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
      ];
      if (lines.isEmpty) continue;
      // A short all-caps line is the unit title; the rest are topics.
      var title = 'Unit $number';
      if (lines.first.length < 60 && lines.first == lines.first.toUpperCase()) {
        title = _titleCase(lines.removeAt(0));
      }
      final topics = lines
          .join(' ')
          .split(RegExp(r'\s*[-–,;]\s*(?=[A-Z0-9])|\s+[-–]\s*|\s*[-–]\s+|\.\s+|\s*,\s*'))
          .map((t) => t.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[.\s]+$'), '').trim())
          .where((t) => t.length > 2 && t.toLowerCase() != 'introduction')
          .toList();
      units.add(SyllabusUnit(number: number, title: title, topics: topics));
    }
    units.sort((a, b) => a.number.compareTo(b.number));
    return Syllabus(units: units);
  }

  /// Numbered lines of an IMP list or question bank ("1. What is…", "Q3) …").
  List<Map<String, Object?>> questionList(String text, {int? unitHint}) {
    final items = <Map<String, Object?>>[];
    final start = RegExp(r'^\s*(?:Q\.?\s*)?\d{1,3}\s*[\.\):]\s*(.+)$');
    final unitHead = RegExp(r'^\s*UNIT\s*[-–:.]?\s*([IVX]+|\d)\b', caseSensitive: false);
    var unit = unitHint;
    String? cur;
    void close() {
      final t = cur?.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t != null && t.length > 6) {
        final m = _marks.firstMatch(t);
        final body = m == null ? t : t.substring(0, m.start).trim();
        final tag = _tagger?.tag(body);
        items.add({
          'text': body,
          'marks': m == null ? 0 : int.parse(m.group(1) ?? m.group(2)!),
          'unit': unit ?? tag?.unit,
          'topic': tag?.topic,
        });
      }
      cur = null;
    }

    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final u = unitHead.firstMatch(line);
      if (u != null) {
        close();
        unit = _roman(u.group(1)!) ?? unit;
        continue;
      }
      final m = start.firstMatch(line);
      if (m != null) {
        close();
        cur = m.group(1);
      } else if (cur != null) {
        cur = '$cur $line';
      } else if (_verbStart.hasMatch(line)) {
        cur = line;
      }
    }
    close();
    return items;
  }

  static int? _roman(String s) {
    final n = int.tryParse(s);
    if (n != null) return n;
    const map = {'I': 1, 'II': 2, 'III': 3, 'IV': 4, 'V': 5, 'VI': 6, 'VII': 7, 'VIII': 8};
    return map[s.toUpperCase()];
  }

  static String _titleCase(String s) => s.toLowerCase().split(RegExp(r'\s+')).map((w) {
        if (w == 'and' || w == 'of' || w.isEmpty) return w;
        if (w.contains('/')) return w.toUpperCase(); // I/O
        return '${w[0].toUpperCase()}${w.substring(1)}';
      }).join(' ');
}

void _applySpec(_Section section, RegExpMatch s) {
  final a = int.parse(s.group(1)!), b = int.parse(s.group(2)!);
  // "(2 × 10)" and "(10 × 2)" both mean 2-markers in Part A; "(3 × 5)" and
  // "(16 × 5)" mean 5- and 16-markers in Part B. Short part: the smaller
  // number is the marks; long part: the larger.
  final long = section.name.endsWith('B');
  section
    ..marks = long ? math.max(a, b) : math.min(a, b)
    ..count = long ? math.min(a, b) : math.max(a, b);
}

class _Section {
  _Section(this.name);
  final String name;
  int marks = 0;
  int count = 0;
}

class _RawQ {
  _RawQ(this.n, this.alt, this.section, this.text);
  final int n;
  final String? alt;
  final String section;
  String text;
}

/// Picks a question's unit and topic by matching it against syllabus topics
/// (BM25). On the labelled CAO set it gets about 4 in 5 units right and stays
/// silent when nothing matches well.
class UnitTagger {
  UnitTagger(Syllabus syllabus) {
    for (final u in syllabus.units) {
      for (final t in u.topics) {
        _docs.add((unit: u.number, topic: t, terms: _tokens('$t $t ${u.title}')));
      }
    }
    for (final d in _docs) {
      for (final w in d.terms.toSet()) {
        _df[w] = (_df[w] ?? 0) + 1;
      }
    }
    _avg = _docs.isEmpty ? 1 : _docs.fold(0, (s, d) => s + d.terms.length) / _docs.length;
  }

  final _docs = <({int unit, String topic, List<String> terms})>[];
  final _df = <String, int>{};
  late final double _avg;
  static const minScore = 1.0;

  static const _stop = {
    'the', 'and', 'for', 'with', 'what', 'explain', 'define', 'describe', 'differentiate', 'between', 'draw',
    'write', 'discuss', 'give', 'brief', 'detail', 'neat', 'diagram', 'example', 'its', 'are', 'how', 'why',
    'which', 'this', 'that', 'from', 'into', 'using', 'used', 'use', 'any', 'one', 'two', 'short', 'note',
    'notes', 'about', 'calculate', 'find', 'also', 'basic', 'concept', 'concepts', 'types', 'type', 'various',
    'different', 'difference',
  };

  static String _stem(String w) {
    for (final s in const ['ations', 'ation', 'ings', 'ing', 'ies', 'es', 'ed', 's']) {
      if (w.endsWith(s) && w.length - s.length >= 3) return w.substring(0, w.length - s.length) + (s == 'ies' ? 'y' : '');
    }
    return w;
  }

  static List<String> _tokens(String s) => [
        for (final m in RegExp(r'[a-z]{2,}').allMatches(s.toLowerCase()))
          if (!_stop.contains(m.group(0))) _stem(m.group(0)!),
      ];

  ({int unit, String topic, double score})? tag(String question) {
    if (_docs.isEmpty) return null;
    final q = _tokens(question).toSet();
    ({int unit, String topic, double score})? best;
    final n = _docs.length;
    for (final d in _docs) {
      var s = 0.0;
      for (final w in q) {
        final f = d.terms.where((t) => t == w).length;
        if (f == 0) continue;
        final df = _df[w]!;
        final idf = math.log(1 + (n - df + 0.5) / (df + 0.5));
        s += idf * f * 2.2 / (f + 1.2 * (0.25 + 0.75 * d.terms.length / _avg));
      }
      if (best == null || s > best.score) best = (unit: d.unit, topic: d.topic, score: s);
    }
    return best != null && best.score >= minScore ? best : null;
  }
}
