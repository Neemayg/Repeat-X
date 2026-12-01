import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/answer_linker.dart';
import '../main.dart';
import '../models/note_chunk.dart';
import '../models/question.dart';
import '../theme.dart';
import '../ui/components.dart';
import '../widgets/evidence.dart';

/// One question: how often it was asked, where exactly, every wording, and
/// where the answer is in the student's notes.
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
    // Search with every wording plus the topic: it carries the most terms.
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
    final rx = context.rx;
    final c = widget.cluster;
    final n = c.paperCount;
    return LargeTitlePage(
      title: n <= 1 ? 'Asked once' : 'Asked $n×',
      trailing: BarButton(
        icon: CupertinoIcons.doc_on_clipboard,
        tooltip: 'Copy question',
        onTap: () {
          Clipboard.setData(ClipboardData(text: c.canonicalText));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Question copied')));
        },
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverToBoxAdapter(
            child: RXCard(
              color: rx.paper,
              border: false,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.canonicalText, style: RX.serif(21, weight: 460, height: 1.3, color: rx.paperInk)),
                const SizedBox(height: 14),
                Wrap(spacing: 7, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: ShapeDecoration(color: RX.heat(n), shape: RX.shape(r: 7)),
                    child: Text(n <= 1 ? 'ONCE' : '$n PAPERS',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: Color(0xFF1A0E08))),
                  ),
                  if (c.unit != null) _PaperTag('Unit ${c.unit}'),
                  if (c.topic != null) _PaperTag(c.topic!),
                  _PaperTag('usually ${c.typicalMarks} marks'),
                ]),
              ]),
            ).enter(0),
          ),
        ),
        const SliverToBoxAdapter(child: SectionLabel('Answer in your notes')),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _links == null
                  ? const Skeleton(height: 90, key: ValueKey('loading'))
                  : !_hasNotes
                      ? NoteBanner(
                          key: const ValueKey('none'),
                          icon: CupertinoIcons.book,
                          text: 'Add your notes (Add material → notes) to see exactly where this is answered.',
                        )
                      : _links!.isEmpty
                          ? NoteBanner(
                              key: const ValueKey('miss'),
                              icon: CupertinoIcons.search,
                              text: 'Not found in your notes. It may be in a file you haven’t added yet.',
                            )
                          : Column(
                              key: const ValueKey('links'),
                              children: [for (final (i, l) in _links!.indexed) _AnswerCard(link: l, best: i == 0).enter(i)],
                            ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SectionLabel('Where it was asked')),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: GroupedList(children: [
              for (final q in c.variants)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: RX.heat(n), shape: BoxShape.circle)),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text('${q.source.label}${q.year == null ? '' : ' ${q.year}'} · Q${q.number}',
                          style: TextStyle(fontSize: 15, color: rx.fg)),
                    ),
                    MarksTag(q.marks),
                  ]),
                ),
            ]),
          ),
        ),
        if (c.variants.map((q) => q.text).toSet().length > 1) ...[
          const SliverToBoxAdapter(child: SectionLabel('How it was worded')),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: c.variants.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final q = c.variants[i];
                return RXCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.chip, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: rx.fg3)),
                    const SizedBox(height: 5),
                    Text(q.text, style: RX.serif(15.5, weight: 420, height: 1.35, color: rx.fg)),
                  ]),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _PaperTag extends StatelessWidget {
  const _PaperTag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: rx.paperLine.withValues(alpha: 0.6), shape: RX.shape(r: 7)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: rx.paperSoft)),
    );
  }
}

class _AnswerCard extends StatelessWidget {
  const _AnswerCard({required this.link, required this.best});
  final AnswerLink link;
  final bool best;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final NoteChunk c = link.chunk;
    final snippet = c.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RXCard(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(best ? CupertinoIcons.star_fill : CupertinoIcons.doc_text, size: 15, color: best ? rx.tint : rx.fg3),
            const SizedBox(width: 7),
            Expanded(
              child: Text(c.fileName,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: rx.fg)),
            ),
            Tag(c.location, color: best ? rx.tint : rx.fg2),
          ]),
          const SizedBox(height: 9),
          Text(c.title, style: RX.serif(17, weight: 540, color: rx.fg)),
          const SizedBox(height: 5),
          Text(snippet.length > 240 ? '${snippet.substring(0, 237)}…' : snippet,
              style: TextStyle(fontSize: 13.5, height: 1.45, color: rx.fg2)),
          const SizedBox(height: 8),
          Text(best ? 'Best match' : 'Also relevant',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: best ? rx.tint : rx.fg3)),
        ]),
      ),
    );
  }
}
