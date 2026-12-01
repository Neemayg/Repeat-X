import 'package:flutter/material.dart';

import '../main.dart';
import '../models/exam_format.dart';
import '../models/paper.dart';
import '../models/question.dart';
import '../models/subject.dart';
import '../models/syllabus.dart';
import '../theme.dart';
import '../ai/gemini_client.dart';
import '../services/grouping_service.dart';
import 'add_material_screen.dart';
import 'mock_paper_screen.dart';
import 'questions_screen.dart';
import 'unit_screen.dart';

/// Subject overview: per-unit evidence once papers are reviewed, the exam
/// formats, and the way in to adding material.
class SubjectHomeScreen extends StatefulWidget {
  const SubjectHomeScreen({super.key, required this.subject});
  final Subject subject;

  @override
  State<SubjectHomeScreen> createState() => _SubjectHomeScreenState();
}

class _SubjectHomeScreenState extends State<SubjectHomeScreen> {
  Syllabus? _syllabus;
  List<Paper> _papers = const [];
  List<Question> _questions = const [];
  bool _loaded = false;
  bool _grouping = false;
  String? _groupingNote;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  Future<void> _load() async {
    final db = ServicesScope.of(context).db;
    final syllabus = await db.syllabus(widget.subject.id);
    final papers = await db.papers(widget.subject.id);
    var questions = await db.questions(widget.subject.id);
    // Newly confirmed questions get the free offline grouping straight away.
    if (questions.any((q) => q.groupKey == null)) {
      await GroupingService(db).run(widget.subject.id);
      questions = await db.questions(widget.subject.id);
    }
    if (!mounted) return;
    setState(() {
      _syllabus = syllabus;
      _papers = papers;
      _questions = questions;
      _loaded = true;
    });
  }

  Future<void> _findRepeatsWithGemini() async {
    final services = ServicesScope.of(context);
    final key = await services.keys.readKey();
    if (key == null || key.isEmpty) {
      setState(() => _groupingNote = 'Add your Gemini key (key icon on Subjects) to use Gemini.');
      return;
    }
    final model = await services.keys.readModel();
    setState(() {
      _grouping = true;
      _groupingNote = null;
    });
    final result = await GroupingService(services.db).run(
      widget.subject.id,
      gemini: GeminiClient(apiKey: key, model: model ?? GeminiClient.defaultModel),
    );
    if (!mounted) return;
    setState(() {
      _grouping = false;
      _groupingNote = result.note ??
          '${result.repeatedQuestions} questions repeat across sources'
              '${result.usedModel ? ' (grouped by Gemini)' : ''}.';
    });
    await _load();
  }

  void _openMock(ExamFormat format) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MockPaperScreen(
        subject: widget.subject,
        questions: _questions,
        format: format,
        syllabus: _syllabus,
      ),
    ));
  }

  void _openUnit(int unit) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => UnitScreen(
        unit: unit,
        questions: _questions,
        subjectId: widget.subject.id,
        syllabusUnit: _syllabus?.units.where((u) => u.number == unit).firstOrNull,
      ),
    ));
  }

  Future<void> _addMaterial() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AddMaterialScreen(subject: widget.subject),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: RX.paperInk,
            unselectedLabelColor: RX.fg2,
            indicator: BoxDecoration(
              color: RX.paper,
              borderRadius: BorderRadius.all(Radius.circular(9)),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            dividerColor: RX.line,
            tabs: [Tab(text: 'Overview'), Tab(text: 'Questions'), Tab(text: 'Generate'), Tab(text: 'Files')],
          ),
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(children: [
                _Overview(
                  subject: widget.subject,
                  syllabus: _syllabus,
                  questions: _questions,
                  paperCount: _papers.length,
                  onAdd: _addMaterial,
                  onUnit: _openUnit,
                  grouping: _grouping,
                  groupingNote: _groupingNote,
                  onFindRepeats: _findRepeatsWithGemini,
                ),
                _questions.isEmpty
                    ? const Center(child: Text('No questions yet.', style: TextStyle(color: RX.fg3)))
                    : QuestionsScreenBody(questions: _questions, subjectId: widget.subject.id),
                _Formats(onOpen: _openMock, hasQuestions: _questions.isNotEmpty),
                _Files(papers: _papers, hasSyllabus: _syllabus != null, onAdd: _addMaterial),
              ]),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.subject,
    required this.syllabus,
    required this.questions,
    required this.paperCount,
    required this.onAdd,
    required this.onUnit,
    required this.grouping,
    required this.groupingNote,
    required this.onFindRepeats,
  });
  final ValueChanged<int> onUnit;
  final bool grouping;
  final String? groupingNote;
  final VoidCallback onFindRepeats;
  final Subject subject;
  final Syllabus? syllabus;
  final List<Question> questions;
  final int paperCount;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final units = syllabus?.units ?? const <SyllabusUnit>[];
    return ListView(padding: const EdgeInsets.all(22), children: [
      Text(subject.name, style: RX.serif(27)),
      const SizedBox(height: 6),
      Text('$paperCount papers · ${questions.length} questions',
          style: const TextStyle(fontSize: 12.5, color: RX.fg3)),
      const SizedBox(height: 16),
      if (questions.isEmpty)
        _Placeholder(
          title: 'No questions yet',
          body: 'Add the syllabus first, then past papers and IMP lists. Each unit will show '
              'how many questions it produced and the 2 / 5 / 16-mark mix.',
          action: 'Add material',
          onAction: onAdd,
        )
      else ...[
        const Text('UNITS',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: RX.fg3)),
        const SizedBox(height: 10),
        for (final n in units.isEmpty ? [1, 2, 3, 4, 5] : units.map((u) => u.number))
          _UnitRow(
            number: n,
            title: units.where((u) => u.number == n).firstOrNull?.title ?? 'Unit $n',
            questions: questions.where((q) => q.unit == n).toList(),
            onTap: () => onUnit(n),
          ),
        if (questions.any((q) => q.unit == null))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${questions.where((q) => q.unit == null).length} questions have no unit yet',
                style: const TextStyle(fontSize: 12.5, color: RX.warn)),
          ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: grouping ? null : onFindRepeats,
          icon: grouping
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.auto_awesome_outlined, size: 18),
          label: Text(grouping ? 'Finding repeats…' : 'Find repeats with Gemini'),
        ),
        if (groupingNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(groupingNote!, style: const TextStyle(fontSize: 12.5, color: RX.fg2)),
          ),
      ],
    ]);
  }
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({required this.number, required this.title, required this.questions, required this.onTap});
  final VoidCallback onTap;
  final int number;
  final String title;
  final List<Question> questions;

  @override
  Widget build(BuildContext context) {
    final clusters = clusterByKey(questions);
    final hottest = clusters.isEmpty ? 0 : clusters.map((c) => c.paperCount).reduce((a, b) => a > b ? a : b);
    int count(bool Function(int) f) => questions.where((q) => f(q.marks)).length;
    final short = count((m) => m > 0 && m <= 2);
    final mid = count((m) => m > 2 && m < 10);
    final long = count((m) => m >= 10);
    final total = (short + mid + long).clamp(1, 1 << 30);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
      color: RX.surface,
      shape: RoundedRectangleBorder(side: const BorderSide(color: RX.line), borderRadius: BorderRadius.circular(13)),
      child: InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: onTap,
      child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Container(width: 4, height: 46, decoration: BoxDecoration(color: RX.heat(hottest), borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('$number · $title',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
              Text('${questions.length}', style: const TextStyle(fontSize: 12, color: RX.fg2)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Row(children: [
                  Expanded(flex: short * 100 ~/ total + 1, child: Container(color: RX.heat(1))),
                  Expanded(flex: mid * 100 ~/ total + 1, child: Container(color: RX.heat(2))),
                  Expanded(flex: long * 100 ~/ total + 1, child: Container(color: RX.accent)),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            Text('$short short · $mid mid · $long long',
                style: const TextStyle(fontSize: 11.5, color: RX.fg3)),
          ]),
        ),
        const Icon(Icons.chevron_right, color: RX.fg3),
      ]),
    ))));
  }
}

