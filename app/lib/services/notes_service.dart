import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import '../ai/gemini_client.dart';
import '../ai/prompts.dart';
import '../data/database.dart';
import '../engine/notes_chunker.dart';
import '../engine/office_text.dart';
import '../models/note_chunk.dart';
import 'ocr_service.dart';

/// Turns a notes file into searchable chunks.
///
/// The phone reads everything it can itself — typed PDFs, Word files, slide
/// text — for free. Only pictures (scans, photographed or handwritten pages,
/// slides that are screenshots) go to Gemini, and only those pages.
class NotesService {
  NotesService({required this.db, this.gemini, this.ocr});
  final AppDatabase db;
  final GeminiClient? gemini;

  /// Used for picture pages when there is no Gemini key.
  final OcrService? ocr;

  Future<NotesResult> ingest({
    required String subjectId,
    required String fileName,
    required Uint8List bytes,
    int? unit,
  }) async {
    final lower = fileName.toLowerCase();
    final List<NoteChunk> chunks;
    var picturePagesLeft = 0;

    if (lower.endsWith('.pdf')) {
      final pages = gemini == null && ocr != null ? await ocr!.pdfPages(bytes) : await _pdfPageTexts(bytes);
      final readable = chunksFromPages(subjectId: subjectId, fileName: fileName, pageTexts: pages, unit: unit);
      final missing = [for (var i = 0; i < pages.length; i++) if (!pageHasText(pages[i])) i + 1];
      final fromModel = missing.isEmpty ? <NoteChunk>[] : await _transcribePdf(subjectId, fileName, bytes, missing, unit);
      if (missing.isNotEmpty && gemini == null) picturePagesLeft = missing.length;
      chunks = [...readable, ...fromModel]..sort((a, b) => a.order.compareTo(b.order));
    } else if (lower.endsWith('.pptx')) {
      final texts = pptxSlideTexts(bytes) ?? const [];
      final readable = chunksFromPages(
          subjectId: subjectId, fileName: fileName, pageTexts: texts, unit: unit, locationPrefix: 'slide');
      final missing = {for (var i = 0; i < texts.length; i++) if (!pageHasText(texts[i])) i + 1};
      final fromModel = missing.isEmpty
          ? <NoteChunk>[]
          : gemini == null
              ? await _ocrSlides(subjectId, fileName, bytes, missing, unit)
              : await _transcribeSlides(subjectId, fileName, bytes, missing, unit);
      if (missing.isNotEmpty && gemini == null && ocr == null) picturePagesLeft = missing.length;
      chunks = [...readable, ...fromModel]..sort((a, b) => a.order.compareTo(b.order));
    } else if (lower.endsWith('.docx')) {
      final text = officeText(bytes, fileName: fileName) ?? '';
      chunks = chunksFromPlainText(subjectId: subjectId, fileName: fileName, text: text, unit: unit);
    } else {
      // A photo of notes.
      final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      chunks = gemini == null
          ? ocr == null
              ? const []
              : chunksFromPlainText(
                  subjectId: subjectId,
                  fileName: fileName,
                  text: await ocr!.image(bytes, extension: lower.split('.').last),
                  unit: unit)
          : _fromModel(subjectId, fileName, unit, 'photo',
              await gemini!.generateJson(
                prompt: notesTranscriptionPrompt(),
                schema: notesTranscriptionSchema,
                images: [ImagePart(bytes, mimeType: mime)],
              ));
      if (gemini == null && ocr == null) picturePagesLeft = 1;
    }

    await db.replaceNoteChunks(subjectId, fileName, chunks);
    return NotesResult(chunks: chunks.length, picturePagesSkipped: picturePagesLeft);
  }

