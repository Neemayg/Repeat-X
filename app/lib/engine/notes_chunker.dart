import '../models/note_chunk.dart';

/// Pages with less readable text than this are treated as pictures (scans,
/// photographed notes) and sent to Gemini instead.
const minPageChars = 40;

bool pageHasText(String text) => text.replaceAll(RegExp(r'[^A-Za-z]'), '').length >= minPageChars;

/// One chunk per PDF page (or slide) that has real text.
List<NoteChunk> chunksFromPages({
  required String subjectId,
  required String fileName,
  required List<String> pageTexts,
  int? unit,
  String locationPrefix = 'p.',
}) =>
    [
      for (var i = 0; i < pageTexts.length; i++)
        if (pageHasText(pageTexts[i]))
          NoteChunk(
            id: '$subjectId|$fileName|${i + 1}',
            subjectId: subjectId,
            fileName: fileName,
            location: '$locationPrefix ${i + 1}',
            text: pageTexts[i].trim(),
            unit: unit,
            order: i,
          ),
    ];

/// Word documents have no pages: split at question/heading lines
/// ("Q1.1.", "Unit 2", "3. Cache memory") or every ~1,500 characters.
List<NoteChunk> chunksFromPlainText({
  required String subjectId,
  required String fileName,
  required String text,
  int? unit,
  int maxChars = 1500,
}) {
  final heading = RegExp(r'^\s*(?:Q\s*\d+(?:\.\d+)*[\.\):]?|Unit\s*[-–]?\s*[0-9IVX]+|\d+(?:\.\d+)*[\.\)]\s+[A-Z])',
      caseSensitive: false);
  final sections = <List<String>>[[]];
  var size = 0;
  for (final line in text.split('\n')) {
    final startsNew = heading.hasMatch(line) && sections.last.isNotEmpty && size > 200;
    if (startsNew || size > maxChars) {
      sections.add([]);
      size = 0;
    }
    sections.last.add(line);
    size += line.length;
  }
  final out = <NoteChunk>[];
  for (final s in sections) {
    final body = s.join('\n').trim();
    if (!pageHasText(body)) continue;
    out.add(NoteChunk(
      id: '$subjectId|$fileName|s${out.length + 1}',
      subjectId: subjectId,
      fileName: fileName,
      location: 'section ${out.length + 1}',
      text: body,
      unit: unit,
      order: out.length,
    ));
  }
  return out;
}