class _Files extends StatelessWidget {
  const _Files({required this.papers, required this.hasSyllabus, required this.onAdd});
  final List<Paper> papers;
  final bool hasSyllabus;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(22), children: [
      FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: const Text('Add material')),
      const SizedBox(height: 18),
      _FileLine(
        icon: hasSyllabus ? Icons.check : Icons.info_outline,
        color: hasSyllabus ? RX.ok : RX.warn,
        title: 'Syllabus',
        detail: hasSyllabus ? 'Units and topics saved' : 'Add it first so questions get units',
      ),
      for (final p in papers)
        _FileLine(
          icon: Icons.description_outlined,
          color: RX.fg2,
          title: p.title,
          detail: '${p.sourceFileName ?? ''} · ${p.questions.length} questions',
        ),
    ]);
  }
}

class _FileLine extends StatelessWidget {
  const _FileLine({required this.icon, required this.color, required this.title, required this.detail});
  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            Text(detail, style: const TextStyle(fontSize: 12, color: RX.fg3)),
          ]),
        ),
      ]),
    );
  }
}

class _Formats extends StatelessWidget {
  const _Formats({required this.onOpen, required this.hasQuestions});
  final ValueChanged<ExamFormat> onOpen;
  final bool hasQuestions;
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        Text('Mock paper', style: RX.serif(24)),
        const SizedBox(height: 4),
        const Text('Built from the questions your papers repeat most, in the real format.',
            style: TextStyle(fontSize: 12.5, color: RX.fg3)),
        const SizedBox(height: 16),
        for (final f in ExamFormat.presets)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
            color: RX.surface,
            shape: RoundedRectangleBorder(side: const BorderSide(color: RX.line), borderRadius: BorderRadius.circular(13)),
            child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: hasQuestions ? () => onOpen(f) : null,
            child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(f.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                if (hasQuestions) const Icon(Icons.chevron_right, color: RX.fg3),
              ]),
              const SizedBox(height: 4),
              Text(
                'Units ${f.units.first}–${f.units.last} · ${f.totalMarks} marks · '
                '${f.durationMinutes % 60 == 0 ? '${f.durationMinutes ~/ 60} h' : '${f.durationMinutes} min'}',
                style: const TextStyle(fontSize: 12.5, color: RX.fg2),
              ),
              const SizedBox(height: 8),
              for (final s in f.sections)
                Text('${s.name} · ${s.printed} × ${s.marks}'
                    '${s.choice == ChoiceKind.anyOf ? ', any ${s.answer}' : ''}'
                    '${s.choice == ChoiceKind.internalOr ? ', (a) or (b)' : ''}'
                    ' = ${s.attemptableMarks}',
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFFC6CCDA))),
            ]),
            ),
            ),
            ),
          ),
        if (!hasQuestions)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Add past papers first — mock papers are built from them.',
                style: TextStyle(fontSize: 12.5, color: RX.fg3)),
          ),
      ],
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.title, required this.body, this.action, this.onAction});
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: RX.surface,
        border: Border.all(color: RX.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: RX.serif(19)),
        const SizedBox(height: 6),
        Text(body, style: const TextStyle(fontSize: 13.5, height: 1.5, color: RX.fg2)),
        if (action != null) ...[
          const SizedBox(height: 14),
          OutlinedButton(onPressed: onAction, child: Text(action!)),
        ],
      ]),
    );
  }
}
