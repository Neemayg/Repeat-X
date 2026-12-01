import 'dart:convert';

import 'package:archive/archive.dart';

/// Gemini can't read .docx/.pptx directly, but both are zipped XML: pull the
/// visible text out on the phone (free, offline) and send text instead.
/// Slides keep their number so answers can later point at "slide 14".
String? officeText(List<int> bytes, {required String fileName}) {
  final lower = fileName.toLowerCase();
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }

  String textOf(ArchiveFile f, String tag) {
    final xml = utf8.decode(f.content as List<int>, allowMalformed: true);
    final out = StringBuffer();
    // Paragraph ends become newlines; text runs are concatenated.
    final pattern = RegExp('<$tag(?: [^>]*)?>([^<]*)</$tag>|</(?:w|a):p>');
    for (final m in pattern.allMatches(xml)) {
      if (m.group(1) != null) {
        out.write(_unescape(m.group(1)!));
      } else {
        out.write('\n');
      }
    }
    return out.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  if (lower.endsWith('.docx')) {
    final doc = zip.files.where((f) => f.name == 'word/document.xml').firstOrNull;
    return doc == null ? null : textOf(doc, 'w:t');
  }
  if (lower.endsWith('.pptx')) {
    final slideRe = RegExp(r'^ppt/slides/slide(\d+)\.xml$');
    final slides = zip.files.where((f) => slideRe.hasMatch(f.name)).toList()
      ..sort((a, b) => int.parse(slideRe.firstMatch(a.name)!.group(1)!)
          .compareTo(int.parse(slideRe.firstMatch(b.name)!.group(1)!)));
    if (slides.isEmpty) return null;
    return slides
        .map((s) => '[Slide ${slideRe.firstMatch(s.name)!.group(1)}]\n${textOf(s, 'a:t')}')
        .join('\n\n');
  }
  return null;
}

/// Text of each slide, in order (empty string for picture-only slides).
List<String>? pptxSlideTexts(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }
  final slideRe = RegExp(r'^ppt/slides/slide(\d+)\.xml$');
  final slides = zip.files.where((f) => slideRe.hasMatch(f.name)).toList()
    ..sort((a, b) => _num(slideRe, a.name).compareTo(_num(slideRe, b.name)));
  return [
    for (final s in slides)
      RegExp(r'<a:t(?: [^>]*)?>([^<]*)</a:t>|</a:p>')
          .allMatches(utf8.decode(s.content as List<int>, allowMalformed: true))
          .map((m) => m.group(1) == null ? '\n' : _unescape(m.group(1)!))
          .join()
          .trim(),
  ];
}

/// Pictures on one slide (many college PPTs are just screenshots of notes).
class SlideImage {
  const SlideImage(this.slide, this.bytes, this.mimeType);
  final int slide;
  final List<int> bytes;
  final String mimeType;
}

/// Images referenced by each slide, via ppt/slides/_rels/slideN.xml.rels.
List<SlideImage> pptxSlideImages(List<int> bytes, {required Set<int> slides}) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final byName = {for (final f in zip.files) f.name: f};
  final out = <SlideImage>[];
  for (final n in slides.toList()..sort()) {
    final rels = byName['ppt/slides/_rels/slide$n.xml.rels'];
    if (rels == null) continue;
    final xml = utf8.decode(rels.content as List<int>, allowMalformed: true);
    for (final m in RegExp(r'Target="\.\./media/([^"]+)"').allMatches(xml)) {
      final name = m.group(1)!;
      final mime = switch (name.toLowerCase().split('.').last) {
        'png' => 'image/png',
        'jpg' || 'jpeg' => 'image/jpeg',
        'webp' => 'image/webp',
        _ => null, // emf/wmf/gif and others: skip
      };
      final f = byName['ppt/media/$name'];
      if (mime != null && f != null) out.add(SlideImage(n, f.content as List<int>, mime));
    }
  }
  return out;
}

int _num(RegExp re, String name) => int.parse(re.firstMatch(name)!.group(1)!);

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
