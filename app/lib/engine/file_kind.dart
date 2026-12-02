/// Guesses what an imported file is from its path, the way students actually
/// organise folders, e.g. `CAO/MST-1/Unit-2/IMP_SIR_2.pdf` or
/// `CAO/Paper/CAO endsem pyq 23.pdf`. The student always confirms the guess;
/// the year in a file name is only a hint (real papers prove it is often wrong).
library;

enum FileKind {
  syllabus('Syllabus'),
  paper('Past paper'),
  questionBank('Question bank'),
  teacherImp('Teacher’s IMP list'),
  notes('Notes'),
  /// Not clear from the name: the app reads the file and decides.
  other('Auto-detect');

  const FileKind(this.label);
  final String label;
}

enum ExamHint { mst1, mst2, endSem }

class FileGuess {
  const FileGuess({required this.kind, this.unit, this.exam, this.yearHint});
  final FileKind kind;
  final int? unit;
  final ExamHint? exam;
  final int? yearHint;

  @override
  String toString() => 'FileGuess($kind, unit: $unit, exam: $exam, year: $yearHint)';
}

final _unitRe = RegExp(r'unit[\s_\-]*([1-9]|i{1,3}|iv|v)(?![a-z])', caseSensitive: false);
final _mstRe = RegExp(r'\b(?:mst|internal assessment test)[\s_\-]*(1|2|i{1,2})\b', caseSensitive: false);
final _yearRe = RegExp(r'(?<![0-9])(20\d{2}|\d{2})(?![0-9])');

const _roman = {'i': 1, 'ii': 2, 'iii': 3, 'iv': 4, 'v': 5};

int? _unitIn(String s) {
  final matches = _unitRe.allMatches(s).toList();
  final units = <int>{};
  for (final m in matches) {
    final raw = m.group(1)!.toLowerCase();
    final n = int.tryParse(raw) ?? _roman[raw];
    if (n != null) units.add(n);
  }
  // "Unit-3,Unit-4_IMP.pdf" spans units: leave it for the student.
  return units.length == 1 ? units.first : null;
}

ExamHint? _examIn(String s) {
  final lower = s.toLowerCase();
  final m = _mstRe.firstMatch(lower);
  if (m != null) {
    final n = m.group(1)!;
    return (n == '1' || n == 'i') ? ExamHint.mst1 : ExamHint.mst2;
  }
  if (RegExp(r'end[\s_\-]*(sem|term)').hasMatch(lower)) return ExamHint.endSem;
  return null;
}

FileGuess guessFileKind(String path) {
  final segments = path.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).toList();
  final name = segments.isEmpty ? path : segments.last;
  final folders = segments.length > 1 ? segments.sublist(0, segments.length - 1) : <String>[];
  final lowerName = name.toLowerCase();
  final lowerPath = segments.join('/').toLowerCase();

  // Unit: file name first, then the nearest folder that names one.
  int? unit = _unitIn(name);
  if (unit == null) {
    for (final f in folders.reversed) {
      unit = _unitIn(f);
      if (unit != null) break;
    }
  }
  final exam = _examIn(name) ?? folders.reversed.map(_examIn).whereType<ExamHint>().firstOrNull;

  int? yearHint;
  final nameNoExt = lowerName.replaceAll(RegExp(r'\.[a-z0-9]+$'), '');
  final ym = _yearRe.allMatches(nameNoExt).toList();
  if (ym.isNotEmpty && RegExp(r'pyq|paper|endsem|end sem|mst').hasMatch(nameNoExt)) {
    final raw = ym.last.group(1)!;
    final v = int.parse(raw);
    if (raw.length == 4 && v >= 2010 && v <= 2099) yearHint = v;
    if (raw.length == 2 && v >= 10 && v <= 40) yearHint = 2000 + v;
  }

  bool has(String pattern) => RegExp(pattern).hasMatch(lowerName);

  final FileKind kind;
  if (has(r'syllabus')) {
    kind = FileKind.syllabus;
  } else if (has(r'\bimp\b|_imp|imp_|important|\bimps?s?\b')) {
    kind = FileKind.teacherImp;
  } else if (has(r'assign|question bank|questions?[\s_]bank|\bmcq|marker|tutorial|practice|questions? on')) {
    kind = FileKind.questionBank;
  } else if (has(r'pyq|end[\s_\-]*(sem|term)|\bmst\b|mst[\s_\-]*\d|question paper|\bpaper\b')) {
    // A PYQ collection inside a unit folder is a compiled bank, not one paper.
    kind = unit != null ? FileKind.questionBank : FileKind.paper;
  } else if (lowerPath.contains('/paper/') || lowerPath.startsWith('paper/') ||
      folders.any((f) => f.toLowerCase() == 'papers')) {
    kind = FileKind.paper;
  } else if (has(r'notes?|unit|chapter|ppt|lecture|slides|handwritten|final|complete') ||
      lowerName.endsWith('.pptx') ||
      unit != null) {
    kind = FileKind.notes;
  } else {
    kind = FileKind.other;
  }

  return FileGuess(
    kind: kind,
    unit: kind == FileKind.paper ? null : unit,
    exam: exam,
    yearHint: kind == FileKind.paper ? yearHint : null,
  );
}

/// Decides what a file is from its text, for files whose name gave no clue.
/// Checked on a real semester folder: syllabus, five past papers (typed,
/// scanned and a cropped photo) and unit notes all came out right.
FileKind kindFromText(String text, {required int pages}) {
  final t = text.toLowerCase();
  final head = t.length > 2000 ? t.substring(0, 2000) : t;
  final units = RegExp(r'^\s*unit\s*[-–:.]?\s*([ivx]+|\d)\b', multiLine: true).allMatches(t).length;
  final examHeader = RegExp(
    r'max\.?\s*marks|duration\s*:|registration\s*no|roll\s*no|end\s*-?\s*sem|mid\s*-?\s*sem|\bmst\b|time\s*:\s*\d|answer\s+(?:all|any)',
  ).hasMatch(head);
  if (units >= 2 &&
      RegExp(r'syllabus|course\s+content|course\s+outcome|course\s+objective').hasMatch(head) &&
      !examHeader) {
    return FileKind.syllabus;
  }
  if (units >= 3 && pages <= 3 && !examHeader) return FileKind.syllabus;
  // Papers print a course-outcome code and a Bloom level beside each question,
  // even when a photo crops the header off.
  final clo = RegExp(r'\bclo\s*[-–]?\s*\d').allMatches(t).length;
  final bloom = RegExp(r'\b(?:remember|understand|apply|analy[sz]e)\b').allMatches(t).length;
  if ((examHeader || clo >= 2 || (clo >= 1 && bloom >= 2)) && pages <= 4) return FileKind.paper;
  final numbered = RegExp(r'^\s*(?:q\.?\s*)?\d{1,2}\s*[\.\)]\s*\S', multiLine: true).allMatches(t).length;
  if (numbered >= 6 && pages <= 8) return FileKind.questionBank;
  return FileKind.notes;
}
