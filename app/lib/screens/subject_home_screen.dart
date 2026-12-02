import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ai/gemini_client.dart';
import '../data/database.dart';
import '../main.dart';
import '../models/exam_format.dart';
import '../models/paper.dart';
import '../models/question.dart';
import '../models/subject.dart';
import '../models/syllabus.dart';
import '../services/grouping_service.dart';
import '../theme.dart';
import '../ui/components.dart';
import '../widgets/evidence.dart';
import 'add_material_screen.dart';
import 'mock_paper_screen.dart';
import 'question_detail_screen.dart';
import 'questions_screen.dart';
import 'unit_screen.dart';

enum _Tab { overview, questions, mock, files }

class SubjectHomeScreen extends StatefulWidget {
  const SubjectHomeScreen({super.key, required this.subject});
  final Subject subject;

  @override
  State<SubjectHomeScreen> createState() => _SubjectHomeScreenState();
}

class _SubjectHomeScreenState extends State<SubjectHomeScreen> {
  _Tab _tab = _Tab.overview;
  Syllabus? _syllabus;
  List<Paper> _papers = const [];
  List<Question> _questions = const [];
  List<SourceFile> _files = const [];
  bool _loaded = false;
  bool _hasKey = false;
  bool _grouping = false;
  String? _groupingNote;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  Future<void> _load() async {
    final services = ServicesScope.of(context);
    final db = services.db;
    final syllabus = await db.syllabus(widget.subject.id);
    final papers = await db.papers(widget.subject.id);
    var questions = await db.questions(widget.subject.id);
    // New questions get the free offline grouping straight away.
    if (questions.any((q) => q.groupKey == null)) {
      await GroupingService(db).run(widget.subject.id);
      questions = await db.questions(widget.subject.id);
    }
    final hasKey = await services.keys.hasKey();
    final files = await db.sourceFiles(widget.subject.id);
    if (!mounted) return;
    setState(() {
      _files = files;
      _syllabus = syllabus;
      _papers = papers;
      _questions = questions;
      _hasKey = hasKey;
      _loaded = true;
    });
  }

  Future<void> _findRepeatsWithGemini() async {
    final services = ServicesScope.of(context);
    final key = await services.keys.readKey();
    if (key == null || key.isEmpty) return;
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
    Haptics.success();
    setState(() {
      _grouping = false;
      _groupingNote = result.note ??
          '${result.repeatedQuestions} questions repeat across sources${result.usedModel ? ' (checked by Gemini)' : ''}.';
    });
    await _load();
  }

  Future<void> _deleteFile(SourceFile f) async {
    await ServicesScope.of(context).db.deleteSource(widget.subject.id, f);
    Haptics.soft();
    await _load();
  }

  Future<void> _addMaterial() async {
    await pushPage(context, AddMaterialScreen(subject: widget.subject), fullscreen: true);
    await _load();
  }

  void _openUnit(int unit) => pushPage(
        context,
        UnitScreen(
          unit: unit,
          questions: _questions,
          subjectId: widget.subject.id,
          syllabusUnit: _syllabus?.units.where((u) => u.number == unit).firstOrNull,
        ),
      );

  void _openMock(ExamFormat f) => pushPage(
        context,
        MockPaperScreen(subject: widget.subject, questions: _questions, format: f, syllabus: _syllabus),
      );

