import 'package:flutter/material.dart';

import '../engine/extraction.dart';
import '../main.dart';
import '../models/paper.dart';
import '../services/ingest_service.dart';
import '../theme.dart';

/// The honesty mechanism: every extracted paper is shown with the checks that
/// failed, and nothing counts as evidence until the student confirms it.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.outcomes});
  final List<IngestOutcome> outcomes;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final List<Paper> _papers = [for (final o in widget.outcomes) o.paper!];
  final Set<String> _discarded = {};
  final Set<int> _confirmed = {};
  int _index = 0;

  Paper get _paper => _papers[_index];

  void _setUnit(ExtractedQuestion q, int unit) {
    setState(() {
      _papers[_index] = _paper.copyWith(
        questions: [for (final x in _paper.questions) identical(x, q) ? x.copyWith(unit: unit) : x],
      );
    });
  }

  void _setMarks(ExtractedQuestion q, int marks) {
    setState(() {
      _papers[_index] = _paper.copyWith(
        questions: [for (final x in _paper.questions) identical(x, q) ? x.copyWith(marks: marks) : x],
      );
    });
  }

  Future<void> _confirm() async {
    final services = ServicesScope.of(context);
    final kept = _paper.copyWith(
      questions: _paper.questions.where((q) => !_discarded.contains('${_paper.id}/${q.number}')).toList(),
    );
    await IngestService.confirmPaper(services.db, kept);
    if (!mounted) return;
    setState(() => _confirmed.add(_index));
    if (_index < _papers.length - 1) {
      setState(() => _index++);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final issues = validatePaper(_paper);
    final paperIssues = issues.where((i) => i.questionNumber == null || !_paper.questions.any((q) => q.number == i.questionNumber)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('${_paper.sourceFileName ?? _paper.title} · ${_index + 1} of ${_papers.length}',
            style: const TextStyle(fontSize: 13, color: RX.fg2)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
              children: [
                Text(_paper.title, style: RX.serif(28)),
                const SizedBox(height: 4),
                Text(
                  [
                    if (_paper.subjectCode != null) _paper.subjectCode!,
                    if (_paper.maxMarks != null) '${_paper.maxMarks} marks',
                    if (_paper.durationMinutes != null) '${_paper.durationMinutes} min',
                    '${_paper.questions.length} questions',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12.5, color: RX.fg2),
                ),
                const SizedBox(height: 14),
                for (final i in paperIssues) _IssueBox(issue: i),
                for (final q in _paper.questions)
                  _QuestionCard(
                    question: q,
                    issues: issues.where((i) => i.questionNumber == q.number).toList(),
                    discarded: _discarded.contains('${_paper.id}/${q.number}'),
                    onToggleDiscard: () => setState(() {
                      final k = '${_paper.id}/${q.number}';
                      _discarded.contains(k) ? _discarded.remove(k) : _discarded.add(k);
                    }),
                    onUnit: (u) => _setUnit(q, u),
                    onMarks: (m) => _setMarks(q, m),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
            child: FilledButton(
              onPressed: _confirmed.contains(_index) ? null : _confirm,
              child: Text(_index < _papers.length - 1 ? 'Looks right — next paper' : 'Looks right — done'),
            ),
          ),
        ]),
      ),
    );
  }
}

class _IssueBox extends StatelessWidget {
  const _IssueBox({required this.issue});
  final ReviewIssue issue;
  @override
  Widget build(BuildContext context) {
    final check = issue.level == IssueLevel.check;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: check ? const Color(0xFF2A1D14) : const Color(0xFF17202B),
        border: Border.all(color: check ? const Color(0xFF5A3A22) : const Color(0xFF2B3A44)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(issue.message,
          style: TextStyle(fontSize: 12.5, height: 1.4, color: check ? const Color(0xFFF0D9C0) : const Color(0xFFC6CCDA))),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.question,
    required this.issues,
    required this.discarded,
    required this.onToggleDiscard,
    required this.onUnit,
    required this.onMarks,
  });
  final ExtractedQuestion question;
  final List<ReviewIssue> issues;
  final bool discarded;
  final VoidCallback onToggleDiscard;
  final ValueChanged<int> onUnit;
  final ValueChanged<int> onMarks;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final flagged = issues.any((i) => i.level == IssueLevel.check);
    return Opacity(
      opacity: discarded ? 0.45 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: RX.surface,
          border: Border.all(color: flagged ? const Color(0xFF6A4A28) : RX.line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Q${q.number}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: RX.fg2)),
            const Spacer(),
            _Picker(
              label: q.marks == 0 ? 'Marks?' : '${q.marks}${q.split.isEmpty ? '' : ' · ${q.split.join('+')}'}',
              values: const [1, 2, 5, 8, 10, 16],
              onSelected: onMarks,
            ),
            const SizedBox(width: 6),
            _Picker(label: q.unit == null ? 'Unit?' : 'Unit ${q.unit}', values: const [1, 2, 3, 4, 5], onSelected: onUnit),
            IconButton(
              tooltip: discarded ? 'Keep' : 'Discard',
              visualDensity: VisualDensity.compact,
              icon: Icon(discarded ? Icons.undo : Icons.close, size: 18, color: RX.fg3),
              onPressed: onToggleDiscard,
            ),
          ]),
          const SizedBox(height: 6),
          Text(q.text, style: RX.serif(15.5, weight: FontWeight.w400)),
          if (q.topic != null) ...[
            const SizedBox(height: 6),
            Text(q.topic!, style: const TextStyle(fontSize: 11.5, color: RX.fg3)),
          ],
          for (final i in issues.where((i) => i.level == IssueLevel.check || i.message.startsWith('Q')))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(i.message,
                  style: TextStyle(fontSize: 12, color: i.level == IssueLevel.check ? RX.warn : RX.fg3)),
            ),
        ]),
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({required this.label, required this.values, required this.onSelected});
  final String label;
  final List<int> values;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      onSelected: onSelected,
      itemBuilder: (_) => [for (final v in values) PopupMenuItem(value: v, child: Text('$v'))],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: RX.raised,
          border: Border.all(color: RX.line),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
