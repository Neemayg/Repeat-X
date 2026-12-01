import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import '../models/question.dart';
import '../models/subject.dart';
import '../theme.dart';
import '../ui/components.dart';
import 'settings_screen.dart';
import 'subject_home_screen.dart';

class _Summary {
  const _Summary(this.subject, this.papers, this.questions, this.repeats, this.unitCounts, this.unitHeat);
  final Subject subject;
  final int papers;
  final int questions;
  final int repeats;
  final List<int> unitCounts; // Units 1–5
  final List<int> unitHeat;
}

class SubjectsScreen extends StatefulWidget {
  const SubjectsScreen({super.key});
  @override
  State<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends State<SubjectsScreen> {
  List<_Summary>? _items;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items == null) _load();
  }

  Future<void> _load() async {
    final db = ServicesScope.of(context).db;
    final out = <_Summary>[];
    for (final s in await db.subjects()) {
      final qs = await db.questions(s.id);
      final papers = await db.papers(s.id);
      final clusters = clusterByKey(qs);
      final counts = List.filled(5, 0);
      final heat = List.filled(5, 0);
      for (final c in clusters) {
        final u = c.unit;
        if (u == null || u < 1 || u > 5) continue;
        counts[u - 1]++;
        if (c.paperCount > heat[u - 1]) heat[u - 1] = c.paperCount;
      }
      out.add(_Summary(s, papers.length, clusters.length, clusters.where((c) => c.paperCount > 1).length, counts, heat));
    }
    if (mounted) setState(() => _items = out);
  }

  Future<void> _add() async {
    final name = await showSheet<String>(context, builder: (_) => const _NameSheet(title: 'New subject', action: 'Add subject'));
    if (name == null || name.trim().isEmpty || !mounted) return;
    final subject = Subject(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name.trim(), createdAt: DateTime.now());
    await ServicesScope.of(context).db.upsertSubject(subject);
    Haptics.success();
    await _load();
  }

  Future<void> _actions(_Summary s) async {
    final db = ServicesScope.of(context).db;
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(s.subject.name),
        actions: [
          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, 'rename'), child: const Text('Rename')),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('Delete subject'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'rename') {
      final name = await showSheet<String>(
        context,
        builder: (_) => _NameSheet(title: 'Rename subject', action: 'Save', initial: s.subject.name),
      );
      if (name == null || name.trim().isEmpty) return;
      await db.upsertSubject(Subject(
        id: s.subject.id,
        name: name.trim(),
        codes: s.subject.codes,
        semester: s.subject.semester,
        createdAt: s.subject.createdAt,
      ));
    } else {
      final sure = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text('Delete ${s.subject.name}?'),
          content: const Text('Its papers, questions and notes on this phone will be removed.'),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
          ],
        ),
      );
      if (sure != true) return;
      await db.deleteSubject(s.subject.id);
    }
    await _load();
  }

  Future<void> _open(_Summary s) async {
    await pushPage(context, SubjectHomeScreen(subject: s.subject));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return LargeTitlePage(
      title: 'Subjects',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        BarButton(icon: CupertinoIcons.gear, tooltip: 'Settings', onTap: () => pushPage(context, const SettingsScreen())),
        BarButton(icon: CupertinoIcons.add, tooltip: 'New subject', onTap: _add),
      ]),
      slivers: [
        if (items == null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList.separated(
              itemCount: 3,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, __) => const Skeleton(height: 118),
            ),
          )
        else if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: EmptyState(
                icon: CupertinoIcons.book,
                title: 'Start with one subject',
                body: 'Add a subject, then its syllabus, past MST and End Sem papers, IMP lists and notes.',
                action: 'Add a subject',
                onAction: _add,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) => _SubjectCard(
                item: items[i],
                onTap: () => _open(items[i]),
                onLongPress: () => _actions(items[i]),
              ).enter(i),
            ),
          ),
      ],
    );
  }
}

class _SubjectCard extends StatelessWidget {
  const _SubjectCard({required this.item, required this.onTap, required this.onLongPress});
  final _Summary item;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final maxCount = item.unitCounts.fold(1, (a, b) => a > b ? a : b);
    return RXCard(
      onTap: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: rx.raised, shape: RX.shape(r: 13)),
            child: Text(item.subject.initials, style: RX.serif(17, weight: 600, color: rx.tint)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Hero(
                tag: 'subject-${item.subject.id}',
                child: Material(
                  type: MaterialType.transparency,
                  child: Text(item.subject.name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: RX.serif(19.5, weight: 540, color: rx.fg)),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.questions == 0
                    ? 'No material yet'
                    : '${item.papers} papers · ${item.questions} questions · ${item.repeats} repeat',
                style: TextStyle(fontSize: 13, color: rx.fg2),
              ),
            ]),
          ),
          Icon(CupertinoIcons.chevron_right, size: 17, color: rx.fg3),
        ]),
        if (item.questions > 0) ...[
          const SizedBox(height: 14),
          Row(children: [
            for (var u = 0; u < 5; u++) ...[
              if (u > 0) const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    height: 26,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: item.unitCounts[u] / maxCount),
                        duration: const Duration(milliseconds: 700),
                        curve: Motion.curve,
                        builder: (_, f, __) => Container(
                          height: 4 + 22 * f,
                          decoration: BoxDecoration(
                            color: item.unitCounts[u] == 0 ? rx.raised : RX.heat(item.unitHeat[u]),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text('U${u + 1}', style: TextStyle(fontSize: 11, color: rx.fg3)),
                ]),
              ),
            ],
          ]),
        ],
      ]),
    );
  }
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.title, required this.action, this.initial});
  final String title;
  final String action;
  final String? initial;
  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    if (_c.text.trim().isEmpty) return;
    Navigator.of(context).pop(_c.text);
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    const suggestions = ['Computer Networks', 'Compiler Design', 'Operating Systems', 'DBMS'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.title, style: RX.serif(26, weight: 560, color: rx.fg)),
        const SizedBox(height: 16),
        TextField(
          controller: _c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          style: TextStyle(fontSize: 17, color: rx.fg),
          decoration: const InputDecoration(hintText: 'e.g. Computer Architecture & Organization'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _done(),
        ),
        if (widget.initial == null) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in suggestions)
              FilterPill(label: s, selected: false, onTap: () => setState(() => _c.text = s)),
          ]),
        ],
        const SizedBox(height: 20),
        PrimaryButton(label: widget.action, onTap: _c.text.trim().isEmpty ? null : _done),
      ]),
    );
  }
}