  @override
  Widget build(BuildContext context) {
    return LargeTitlePage(
      title: widget.subject.name,
      titleHero: 'subject-${widget.subject.id}',
      previousTitle: 'Subjects',
      trailing: BarButton(icon: CupertinoIcons.doc_on_doc, tooltip: 'Add material', onTap: _addMaterial),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _SegmentHeader(
            child: Segmented<_Tab>(
              value: _tab,
              items: const {_Tab.overview: 'Overview', _Tab.questions: 'Questions', _Tab.mock: 'Mock', _Tab.files: 'Files'},
              onChanged: (t) => setState(() => _tab = t),
            ),
            color: context.rx.bg,
          ),
        ),
        SliverToBoxAdapter(
          child: !_loaded
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(children: [Skeleton(height: 86), SizedBox(height: 12), Skeleton(height: 220)]),
                )
              : AnimatedSwitcher(
                  duration: Motion.medium,
                  switchInCurve: Motion.curve,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  child: KeyedSubtree(key: ValueKey(_tab), child: _body()),
                ),
        ),
      ],
    );
  }

  Widget _body() => switch (_tab) {
        _Tab.overview => _Overview(
            syllabus: _syllabus,
            questions: _questions,
            paperCount: _papers.length,
            subjectId: widget.subject.id,
            hasKey: _hasKey,
            grouping: _grouping,
            groupingNote: _groupingNote,
            onAdd: _addMaterial,
            onUnit: _openUnit,
            onSeeAll: () => setState(() => _tab = _Tab.questions),
            onFindRepeats: _findRepeatsWithGemini,
          ),
        _Tab.questions => _questions.isEmpty
            ? EmptyState(
                icon: CupertinoIcons.list_bullet,
                title: 'No questions yet',
                body: 'Add past papers or IMP lists and every question shows up here, most asked first.',
                action: 'Add material',
                onAction: _addMaterial,
              )
            : Padding(
                padding: const EdgeInsets.only(top: 6),
                child: QuestionList(questions: _questions, subjectId: widget.subject.id),
              ),
        _Tab.mock => _Mock(hasQuestions: _questions.isNotEmpty, onOpen: _openMock, onAdd: _addMaterial),
        _Tab.files => _Files(
            files: _files,
            papers: _papers,
            syllabus: _syllabus,
            onAdd: _addMaterial,
            onDelete: _deleteFile,
          ),
      };
}

/// Pinned, translucent strip holding the segmented control.
class _SegmentHeader extends SliverPersistentHeaderDelegate {
  _SegmentHeader({required this.child, required this.color});
  final Widget child;
  final Color color;
  @override
  double get minExtent => 54;
  @override
  double get maxExtent => 54;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        color: color.withValues(alpha: 0.94),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: child,
      );
  @override
  bool shouldRebuild(_SegmentHeader old) => old.child != child || old.color != color;
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.syllabus,
    required this.questions,
    required this.paperCount,
    required this.subjectId,
    required this.hasKey,
    required this.grouping,
    required this.groupingNote,
    required this.onAdd,
    required this.onUnit,
    required this.onSeeAll,
    required this.onFindRepeats,
  });
  final Syllabus? syllabus;
  final List<Question> questions;
  final int paperCount;
  final String subjectId;
  final bool hasKey;
  final bool grouping;
  final String? groupingNote;
  final VoidCallback onAdd;
  final ValueChanged<int> onUnit;
  final VoidCallback onSeeAll;
  final VoidCallback onFindRepeats;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    if (questions.isEmpty) {
      return EmptyState(
        icon: CupertinoIcons.doc_text_search,
        title: syllabus == null ? 'Add your material' : 'Now add past papers',
        body: syllabus == null
            ? 'Start with the syllabus, then past MST and End Sem papers, IMP lists and notes. Photos are fine.'
            : 'The syllabus is in. Add past papers and IMP lists to see what repeats.',
        action: 'Add material',
        onAction: onAdd,
      );
    }
    final year = DateTime.now().year;
    final clusters = clusterByKey(questions)..sort((a, b) => b.score(year).compareTo(a.score(year)));
    final repeats = clusters.where((c) => c.paperCount > 1).length;
    final top = clusters.take(5).toList();
    final unitNumbers = syllabus?.units.map((u) => u.number).toList() ?? [1, 2, 3, 4, 5];
    final noUnit = questions.where((q) => q.unit == null).length;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          StatTile(value: paperCount, label: 'papers'),
          const SizedBox(width: 10),
          StatTile(value: clusters.length, label: 'questions'),
          const SizedBox(width: 10),
          StatTile(value: repeats, label: 'repeat', color: RX.heat(repeats > 0 ? 4 : 1)),
        ]).enter(0),
      ),
      SectionLabel(
        'Most repeated',
        trailing: Pressable(
          onTap: onSeeAll,
          child: Text('See all', style: TextStyle(fontSize: 14.5, color: rx.tint, fontWeight: FontWeight.w600)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: RXCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, c) in top.indexed) ...[
              if (i > 0) Padding(padding: const EdgeInsets.only(left: 32), child: Divider(color: rx.separator)),
              ClusterRow(cluster: c, onTap: () => pushPage(context, QuestionDetailScreen(cluster: c, subjectId: subjectId))),
            ],
          ]),
        ).enter(1),
      ),
      const SectionLabel('Units'),
      for (final (i, n) in unitNumbers.indexed)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: _UnitCard(
            number: n,
            title: syllabus?.units.where((u) => u.number == n).firstOrNull?.title ?? 'Unit $n',
            questions: questions.where((q) => q.unit == n).toList(),
            onTap: () => onUnit(n),
          ).enter(2 + i),
        ),
      if (noUnit > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: NoteBanner(
            icon: CupertinoIcons.exclamationmark_circle,
            color: rx.warn,
            text: '$noUnit question${noUnit == 1 ? ' has' : 's have'} no unit yet. Adding the syllabus helps sort them.',
          ),
        ),
      if (hasKey)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SoftButton(
              label: grouping ? 'Checking repeats…' : 'Check repeats with Gemini',
              icon: CupertinoIcons.sparkles,
              busy: grouping,
              onTap: onFindRepeats,
            ),
            if (groupingNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(groupingNote!, style: TextStyle(fontSize: 13, color: rx.fg2)),
              ),
          ]),
        ),
    ]);
  }
}

