import 'package:flutter/material.dart';

import '../engine/answer_linker.dart';
import '../main.dart';
import '../models/note_chunk.dart';
import '../models/question.dart';
import '../theme.dart';
import '../widgets/evidence.dart';

/// One repeated question: how often, where exactly, and every wording.
class QuestionDetailScreen extends StatefulWidget {
  const QuestionDetailScreen({super.key, required this.cluster, required this.subjectId});
  final QuestionCluster cluster;
  final String subjectId;

  @override
  State<QuestionDetailScreen> createState() => _QuestionDetailScreenState();
}

class _QuestionDetailScreenState extends State<QuestionDetailScreen> {
  List<AnswerLink>? _links;
  bool _hasNotes = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_links == null) _findAnswer();
  }

  Future<void> _findAnswer() async {
    final chunks = await ServicesScope.of(context).db.noteChunks(widget.subjectId);
    final c = widget.cluster;
    // Search with the longest wording plus the topic: it carries the most terms.
    final longest = c.variants.reduce((a, b) => b.text.length > a.text.length ? b : a);
    final probe = Question(
      id: 'probe',
      paperId: 'probe',
      source: longest.source,
      number: '',
      marks: longest.marks,
      text: c.variants.map((q) => q.text).toSet().join(' '),
      unit: c.unit,
      topic: c.topic,
    );
    final links = AnswerLinker(chunks).linksFor(probe);
    if (!mounted) return;
    setState(() {
      _hasNotes = chunks.isNotEmpty;
      _links = links;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cluster = widget.cluster;
    final n = cluster.paperCount;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.fromLTRB(22, 4, 22, 28), children: [
        Text(cluster.canonicalText, style: RX.serif(24)),
        const SizedBox(height: 14),
        Wrap(spacing: 7, runSpacing: 6, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: RX.heat(n), borderRadius: BorderRadius.circular(7)),
            child: Text(n <= 1 ? 'ASKED ONCE' : 'ASKED IN $n PAPERS',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1A0E08))),
          ),
          if (cluster.unit != null) SourceChip('Unit ${cluster.unit}'),
          if (cluster.topic != null) SourceChip(cluster.topic!),
        ]),
        const SizedBox(height: 24),
        const _Label('WHERE IT WAS ASKED'),
        const SizedBox(height: 9),
        Container(
          decoration: BoxDecoration(
            color: RX.surface,
            border: Border.all(color: RX.line),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(children: [
            for (final (i, q) in cluster.variants.indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: i == cluster.variants.length - 1
                    ? null
                    : const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222838)))),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${q.source.label}${q.year == null ? '' : ' ${q.year}'} · Q${q.number}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    q.marks == 0 ? '—' : '${q.marks}${q.split.length > 1 ? ' · ${q.split.join('+')}' : ''}',
                    style: TextStyle(fontSize: 13, color: q.marks >= 10 ? RX.accent : RX.fg2),
                  ),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        const _Label('HOW IT WAS WORDED'),
        const SizedBox(height: 9),
        for (final q in cluster.variants)
          Container(
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: RX.surface,
              border: Border.all(color: RX.line),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 54,
                child: Text(q.chip, style: const TextStyle(fontSize: 11, color: RX.fg3)),
              ),
              Expanded(child: Text(q.text, style: RX.serif(14, weight: FontWeight.w400, color: const Color(0xFFC6CCDA)))),
            ]),
          ),
        const SizedBox(height: 18),
        const _Label('ANSWER IN YOUR NOTES'),
        const SizedBox(height: 9),
        if (_links == null)
          const LinearProgressIndicator(minHeight: 2)
        else if (!_hasNotes)
          const Text('Add your notes (Files → Add material) to see where this is answered.',
              style: TextStyle(fontSize: 13, color: RX.fg3))
        else if (_links!.isEmpty)
          const Text('Not found in your notes. It may be in a file you haven’t added yet.',
              style: TextStyle(fontSize: 13, color: RX.fg3))
        else
          for (final (i, link) in _links!.indexed) _AnswerCard(link: link, best: i == 0),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: RX.fg3));
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard({required this.link, required this.best});
  final AnswerLink link;
  final bool best;

  @override
  Widget build(BuildContext context) {
    final NoteChunk c = link.chunk;
    final snippet = c.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: best ? RX.paper : RX.surface,
        border: best ? null : Border.all(color: RX.line),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(c.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: best ? RX.paperInk : RX.fg)),
          ),
          Text(c.location, style: TextStyle(fontSize: 12, color: best ? const Color(0xFF5A544E) : RX.fg2)),
        ]),
        const SizedBox(height: 6),
        Text(c.title, style: RX.serif(16, color: best ? RX.paperInk : RX.fg)),
        const SizedBox(height: 6),
        Text(snippet.length > 220 ? '${snippet.substring(0, 217)}…' : snippet,
            style: TextStyle(fontSize: 12.5, height: 1.45, color: best ? const Color(0xFF4A4540) : RX.fg2)),
        const SizedBox(height: 6),
        Text(best ? 'Best match' : 'Also relevant',
            style: TextStyle(fontSize: 11.5, color: best ? const Color(0xFF7A3B1E) : RX.fg3)),
      ]),
    );
  }
}