  Future<List<String>> _pdfPageTexts(Uint8List bytes) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      final out = <String>[];
      for (final page in doc.pages) {
        // loadText() returns PdfPageText (2.x) or String depending on version.
        final dynamic t = await page.loadText();
        out.add(t is String ? t : ((t?.text as String?) ?? ''));
      }
      return out;
    } finally {
      await doc.dispose();
    }
  }

  Future<List<NoteChunk>> _transcribePdf(
      String subjectId, String fileName, Uint8List bytes, List<int> pages, int? unit) async {
    final g = gemini;
    if (g == null) return const [];
    final prompt = notesTranscriptionPrompt(onlyPages: pages);
    final json = bytes.length <= GeminiClient.inlineLimitBytes
        ? await g.generateJson(
            prompt: prompt, schema: notesTranscriptionSchema, images: [ImagePart(bytes, mimeType: 'application/pdf')])
        : await g.generateJson(
            prompt: prompt,
            schema: notesTranscriptionSchema,
            files: [await g.uploadFile(bytes, mimeType: 'application/pdf', displayName: fileName)],
          );
    return _fromModel(subjectId, fileName, unit, 'p.', json);
  }

  Future<List<NoteChunk>> _transcribeSlides(
      String subjectId, String fileName, Uint8List bytes, Set<int> slides, int? unit) async {
    final g = gemini;
    if (g == null) return const [];
    final images = pptxSlideImages(bytes, slides: slides);
    final out = <NoteChunk>[];
    // Small batches keep each request well under the inline limit.
    for (var i = 0; i < images.length; i += 6) {
      final batch = images.skip(i).take(6).toList();
      final json = await g.generateJson(
        prompt: notesTranscriptionPrompt(imageLabels: [for (final b in batch) 'slide ${b.slide}']),
        schema: notesTranscriptionSchema,
        images: [for (final b in batch) ImagePart(Uint8List.fromList(b.bytes), mimeType: b.mimeType)],
      );
      out.addAll(_fromModel(subjectId, fileName, unit, 'slide', json));
    }
    // Several images on one slide come back as several entries: merge per slide.
    final bySlide = <String, NoteChunk>{};
    for (final c in out) {
      final prev = bySlide[c.location];
      bySlide[c.location] = prev == null
          ? c
          : NoteChunk(
              id: prev.id,
              subjectId: subjectId,
              fileName: fileName,
              location: prev.location,
              text: '${prev.text}\n${c.text}',
              unit: unit,
              heading: prev.heading ?? c.heading,
              order: prev.order,
            );
    }
    return bySlide.values.toList();
  }

  /// Picture-only slides read with on-device OCR.
  Future<List<NoteChunk>> _ocrSlides(
      String subjectId, String fileName, Uint8List bytes, Set<int> slides, int? unit) async {
    final o = ocr;
    if (o == null) return const [];
    final texts = <int, String>{};
    for (final img in pptxSlideImages(bytes, slides: slides)) {
      final t = await o.image(Uint8List.fromList(img.bytes), extension: img.mimeType.split('/').last);
      texts[img.slide] = '${texts[img.slide] ?? ''}\n$t'.trim();
    }
    return [
      for (final e in texts.entries)
        if (pageHasText(e.value))
          NoteChunk(
            id: '$subjectId|$fileName|${e.key}',
            subjectId: subjectId,
            fileName: fileName,
            location: 'slide ${e.key}',
            text: e.value,
            unit: unit,
            order: e.key - 1,
          ),
    ];
  }

  List<NoteChunk> _fromModel(String subjectId, String fileName, int? unit, String prefix, Map<String, Object?> json) => [
        for (final p in (json['pages'] as List? ?? const []).cast<Map<String, Object?>>())
          if (((p['text'] as String?) ?? '').trim().isNotEmpty)
            NoteChunk(
              id: '$subjectId|$fileName|${p['page']}',
              subjectId: subjectId,
              fileName: fileName,
              location: prefix == 'photo' ? 'photo' : '$prefix ${p['page']}',
              text: (p['text'] as String).trim(),
              heading: p['heading'] as String?,
              unit: unit,
              order: ((p['page'] as num?)?.toInt() ?? 1) - 1,
            ),
      ];
}

class NotesResult {
  const NotesResult({required this.chunks, required this.picturePagesSkipped});
  final int chunks;

  /// Picture-only pages left unread because there was no Gemini key.
  final int picturePagesSkipped;
}
