import 'dart:typed_data';

import '../ai/gemini_client.dart';
import '../ai/prompts.dart';
import '../data/database.dart';
import '../engine/extraction.dart';
import '../engine/file_kind.dart';
import '../engine/office_text.dart';
import '../models/paper.dart';
import '../models/question.dart';
import '../models/syllabus.dart';
import 'notes_service.dart';

/// A file the student picked, with the kind they confirmed.
class PickedFile {
  PickedFile({required this.name, required this.bytes, required this.guess}) : kind = guess.kind;
  final String name;
  final Uint8List bytes;
  final FileGuess guess;
  FileKind kind;

  String? get mimeType {
    final l = name.toLowerCase();
    if (l.endsWith('.pdf')) return 'application/pdf';
    if (l.endsWith('.png')) return 'image/png';
    if (l.endsWith('.jpg') || l.endsWith('.jpeg')) return 'image/jpeg';
    if (l.endsWith('.webp')) return 'image/webp';
    if (l.endsWith('.heic')) return 'image/heic';
    return null; // .docx / .pptx -> text extraction
  }
}

enum IngestStatus { waiting, reading, done, duplicate, skipped, failed }

class IngestOutcome {
  const IngestOutcome(this.status, {this.message, this.paper, this.issues = const [], this.questionCount = 0});
  final IngestStatus status;
  final String? message;
  final Paper? paper;
  final List<ReviewIssue> issues;
  final int questionCount;
}

/// Reads one file with the student's Gemini key and stores the result.
/// Order matters: syllabus first, so papers can be tagged with units.
class IngestService {
  IngestService({required this.db, required this.gemini});
  final AppDatabase db;
  final GeminiClient gemini;

  /// Syllabus files first, then papers, then everything else.
  static List<PickedFile> processingOrder(List<PickedFile> files) {
    int rank(FileKind k) => switch (k) {
          FileKind.syllabus => 0,
          FileKind.paper => 1,
          FileKind.teacherImp => 2,
          FileKind.questionBank => 3,
          FileKind.notes => 4,
          FileKind.other => 5,
        };
    return [...files]..sort((a, b) => rank(a.kind).compareTo(rank(b.kind)));
  }

  Future<IngestOutcome> ingest(PickedFile file, {required String subjectId}) async {
    try {
      return switch (file.kind) {
        FileKind.syllabus => await _syllabus(file, subjectId),
        FileKind.paper => await _paper(file, subjectId),
        FileKind.teacherImp || FileKind.questionBank => await _questionList(file, subjectId),
        FileKind.notes => await _notes(file, subjectId),
        FileKind.other => const IngestOutcome(IngestStatus.skipped, message: 'Not used — change its type to use it.'),
      };
    } on GeminiException catch (e) {
      return IngestOutcome(IngestStatus.failed, message: e.message);
    } catch (e) {
      return IngestOutcome(IngestStatus.failed, message: 'Couldn’t read this file ($e).');
    }
  }

  Future<List<ImagePart>> _parts(PickedFile f) async {
    final mime = f.mimeType;
    if (mime == null) return const [];
    return [ImagePart(f.bytes, mimeType: mime)];
  }

  Future<IngestOutcome> _syllabus(PickedFile f, String subjectId) async {
    final text = f.mimeType == null ? officeText(f.bytes, fileName: f.name) : null;
    final json = await gemini.generateJson(
      prompt: text == null ? syllabusPrompt : '$syllabusPrompt\n\n$text',
      schema: syllabusSchema,
      images: await _parts(f),
    );
    final syllabus = Syllabus.fromJson(json);
    if (syllabus.units.isEmpty) {
      return const IngestOutcome(IngestStatus.failed, message: 'No units found in this file.');
    }
    await db.saveSyllabus(subjectId, syllabus);
    return IngestOutcome(IngestStatus.done, message: '${syllabus.units.length} units found');
  }

