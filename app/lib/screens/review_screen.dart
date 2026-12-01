import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../engine/extraction.dart';
import '../main.dart';
import '../models/paper.dart';
import '../services/ingest_service.dart';
import '../theme.dart';
import '../ui/components.dart';

/// Every read paper is checked once by the student: fix marks, units or
/// wording, drop anything that isn't a question, then confirm. Nothing counts
/// as evidence until it is confirmed.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.outcomes});
  final List<IngestOutcome> outcomes;
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final List<Paper> _papers = [for (final o in widget.outcomes) o.paper!];
  final Set<String> _discarded = {};
  int _index = 0;
  bool _saving = false;

  Paper get _paper => _papers[_index];
  String _k(ExtractedQuestion q) => '${_paper.id}/${q.number}';

  void _update(ExtractedQuestion q, ExtractedQuestion next) => setState(() {
        _papers[_index] = _paper.copyWith(questions: [for (final x in _paper.questions) identical(x, q) ? next : x]);
      });

  Future<void> _pick(ExtractedQuestion q, {required bool unit}) async {
    final values = unit ? const [1, 2, 3, 4, 5] : const [1, 2, 5, 8, 10, 16];
    final v = await showCupertinoModalPopup<int>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(unit ? 'Which unit?' : 'How many marks?'),
        actions: [
          for (final x in values)
            CupertinoActionSheetAction(
              isDefaultAction: x == (unit ? q.unit : q.marks),
              onPressed: () => Navigator.pop(ctx, x),
              child: Text(unit ? 'Unit $x' : '$x marks'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (v != null) _update(q, unit ? q.copyWith(unit: v) : q.copyWith(marks: v));
  }

  Future<void> _edit(ExtractedQuestion q) async {
    final text = await showSheet<String>(context, builder: (_) => _EditSheet(initial: q.text));
    if (text != null && text.trim().isNotEmpty) _update(q, q.copyWith(text: text.trim()));
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    final kept = _paper.copyWith(questions: _paper.questions.where((q) => !_discarded.contains(_k(q))).toList());
    await IngestService.confirmPaper(ServicesScope.of(context).db, kept);
    if (!mounted) return;
    Haptics.success();
    if (_index < _papers.length - 1) {
      setState(() {
        _index++;
        _saving = false;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final issues = validatePaper(_paper);
    final paperIssues = issues
        .where((i) => i.questionNumber == null || !_paper.questions.any((q) => q.number == i.questionNumber))
        .toList();
    final kept = _paper.questions.where((q) => !_discarded.contains(_k(q))).length;

    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        title: Text('Paper ${_index + 1} of ${_papers.length}'),
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          if (_papers.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: GrowBar(fraction: (_index + 1) / _papers.length, color: rx.tint, height: 4),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.slow,
              switchInCurve: Motion.curve,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: child),
              ),
              child: ListView(
                key: ValueKey(_index),
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Text(_paper.title, style: RX.serif(27, weight: 560, color: rx.fg)),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (_paper.sourceFileName != null) _paper.sourceFileName!,
                      if (_paper.maxMarks != null) '${_paper.maxMarks} marks',
                      '$kept of ${_paper.questions.length} questions kept',
                    ].join(' · '),
                    style: TextStyle(fontSize: 13, color: rx.fg2),
                  ),
                  const SizedBox(height: 12),
                  NoteBanner(
                    icon: CupertinoIcons.hand_point_right,
                    text: 'Tap a question to fix its wording. Tap marks or unit to change them. Swipe left to remove anything that isn’t a question.',
                  ),
                  for (final i in paperIssues)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: NoteBanner(
                        text: i.message,
                        icon: i.level == IssueLevel.check ? CupertinoIcons.exclamationmark_triangle : CupertinoIcons.info_circle,
                        color: i.level == IssueLevel.check ? rx.warn : null,
                      ),
                    ),
                  const SizedBox(height: 12),
                  for (final (n, q) in _paper.questions.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Dismissible(
                        key: ValueKey(_k(q)),
                        direction: DismissDirection.horizontal,
                        confirmDismiss: (_) async {
                          Haptics.soft();
                          setState(() => _discarded.contains(_k(q)) ? _discarded.remove(_k(q)) : _discarded.add(_k(q)));
                          return false;
                        },
                        background: _swipeBg(context, _discarded.contains(_k(q)), Alignment.centerLeft),
                        secondaryBackground: _swipeBg(context, _discarded.contains(_k(q)), Alignment.centerRight),
                        child: _QuestionCard(
                          question: q,
                          issues: issues.where((i) => i.questionNumber == q.number).toList(),
                          discarded: _discarded.contains(_k(q)),
                          onEdit: () => _edit(q),
                          onMarks: () => _pick(q, unit: false),
                          onUnit: () => _pick(q, unit: true),
                        ),
                      ).enter(n),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: PrimaryButton(
              label: _index < _papers.length - 1 ? 'Looks right — next paper' : 'Looks right — done',
              icon: CupertinoIcons.checkmark_alt,
              busy: _saving,
              onTap: kept == 0 ? null : _confirm,
            ),
          ),
        ]),
      ),
    );
  }

  Widget _swipeBg(BuildContext context, bool discarded, Alignment align) {
    final rx = context.rx;
    return Container(
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: ShapeDecoration(color: discarded ? rx.ok : rx.danger, shape: RX.shape()),
      child: Icon(discarded ? CupertinoIcons.arrow_uturn_left : CupertinoIcons.trash, color: Colors.white),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.question,
    required this.issues,
    required this.discarded,
    required this.onEdit,
    required this.onMarks,
    required this.onUnit,
  });
  final ExtractedQuestion question;
  final List<ReviewIssue> issues;
  final bool discarded;
  final VoidCallback onEdit;
  final VoidCallback onMarks;
  final VoidCallback onUnit;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final q = question;
    final flagged = issues.any((i) => i.level == IssueLevel.check) || q.marks == 0 || q.unit == null;
    Widget chip(String label, bool missing, VoidCallback onTap) => Pressable(
          onTap: discarded ? null : onTap,
          scale: 0.92,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: ShapeDecoration(
              color: (missing ? rx.warn : rx.tint).withValues(alpha: 0.14),
              shape: const StadiumBorder(),
            ),
            child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: missing ? rx.warn : rx.tint)),
          ),
        );
    return AnimatedOpacity(
      duration: Motion.medium,
      opacity: discarded ? 0.4 : 1,
      child: RXCard(
        onTap: discarded ? null : onEdit,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
        color: flagged && !discarded ? Color.alphaBlend(rx.warn.withValues(alpha: 0.06), rx.surface) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Q${q.number}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: rx.fg2)),
            if (discarded) ...[
              const SizedBox(width: 8),
              Tag('Removed', color: rx.danger),
            ],
            const Spacer(),
            chip(q.marks == 0 ? 'Marks?' : '${q.marks} m${q.split.isEmpty ? '' : ' · ${q.split.join('+')}'}', q.marks == 0, onMarks),
            const SizedBox(width: 6),
            chip(q.unit == null ? 'Unit?' : 'Unit ${q.unit}', q.unit == null, onUnit),
          ]),
          const SizedBox(height: 8),
          Text(
            q.text,
            style: RX.serif(16, weight: 420, height: 1.35, color: rx.fg).copyWith(
              decoration: discarded ? TextDecoration.lineThrough : null,
            ),
          ),
          if (q.topic != null) ...[
            const SizedBox(height: 6),
            Text(q.topic!, style: TextStyle(fontSize: 12, color: rx.fg3)),
          ],
          for (final i in issues.where((i) => i.level == IssueLevel.check))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(i.message, style: TextStyle(fontSize: 12.5, color: rx.warn)),
            ),
        ]),
      ),
    );
  }
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.initial});
  final String initial;
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Fix the wording', style: RX.serif(24, weight: 560, color: rx.fg)),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          style: RX.serif(17, weight: 420, height: 1.35, color: rx.fg),
        ),
        const SizedBox(height: 16),
        PrimaryButton(label: 'Save', onTap: () => Navigator.of(context).pop(_c.text)),
      ]),
    );
  }
}
