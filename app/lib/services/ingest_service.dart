import 'dart:typed_data';

import '../ai/gemini_client.dart';
import '../ai/prompts.dart';
import '../data/database.dart';
import '../engine/extraction.dart';
import '../engine/file_kind.dart';
import '../engine/office_text.dart';
import '../engine/offline_reader.dart';
import '../models/paper.dart';
import '../models/question.dart';
import '../models/syllabus.dart';
import 'notes_service.dart';
import 'ocr_service.dart';

/// A file the student picked, with the kind they confirmed.
class PickedFile {
  PickedFile({required this.name, required this.bytes, required this.guess}) : kind = guess.kind;
  final String name;
  final Uint8List bytes;
  final FileGuess guess;
  FileKind kind;

  /// Set when the kind was decided from the file's content.
  bool detected = false;

  /// Text read on the phone, kept so a file is never OCR'd twice.
  String? cachedText;
  bool cachedUsedTextLayer = false;
  int pages = 1;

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
  const IngestOutcome(this.status,
      {this.message, this.paper, this.issues = const [], this.questionCount = 0, this.refId});
  final IngestStatus status;

  /// Id of what this file produced (paper / question list), so the file can be
  /// deleted later together with everything that came from it.
  final String? refId;
  final String? message;
  final Paper? paper;
  final List<ReviewIssue> issues;
  final int questionCount;
}

/// Reads one file and stores the result. With a Gemini key the model reads
/// it (most accurate); without one everything runs on the phone: the file's
/// own text or ML Kit OCR, then [OfflineReader]. Order matters: syllabus
/// first, so papers can be tagged with units.
class IngestService {
  IngestService({required this.db, this.gemini, OcrService? ocr}) : _ocr = ocr;
  final AppDatabase db;
  final GeminiClient? gemini;
  OcrService? _ocr;
  OcrService get ocr => _ocr ??= OcrService();

  bool get usesAi => gemini != null;

  Future<void> dispose() async => _ocr?.close();

  /// All text in the file, read on the phone (once; cached on the file).
  Future<String> _localText(PickedFile f) async {
    if (f.cachedText != null) return f.cachedText!;
    final l = f.name.toLowerCase();
    String text;
    if (l.endsWith('.pdf')) {
      final pages = await ocr.pdfPages(f.bytes);
      f
        ..pages = pages.length
        ..cachedUsedTextLayer = ocr.lastUsedTextLayer;
      text = pages.join('\n');
    } else if (f.mimeType != null) {
      text = await ocr.image(f.bytes, extension: l.split('.').last);
    } else {
      text = officeText(f.bytes, fileName: f.name) ?? '';
      f.pages = (text.length / 3000).ceil().clamp(1, 999);
    }
    return f.cachedText = text;
  }

  /// Files marked Auto-detect are read and classified by their content, so
  /// none is skipped. Call before [processingOrder] so a detected syllabus
  /// still goes first.
  Future<void> detectKinds(List<PickedFile> files, {void Function(PickedFile)? onDetected}) async {
    for (final f in files.where((f) => f.kind == FileKind.other)) {
      try {
        f
          ..kind = kindFromText(await _localText(f), pages: f.pages)
          ..detected = true;
      } catch (_) {
        f.kind = FileKind.notes;
      }
      onDetected?.call(f);
    }
  }