class _UnitCard extends StatelessWidget {
  const _UnitCard({required this.number, required this.title, required this.questions, required this.onTap});
  final int number;
  final String title;
  final List<Question> questions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final clusters = clusterByKey(questions);
    final hottest = clusters.isEmpty ? 0 : clusters.map((c) => c.paperCount).reduce((a, b) => a > b ? a : b);
    int count(bool Function(int) f) => clusters.where((c) => f(c.typicalMarks)).length;
    final short = count((m) => m > 0 && m <= 2), mid = count((m) => m > 2 && m < 10), long = count((m) => m >= 10);
    final total = (short + mid + long).clamp(1, 1 << 30);
    return RXCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Row(children: [
        HeatRail(hottest, height: 48),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('$number', style: RX.serif(17, weight: 600, color: rx.fg3)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: rx.fg)),
              ),
              Text('${clusters.length}', style: TextStyle(fontSize: 14, color: rx.fg2)),
            ]),
            const SizedBox(height: 9),
            if (clusters.isEmpty)
              Text('No questions yet', style: TextStyle(fontSize: 12.5, color: rx.fg3))
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Row(children: [
                    if (short > 0) Expanded(flex: short * 1000 ~/ total, child: Container(color: rx.fg3.withValues(alpha: 0.55))),
                    if (mid > 0) Expanded(flex: mid * 1000 ~/ total, child: Container(color: RX.heat(3))),
                    if (long > 0) Expanded(flex: long * 1000 ~/ total, child: Container(color: RX.heat(5))),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              Text('$short × 2m · $mid × 5m · $long long', style: TextStyle(fontSize: 12, color: rx.fg3)),
            ],
          ]),
        ),
        const SizedBox(width: 6),
        Icon(CupertinoIcons.chevron_right, size: 16, color: rx.fg3),
      ]),
    );
  }
}

class _Mock extends StatelessWidget {
  const _Mock({required this.hasQuestions, required this.onOpen, required this.onAdd});
  final bool hasQuestions;
  final ValueChanged<ExamFormat> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    if (!hasQuestions) {
      return EmptyState(
        icon: CupertinoIcons.doc_richtext,
        title: 'Mock papers need past papers',
        body: 'Add a few past papers and RepeatX builds MST and End Sem papers from what repeats most.',
        action: 'Add material',
        onAction: onAdd,
      );
    }
    const blurbs = {
      'mst1': 'Units 1–2 · 5 × 2 + any 4 of 5 × 5',
      'mst2': 'Units 3–4 · 5 × 2 + any 4 of 5 × 5',
      'endsem': 'All units · 10 × 2 + five 16-markers with (a) OR (b)',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, f) in ExamFormat.presets.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RXCard(
              onTap: () => onOpen(f),
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 52,
                  height: 64,
                  decoration: ShapeDecoration(
                    color: rx.paper,
                    shape: RX.shape(r: 7),
                    shadows: const [BoxShadow(color: Color(0x22000000), blurRadius: 8, offset: Offset(0, 3))],
                  ),
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final w in const [0.9, 0.6, 0.8, 0.5, 0.75])
                      FractionallySizedBox(
                        widthFactor: w,
                        child: Container(
                          height: 3,
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(color: rx.paperLine, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, style: RX.serif(21, weight: 560, color: rx.fg)),
                    const SizedBox(height: 4),
                    Text(blurbs[f.id] ?? '', style: TextStyle(fontSize: 13, height: 1.35, color: rx.fg2)),
                    const SizedBox(height: 6),
                    Text(
                      '${f.totalMarks} marks · ${f.durationMinutes % 60 == 0 ? '${f.durationMinutes ~/ 60} hours' : '${f.durationMinutes} min'}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: rx.tint),
                    ),
                  ]),
                ),
                Icon(CupertinoIcons.chevron_right, size: 16, color: rx.fg3),
              ]),
            ).enter(i),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Built from the questions your papers repeat most. Every question shows where it came from.',
            style: TextStyle(fontSize: 13, height: 1.4, color: rx.fg3),
          ),
        ),
      ]),
    );
  }
}

