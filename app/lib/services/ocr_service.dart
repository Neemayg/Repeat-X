import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdfrx/pdfrx.dart';

import '../engine/notes_chunker.dart';

/// Reads text on the phone, free and offline: the PDF's own text layer where
/// there is one, and Google ML Kit text recognition for photos and scanned
/// pages. No key, no network.
class OcrService {
  OcrService();
  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  /// Whether the last [pdfPages] call used any page's own text layer.
  bool lastUsedTextLayer = false;

  Future<void> close() => _recognizer.close();

  /// Text of each page of a PDF, OCR-ing pages that have no text layer.
  Future<List<String>> pdfPages(Uint8List bytes, {bool ocrMissing = true, bool ocrAll = false}) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      final out = <String>[];
      lastUsedTextLayer = false;
      for (final page in doc.pages) {
        var text = '';
        if (!ocrAll) {
          // Typed on purpose: a wrong field name must fail the build, not the reader.
          final t = await page.loadText(); // statically typed: fullText is checked by the compiler
          text = t?.fullText ?? '';
        }
        if (ocrAll || (!pageHasText(text) && ocrMissing)) {
          text = await _ocrPage(page);
        } else {
          lastUsedTextLayer = true;
        }
        out.add(text);
      }
      return out;
    } finally {
      await doc.dispose();
    }
  }

  /// A photo (JPEG, PNG, HEIC) -> its text.
  Future<String> image(Uint8List bytes, {String extension = 'jpg'}) async {
    final file = await _temp(bytes, extension);
    try {
      return (await _recognizer.processImage(InputImage.fromFilePath(file.path))).text;
    } finally {
      await file.delete().catchError((_) => file);
    }
  }

  Future<String> _ocrPage(PdfPage page) async {
    // ~200 dpi on A4: sharp enough for ML Kit, small enough to be quick.
    const scale = 2.8;
    final img = await page.render(
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xffffffff,
    );
    if (img == null) return '';
    try {
      final uiImage = await img.createImage();
      final png = await uiImage.toByteData(format: ui.ImageByteFormat.png);
      uiImage.dispose();
      if (png == null) return '';
      return await image(png.buffer.asUint8List(), extension: 'png');
    } finally {
      img.dispose();
    }
  }

  static int _n = 0;
  Future<File> _temp(Uint8List bytes, String ext) async {
    final f = File('${Directory.systemTemp.path}/rx_ocr_${DateTime.now().microsecondsSinceEpoch}_${_n++}.$ext');
    return f.writeAsBytes(bytes, flush: true);
  }
}