  /// Reads a paper on the phone. A PDF's text layer can come out in table
  /// order (cells jumbled), so when one was used the rendered pages are OCR'd
  /// too and the version with more complete questions wins.
  Future<Map<String, Object?>> _offlinePaper(PickedFile f, Syllabus? syllabus) async {
    final reader = OfflineReader(syllabus: syllabus);
    Map<String, Object?> read(String text) => reader.paper(text, examHint: f.guess.exam, unitHint: f.guess.unit);
    final first = read(await _localText(f));
    if (!f.name.toLowerCase().endsWith('.pdf') || !f.cachedUsedTextLayer) return first;
    final second = read((await ocr.pdfPages(f.bytes, ocrAll: true)).join('\n'));
    int score(Map<String, Object?> j) {
      final qs = (j['questions'] as List).cast<Map<String, Object?>>();
      return qs.length + qs.where((q) => (q['marks'] as int? ?? 0) > 0).length;
    }
    return score(second) > score(first) ? second : first;
  }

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
      final outcome = switch (file.kind) {
        FileKind.syllabus => await _syllabus(file, subjectId),
        FileKind.paper => await _paper(file, subjectId),
        FileKind.teacherImp || FileKind.questionBank => await _questionList(file, subjectId),
        FileKind.notes => await _notes(file, subjectId),
        // Normally resolved by detectKinds first; read as notes if not.
        FileKind.other => await _notes(file, subjectId),
      };
      // Remember every file that produced something, so the Files tab can
      // show what was saved and the student can remove it later.
      if (outcome.status == IngestStatus.done) {
        await db.recordSource(
          subjectId: subjectId,
          name: file.name,
          kind: file.kind.name,
          refId: outcome.refId,
          summary: outcome.message ?? '${outcome.questionCount} questions',
          questionCount: outcome.questionCount,
        );
      }
      return outcome;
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
    final Syllabus syllabus;
    final g = gemini;
    if (g == null) {
      syllabus = OfflineReader.syllabusFrom(await _localText(f));
    } else {
      final text = f.mimeType == null ? officeText(f.bytes, fileName: f.name) : null;
      syllabus = Syllabus.fromJson(await g.generateJson(
        prompt: text == null ? syllabusPrompt : '$syllabusPrompt\n\n$text',
        schema: syllabusSchema,
        images: await _parts(f),
      ));
    }
    if (syllabus.units.isEmpty) {
      return const IngestOutcome(IngestStatus.failed, message: 'No units found in this file.');
    }
    await db.saveSyllabus(subjectId, syllabus);
    return IngestOutcome(IngestStatus.done, message: '${syllabus.units.length} units found');
  }

  Future<IngestOutcome> _paper(PickedFile f, String subjectId) async {
    final syllabus = await db.syllabus(subjectId);
    final g = gemini;
    final json = g == null
        ? await _offlinePaper(f, syllabus)
        : await g.generateJson(
            prompt: paperExtractionPrompt(syllabus: syllabus?.toPromptText()),
            schema: paperExtractionSchema,
            images: await _parts(f),
          );
    if (((json['questions'] as List?) ?? const []).isEmpty) {
      return const IngestOutcome(IngestStatus.failed,
          message: 'No questions found. Try a clearer photo, or add a Gemini key in Settings for better reading.');
    }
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
    // Saved straight away so nothing is lost if the student leaves before
    // reviewing; Review edits the same paper in place.
    await confirmPaper(db, paper);
    return IngestOutcome(
      IngestStatus.done,
      paper: paper,
      issues: validatePaper(paper),
      questionCount: paper.questions.length,
      refId: paper.id,
    );
  }

  Future<IngestOutcome> _notes(PickedFile f, String subjectId) async {
    final r = await NotesService(db: db, gemini: gemini, ocr: ocr).ingest(
      subjectId: subjectId,
      fileName: f.name,
      bytes: f.bytes,
      unit: f.guess.unit,
    );
    return IngestOutcome(
      IngestStatus.done,
      message: '${r.chunks} pages indexed for answers'
          '${r.picturePagesSkipped == 0 ? '' : ' · ${r.picturePagesSkipped} pages had no readable text'}',
    );
  }

  Future<IngestOutcome> _questionList(PickedFile f, String subjectId) async {
    final syllabus = await db.syllabus(subjectId);
    final text = f.mimeType == null ? officeText(f.bytes, fileName: f.name) : null;
    if (f.mimeType == null && text == null) {
      return const IngestOutcome(IngestStatus.failed, message: 'Couldn’t open this file type.');
    }
    final g = gemini;
    final Map<String, Object?> json;
    if (g == null) {
      json = {
        'questions': OfflineReader(syllabus: syllabus).questionList(text ?? await _localText(f), unitHint: f.guess.unit),
      };
    } else {
      final prompt = questionListPrompt(syllabus: syllabus?.toPromptText(), unitHint: f.guess.unit);
      json = await g.generateJson(
        prompt: text == null ? prompt : '$prompt\n\nDocument:\n$text',
        schema: questionListSchema,
        images: await _parts(f),
      );
    }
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
    if (questions.isEmpty) {
      return const IngestOutcome(IngestStatus.failed, message: 'No questions found in this file.');
    }
    await db.saveQuestions(subjectId, questions);
    // Teacher IMP files usually carry the answers too — index them as notes.
    if (f.kind == FileKind.teacherImp) {
      await NotesService(db: db, gemini: gemini, ocr: ocr)
          .ingest(subjectId: subjectId, fileName: f.name, bytes: f.bytes, unit: f.guess.unit);
    }
    return IngestOutcome(IngestStatus.done,
        message: '${questions.length} questions added', questionCount: questions.length, refId: paperId);
  }

  /// After review: the student's confirmed questions become analysable evidence.
  static Future<void> confirmPaper(AppDatabase db, Paper paper) async {
    await db.savePaper(paper, reviewed: true);
    // Replace, not add: questions removed during review must disappear.
    await db.deletePaperQuestions(paper.id);
    await db.saveQuestions(paper.subjectId, [for (final q in paper.questions) q.toQuestion(paper: paper)]);
  }
}
