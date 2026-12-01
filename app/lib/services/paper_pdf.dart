import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../engine/mock_paper.dart';
import '../engine/paper_generator.dart';
import '../models/exam_format.dart';
import '../models/question.dart';

/// Renders a mock paper as an exam-style A4 PDF.
///
/// It is clearly titled as a RepeatX practice paper (never as an official
/// university paper), and AI-drafted questions carry a † with a footnote.
Future<Uint8List> buildPaperPdf({
  required String subject,
  required GeneratedPaper paper,
  required Map<String, DraftQuestion> drafts,
  bool includeEvidence = true,
}) async {
  pw.Font regular, bold, italic;
  try {
    // Noto covers ≤, ×, Greek letters and curly quotes that Times cannot.
    regular = await PdfGoogleFonts.notoSerifRegular();
    bold = await PdfGoogleFonts.notoSerifBold();
    italic = await PdfGoogleFonts.notoSerifItalic();
  } catch (_) {
    regular = pw.Font.times();
    bold = pw.Font.timesBold();
    italic = pw.Font.timesItalic();
  }
  final theme = pw.ThemeData.withFont(base: regular, bold: bold, italic: italic);
  final f = paper.format;
  final hasDrafts = paper.alternatives.any((a) => a.needsDraft);
  final duration = f.durationMinutes % 60 == 0
      ? '${f.durationMinutes ~/ 60} hour${f.durationMinutes == 60 ? '' : 's'}'
      : '${f.durationMinutes} minutes';

  final doc = pw.Document(title: '$subject — ${f.name} mock paper', author: 'RepeatX');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(56, 48, 56, 48),
    theme: theme,
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(
        hasDrafts
            ? 'Practice paper made with RepeatX · † AI-drafted in the style of past papers'
            : 'Practice paper made with RepeatX from past papers',
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
      pw.Text('${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
    ]),
    build: (ctx) => [
      pw.Center(child: pw.Text(subject, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold))),
      pw.SizedBox(height: 3),
      pw.Center(child: pw.Text('${f.name} · Mock paper (set ${paper.seed + 1})', style: const pw.TextStyle(fontSize: 11))),
      pw.SizedBox(height: 10),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Time: $duration', style: const pw.TextStyle(fontSize: 10)),
        pw.Text('Max. Marks: ${f.totalMarks}', style: const pw.TextStyle(fontSize: 10)),
      ]),
      pw.Divider(thickness: 0.8),
      for (final section in paper.sections) ..._section(section, drafts),
      if (includeEvidence) ..._evidence(paper),
    ],
  ));
  return doc.save();
}

List<pw.Widget> _section(GeneratedSection section, Map<String, DraftQuestion> drafts) {
  final r = section.rule;
  final sum = r.choice == ChoiceKind.anyOf
      ? '${r.answer} × ${r.marks} = ${r.attemptableMarks}'
      : '${r.printed} × ${r.marks} = ${r.attemptableMarks}';
  return [
    pw.SizedBox(height: 10),
    pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(r.name.toUpperCase(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      pw.Text('($sum)', style: const pw.TextStyle(fontSize: 10)),
    ]),
    pw.Text(r.instruction, style: pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic)),
    pw.SizedBox(height: 6),
    for (final slot in section.slots) _slot(slot, drafts),
  ];
}

pw.Widget _slot(PaperSlot slot, Map<String, DraftQuestion> drafts) {
  final rows = <pw.Widget>[];
  for (final (i, a) in slot.alternatives.indexed) {
    if (i > 0) {
      rows.add(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Center(child: pw.Text('OR', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))),
      ));
    }
    final parts = printedParts(a, slot.number, drafts);
    final label = '${i == 0 ? 'Q${slot.number}.' : ''}${a.letter == null ? '' : ' (${a.letter})'}';
    rows.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(width: 46, child: pw.Text(label, style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold))),
      pw.Expanded(
        child: parts.isEmpty
            ? pw.Text('[No past question fits this slot yet — draft one in the app.]',
                style: pw.TextStyle(fontSize: 10.5, fontStyle: pw.FontStyle.italic, color: PdfColors.grey700))
            : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                for (final p in parts)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 3),
                    child: pw.Text(
                      '${p.label == null ? '' : '(${p.label}) '}${p.text}${p.isDraft ? ' †' : ''}'
                      '${parts.length > 1 ? '  [${p.marks}]' : ''}',
                      style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 1.5),
                    ),
                  ),
              ]),
      ),
      pw.SizedBox(width: 30, child: pw.Text('[${a.marks}]', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 10))),
    ]));
  }
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 9),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: rows),
  );
}

/// A last page saying where each question came from, so the student can judge it.
List<pw.Widget> _evidence(GeneratedPaper paper) {
  final lines = <String>[];
  for (final s in paper.sections) {
    for (final slot in s.slots) {
      for (final a in slot.alternatives) {
        final id = 'Q${a.id(slot.number)}';
        if (a.needsDraft) {
          lines.add('$id — AI draft (no past question fitted)');
          continue;
        }
        String of(QuestionCluster c) => '${c.paperCount <= 1 ? 'once' : '${c.paperCount}×'}: ${c.chips.join(', ')}';
        lines.add(a.isSplit ? '$id — (i) ${of(a.cluster!)}; (ii) ${of(a.second!)}' : '$id — ${of(a.cluster!)}');
      }
    }
  }
  return [
    pw.NewPage(),
    pw.Text('Where these questions come from', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
    pw.SizedBox(height: 4),
    pw.Text('How many past papers asked each one, and which.',
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
    pw.SizedBox(height: 8),
    for (final l in lines) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 2), child: pw.Text(l, style: const pw.TextStyle(fontSize: 9.5))),
  ];
}