  Future<IngestOutcome> _paper(PickedFile f, String subjectId) async {
    final syllabus = await db.syllabus(subjectId);
    final json = await gemini.generateJson(
      prompt: paperExtractionPrompt(syllabus: syllabus?.toPromptText()),
      schema: paperExtractionSchema,
      images: await _parts(f),
    );
    var paper = parsePaperExtraction(
      json,
      paperId: '${subjectId}_${DateTime.now().microsecondsSinceEpoch}',
      subjectId: subjectId,
      sourceFileName: f.name,
    );
    // The printed header wins; the file-name year is only a fallback hint.
    if (paper.year == null && f.guess.yearHint != null) {
      paper = paper.copyWith(year: f.guess.yearHint);
    }
    final existing = await db.papers(subjectId);
    final dup = existing.where((p) => looksLikeSamePaper(p, paper)).firstOrNull;
    if (dup != null) {
      await db.savePaper(paper, duplicateOf: dup.id);
      return IngestOutcome(IngestStatus.duplicate,
          message: 'Same paper as “${dup.sourceFileName ?? dup.title}” — counted once.');
    }
    await db.savePaper(paper);
    return IngestOutcome(
      IngestStatus.done,
      paper: paper,
      issues: validatePaper(paper),
      questionCount: paper.questions.length,
    );
  }

  Future<IngestOutcome> _notes(PickedFile f, String subjectId) async {
    final r = await NotesService(db: db, gemini: gemini).ingest(
      subjectId: subjectId,
      fileName: f.name,
      bytes: f.bytes,
      unit: f.guess.unit,
    );
    return IngestOutcome(
      IngestStatus.done,
      message: '${r.chunks} pages indexed for answers'
          '${r.picturePagesSkipped == 0 ? '' : ' · ${r.picturePagesSkipped} picture pages need a Gemini key'}',
    );
  }

  Future<IngestOutcome> _questionList(PickedFile f, String subjectId) async {
    final syllabus = await db.syllabus(subjectId);
    final text = f.mimeType == null ? officeText(f.bytes, fileName: f.name) : null;
    if (f.mimeType == null && text == null) {
      return const IngestOutcome(IngestStatus.failed, message: 'Couldn’t open this file type.');
    }
    final prompt = questionListPrompt(syllabus: syllabus?.toPromptText(), unitHint: f.guess.unit);
    final json = await gemini.generateJson(
      prompt: text == null ? prompt : '$prompt\n\nDocument:\n$text',
      schema: questionListSchema,
      images: await _parts(f),
    );
    final source = f.kind == FileKind.teacherImp ? SourceKind.teacherImp : SourceKind.questionBank;
    final paperId = '${subjectId}_${DateTime.now().microsecondsSinceEpoch}';
    final items = ((json['questions'] as List?) ?? const []).cast<Map<String, Object?>>();
    final questions = <Question>[
      for (var i = 0; i < items.length; i++)
        Question(
          id: '$paperId/${i + 1}',
          paperId: paperId,
          source: source,
          number: '${i + 1}',
          marks: (items[i]['marks'] as num?)?.toInt() ?? 0,
          text: (items[i]['text'] as String? ?? '').trim(),
          unit: (items[i]['unit'] as num?)?.toInt() ?? f.guess.unit,
          topic: items[i]['topic'] as String?,
        ),
    ].where((q) => q.text.isNotEmpty).toList();
    await db.saveQuestions(subjectId, questions);
    // Teacher IMP files usually carry the answers too — index them as notes.
    if (f.kind == FileKind.teacherImp) {
      await NotesService(db: db, gemini: gemini)
          .ingest(subjectId: subjectId, fileName: f.name, bytes: f.bytes, unit: f.guess.unit);
    }
    return IngestOutcome(IngestStatus.done,
        message: '${questions.length} questions added', questionCount: questions.length);
  }

  /// After review: the student's confirmed questions become analysable evidence.
  static Future<void> confirmPaper(AppDatabase db, Paper paper) async {
    await db.savePaper(paper, reviewed: true);
    await db.saveQuestions(paper.subjectId, [for (final q in paper.questions) q.toQuestion(paper: paper)]);
  }
}