class _Files extends StatelessWidget {
  const _Files({required this.files, required this.papers, required this.syllabus, required this.onAdd, required this.onDelete});
  final List<SourceFile> files;
  final List<Paper> papers;
  final Syllabus? syllabus;
  final VoidCallback onAdd;
  final ValueChanged<SourceFile> onDelete;

  static const _groups = [
    ('syllabus', 'Syllabus', CupertinoIcons.list_number),
    ('paper', 'Past papers', CupertinoIcons.doc_text),
    ('teacherImp', 'IMP lists', CupertinoIcons.star),
    ('questionBank', 'Question banks', CupertinoIcons.square_list),
    ('notes', 'Notes', CupertinoIcons.book),
    ('other', 'Notes', CupertinoIcons.book),
  ];

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    if (files.isEmpty && papers.isEmpty && syllabus == null) {
      return EmptyState(
        icon: CupertinoIcons.folder,
        title: 'No files yet',
        body: 'Everything you add is saved on this phone and listed here.',
        action: 'Add material',
        onAction: onAdd,
      );
    }
    final kinds = <String>[];
    for (final g in _groups) {
      if (!kinds.contains(g.$2)) kinds.add(g.$2);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final label in kinds) ...[
        if (files.any((f) => _groups.any((g) => g.$1 == f.kind && g.$2 == label))) ...[
          SectionLabel('$label · ${files.where((f) => _groups.any((g) => g.$1 == f.kind && g.$2 == label)).length}'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: RXCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final (i, f) in files.where((f) => _groups.any((g) => g.$1 == f.kind && g.$2 == label)).indexed) ...[
                  if (i > 0) Padding(padding: const EdgeInsets.only(left: 50), child: Divider(color: rx.separator)),
                  Dismissible(
                    key: ValueKey(f.id),
                    direction: DismissDirection.endToStart,
                    confirmDismiss: (_) => showCupertinoDialog<bool>(
                      context: context,
                      builder: (ctx) => CupertinoAlertDialog(
                        title: Text('Remove ${f.name}?'),
                        content: const Text('Everything taken from this file will be removed too.'),
                        actions: [
                          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
                        ],
                      ),
                    ),
                    onDismissed: (_) => onDelete(f),
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 22),
                      color: rx.danger,
                      child: const Icon(CupertinoIcons.trash, color: Colors.white),
                    ),
                    child: GroupedRow(
                      leading: _groups.firstWhere((g) => g.$1 == f.kind).$3,
                      title: f.name,
                      subtitle: f.summary,
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ],
      if (syllabus != null && !files.any((f) => f.kind == 'syllabus')) ...[
        const SectionLabel('Syllabus'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GroupedList(children: [
            GroupedRow(
              leading: CupertinoIcons.list_number,
              title: '${syllabus!.units.length} units',
              subtitle: syllabus!.units.map((u) => u.title).join(' · '),
            ),
          ]),
        ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: PrimaryButton(label: 'Add material', icon: CupertinoIcons.add, onTap: onAdd),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Text('Saved on this phone. Swipe a file left to remove it and everything taken from it.',
            style: TextStyle(fontSize: 12.5, color: rx.fg3)),
      ),
    ]);
  }
}
