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

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
