import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../ai/gemini_client.dart';
import '../ai/prompts.dart';
import '../engine/mock_paper.dart';
import '../engine/paper_generator.dart';
import '../main.dart';
import '../models/exam_format.dart';
import '../models/question.dart';
import '../models/subject.dart';
import '../models/syllabus.dart';
import '../services/paper_pdf.dart';
import '../theme.dart';
import '../ui/components.dart';
import '../widgets/evidence.dart';
import 'question_detail_screen.dart';

/// A mock paper in the college format, built from the strongest past questions.
/// "New set" draws another evidence-based paper; gaps can be drafted by Gemini
/// (labelled as AI drafts); the result exports as a PDF.
class MockPaperScreen extends StatefulWidget {
  const MockPaperScreen({
    super.key,
    required this.subject,
    required this.questions,
    required this.format,
    this.syllabus,
  });
  final Subject subject;
  final List<Question> questions;
  final ExamFormat format;
  final Syllabus? syllabus;

  @override
  State<MockPaperScreen> createState() => _MockPaperScreenState();
}

class _MockPaperScreenState extends State<MockPaperScreen> {
  late ExamFormat _format = widget.format;
  late final List<QuestionCluster> _clusters = clusterByKey(widget.questions);
  final _year = DateTime.now().year;
  int _seed = 0;
  late GeneratedPaper _paper;

  /// Drafts per format+seed, so flipping back keeps them.
  final Map<String, Map<String, DraftQuestion>> _draftsBySet = {};
  bool _showSources = true;
  bool _drafting = false;
  bool _exporting = false;
  String? _note;

  Map<String, DraftQuestion> get _drafts => _draftsBySet.putIfAbsent('${_format.id}#$_seed', () => {});

  @override
  void initState() {
    super.initState();
    _build();
  }

  void _build() {
    _paper = PaperGenerator(currentYear: _year).generate(clusters: _clusters, format: _format, seed: _seed);
    _note = null;
  }

  int get _gapsLeft => [
        for (final s in _paper.sections)
          for (final slot in s.slots)
            for (final a in slot.alternatives)
              if (a.needsDraft && !_drafts.containsKey(a.id(slot.number))) a
      ].length;

