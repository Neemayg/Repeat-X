/// One searchable piece of a student's notes: a PDF page, a slide, or a
/// section of a Word document.
class NoteChunk {
  const NoteChunk({
    required this.id,
    required this.subjectId,
    required this.fileName,
    required this.location,
    required this.text,
    this.unit,
    this.heading,
    this.order = 0,
  });

  final String id;
  final String subjectId;
  final String fileName;

  /// Human-readable place: "p. 14", "slide 6", "section 3".
  final String location;
  final String text;
  final int? unit;
  final String? heading;

  /// Position within the file, for showing neighbouring pages together.
  final int order;

  /// First meaningful line, used when no heading was given.
  String get title {
    if (heading != null && heading!.trim().isNotEmpty) return heading!.trim();
    final line = text
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.replaceAll(RegExp(r'[^A-Za-z]'), '').length >= 4, orElse: () => '');
    return line.length > 80 ? '${line.substring(0, 77)}…' : line;
  }

  Map<String, Object?> toRow() => {
        'id': id,
        'subject_id': subjectId,
        'file_name': fileName,
        'location': location,
        'text': text,
        'unit': unit,
        'heading': heading,
        'ord': order,
      };

  factory NoteChunk.fromRow(Map<String, Object?> r) => NoteChunk(
        id: r['id'] as String,
        subjectId: r['subject_id'] as String,
        fileName: r['file_name'] as String,
        location: r['location'] as String,
        text: r['text'] as String,
        unit: r['unit'] as int?,
        heading: r['heading'] as String?,
        order: r['ord'] as int? ?? 0,
      );
}