  Future<void> _draftGaps() async {
    final services = ServicesScope.of(context);
    final key = await services.keys.readKey();
    if (key == null || key.isEmpty) {
      setState(() => _note = 'Drafting new questions needs Gemini — add a free key in Settings. Everything else works without it.');
      return;
    }
    final model = await services.keys.readModel();
    final gaps = draftRequests(_paper, syllabus: widget.syllabus, questions: widget.questions)
        .where((g) => !_drafts.containsKey(g.id))
        .toList();
    if (gaps.isEmpty) return;
    setState(() {
      _drafting = true;
      _note = null;
    });
    try {
      final already = [
        for (final s in _paper.sections)
          for (final slot in s.slots)
            for (final a in slot.alternatives)
              for (final p in printedParts(a, slot.number, _drafts)) p.text,
      ];
      final json = await GeminiClient(apiKey: key, model: model ?? GeminiClient.defaultModel).generateJson(
        prompt: draftQuestionsPrompt(
          subject: widget.subject.name,
          gaps: gaps,
          examplesByUnit: styleExamples(_clusters, gaps.map((g) => g.unit), _year),
          alreadyInPaper: already,
        ),
        schema: draftQuestionsSchema,
      );
      final got = parseDrafts(json, gaps.map((g) => g.id));
      if (!mounted) return;
      setState(() {
        _drafts.addAll(got);
        _note = got.length == gaps.length
            ? 'Drafted ${got.length} question${got.length == 1 ? '' : 's'} — marked AI draft.'
            : 'Drafted ${got.length} of ${gaps.length}. Try again for the rest.';
      });
    } on GeminiException catch (e) {
      if (mounted) setState(() => _note = e.message);
    } catch (_) {
      if (mounted) setState(() => _note = 'Couldn’t reach Gemini. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _drafting = false);
    }
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final bytes = await buildPaperPdf(subject: widget.subject.name, paper: _paper, drafts: _drafts);
      final name = '${widget.subject.name} ${_format.name} mock ${_seed + 1}'
          .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
          .replaceAll(' ', '_');
      await Printing.sharePdf(bytes: bytes, filename: '$name.pdf');
    } catch (_) {
      if (mounted) setState(() => _note = 'Couldn’t make the PDF. Try again.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _open(QuestionCluster c) => pushPage(context, QuestionDetailScreen(cluster: c, subjectId: widget.subject.id));

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final gaps = _gapsLeft;
    return LargeTitlePage(
      title: _format.name == 'End Semester' ? 'End Sem mock' : '${_format.name} mock',
      trailing: _exporting
          ? const Padding(padding: EdgeInsets.all(8), child: CupertinoActivityIndicator())
          : BarButton(icon: CupertinoIcons.share, tooltip: 'Export PDF', onTap: _export),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Segmented<String>(
                value: _format.id,
                items: {for (final f in ExamFormat.presets) f.id: f.name == 'End Semester' ? 'End Sem' : f.name},
                onChanged: (id) => setState(() {
                  _format = ExamFormat.presets.firstWhere((f) => f.id == id);
                  _seed = 0;
                  _build();
                }),
              ),
              const SizedBox(height: 12),
              Row(children: [
                SoftButton(
                  label: 'New set',
                  icon: CupertinoIcons.shuffle,
                  onTap: () => setState(() {
                    _seed++;
                    _build();
                  }),
                ),
                const SizedBox(width: 8),
                if (gaps > 0)
                  Expanded(
                    child: SoftButton(
                      label: _drafting ? 'Drafting…' : 'Draft $gaps gap${gaps == 1 ? '' : 's'}',
                      icon: CupertinoIcons.sparkles,
                      busy: _drafting,
                      expand: true,
                      onTap: _draftGaps,
                    ),
                  ),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                Text('Set ${_seed + 1}', style: TextStyle(fontSize: 13, color: rx.fg3)),
                const Spacer(),
                Text('Show sources', style: TextStyle(fontSize: 14, color: rx.fg2)),
                const SizedBox(width: 6),
                CupertinoSwitch(
                  value: _showSources,
                  activeTrackColor: rx.ok,
                  onChanged: (v) {
                    Haptics.tap();
                    setState(() => _showSources = v);
                  },
                ),
              ]),
              AnimatedSize(
                duration: Motion.medium,
                curve: Motion.curve,
                child: _note == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: NoteBanner(text: _note!)),
              ),
              if (widget.questions.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: NoteBanner(text: 'Add past papers first — the mock paper is built from them.'),
                ),
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: Motion.slow,
                switchInCurve: Motion.curve,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(a), child: child),
                ),
                child: _PaperSheet(
                  key: ValueKey('${_format.id}#$_seed#${_drafts.length}'),
                  subject: widget.subject.name,
                  paper: _paper,
                  drafts: _drafts,
                  showSources: _showSources,
                  onOpen: _open,
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

class _PaperSheet extends StatelessWidget {
  const _PaperSheet({
    super.key,
    required this.subject,
    required this.paper,
    required this.drafts,
    required this.showSources,
    required this.onOpen,
  });
  final String subject;
  final GeneratedPaper paper;
  final Map<String, DraftQuestion> drafts;
  final bool showSources;
  final ValueChanged<QuestionCluster> onOpen;

  static const _ink = Color(0xFF1B1815);
  static const _soft = Color(0xFF6A635B);

  @override
  Widget build(BuildContext context) {
    final f = paper.format;
    final time = f.durationMinutes % 60 == 0 ? '${f.durationMinutes ~/ 60} h' : '${f.durationMinutes} min';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 22),
      decoration: BoxDecoration(color: const Color(0xFFF4EFE4), borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(child: Text(subject, textAlign: TextAlign.center, style: RX.serif(18, color: _ink))),
        const SizedBox(height: 2),
        Center(child: Text('${f.name} · Mock paper', style: const TextStyle(fontSize: 12, color: _soft))),
        const SizedBox(height: 10),
        Row(children: [
          Text('Time: $time', style: const TextStyle(fontSize: 12, color: _ink)),
          const Spacer(),
          Text('Max. Marks: ${f.totalMarks}', style: const TextStyle(fontSize: 12, color: _ink)),
        ]),
        const Divider(color: Color(0xFFCFC6B6), height: 18),
        for (final s in paper.sections) ...[
          const SizedBox(height: 6),
          Text(s.rule.name.toUpperCase(),
              style: const TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: _ink)),
          Text(s.rule.instruction, style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: _soft)),
          const SizedBox(height: 8),
          for (final slot in s.slots) _slot(slot),
        ],
      ]),
    );
  }

  Widget _slot(PaperSlot slot) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, a) in slot.alternatives.indexed) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Center(
                    child: Text('OR', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _soft))),
              ),
            _alternative(slot.number, a, first: i == 0),
          ],
        ]),
      );

  Widget _alternative(int number, PaperAlternative a, {required bool first}) {
    final parts = printedParts(a, number, drafts);
    final label = '${first ? 'Q$number' : ''}${a.letter == null ? '' : ' (${a.letter})'}';
    return InkWell(
      onTap: a.cluster == null ? null : () => onOpen(a.cluster!),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 44,
          child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (parts.isEmpty)
              const Text('No past question fits this slot yet.',
                  style: TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic, color: _soft))
            else
              for (final p in parts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '${p.label == null ? '' : '(${p.label}) '}${p.text}${parts.length > 1 ? '  [${p.marks}]' : ''}',
                    style: RX.serif(14.5, weight: 400, color: _ink),
                  ),
                ),
            if (parts.any((p) => p.isDraft))
              const _Pill('AI draft · not from a past paper', color: Color(0xFF7A3B1E)),
            if (showSources && !a.needsDraft) ...[
              const SizedBox(height: 3),
              _sources(a.cluster!, a.isSplit ? 'i: ' : ''),
              if (a.isSplit) _sources(a.second!, 'ii: '),
            ],
          ]),
        ),
        Text('[${a.marks}]', style: const TextStyle(fontSize: 12, color: _ink)),
      ]),
    );
  }

  Widget _sources(QuestionCluster c, String prefix) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: RX.heat(c.paperCount), shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$prefix${timesLabel(c.paperCount)} · ${c.chips.take(4).join(' · ')}',
              style: const TextStyle(fontSize: 11.5, color: _soft),
            ),
          ),
        ]),
      );
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(border: Border.all(color: color), borderRadius: BorderRadius.circular(5)),
        child: Text(text, style: TextStyle(fontSize: 11, color: color)),
      );
}
