import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

import '../ai/gemini_client.dart';
import '../engine/extraction.dart';
import '../engine/file_kind.dart';
import '../main.dart';
import '../models/subject.dart';
import '../services/ingest_service.dart';
import '../theme.dart';
import '../ui/components.dart';
import 'review_screen.dart';

const _types = XTypeGroup(
  label: 'Papers, notes and syllabus',
  extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'heic', 'docx', 'pptx'],
  mimeTypes: [
    'application/pdf',
    'image/*',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  ],
  uniformTypeIdentifiers: [
    'com.adobe.pdf',
    'public.image',
    'org.openxmlformats.wordprocessingml.document',
    'org.openxmlformats.presentationml.presentation',
  ],
);

/// Pick files, photos or snap pages; we guess what each one is; read them all.
class AddMaterialScreen extends StatefulWidget {
  const AddMaterialScreen({super.key, required this.subject});
  final Subject subject;

  @override
  State<AddMaterialScreen> createState() => _AddMaterialScreenState();
}

class _AddMaterialScreenState extends State<AddMaterialScreen> {
  final List<PickedFile> _files = [];
  final Map<PickedFile, IngestOutcome> _results = {};
  final Set<PickedFile> _running = {};
  bool _busy = false;
  bool _usedAi = false;
  final _picker = ImagePicker();

  Future<void> _fromFiles() async {
    final picked = await openFiles(acceptedTypeGroups: const [_types]);
    for (final x in picked) {
      _files.add(PickedFile(name: x.name, bytes: await x.readAsBytes(), guess: guessFileKind(x.path.isEmpty ? x.name : x.path)));
    }
    if (mounted) setState(() {});
  }

  Future<void> _fromPhotos() async {
    final picked = await _picker.pickMultiImage(imageQuality: 92);
    for (final x in picked) {
      _files.add(PickedFile(name: x.name, bytes: await x.readAsBytes(), guess: _photoGuess(x.name)));
    }
    if (mounted) setState(() {});
  }

  Future<void> _fromCamera() async {
    final x = await _picker.pickImage(source: ImageSource.camera, imageQuality: 92);
    if (x == null) return;
    final n = _files.where((f) => f.name.startsWith('Photo ')).length + 1;
    _files.add(PickedFile(name: 'Photo $n.jpg', bytes: await x.readAsBytes(), guess: _photoGuess('photo')));
    if (mounted) setState(() {});
  }

  /// Photos have no folder hints: assume a past paper; the student can change it.
  FileGuess _photoGuess(String name) {
    final g = guessFileKind(name);
    return g.kind == FileKind.other ? const FileGuess(kind: FileKind.paper) : g;
  }

  Future<void> _readAll() async {
    final services = ServicesScope.of(context);
    final key = await services.keys.readKey();
    if (!mounted) return;
    final model = await services.keys.readModel();
    // No key: everything is read on the phone. A key only improves accuracy.
    final ingest = IngestService(
      db: services.db,
      gemini: key == null || key.isEmpty ? null : GeminiClient(apiKey: key, model: model ?? GeminiClient.defaultModel),
    );
    setState(() {
      _busy = true;
      _usedAi = ingest.usesAi;
    });
    // Files whose name gave no clue are read and classified first, so a
    // syllabus found this way still sorts the papers that follow.
    final todo = _files.where((f) => _results[f]?.status != IngestStatus.done).toList();
    if (todo.any((f) => f.kind == FileKind.other)) {
      setState(() => _running.addAll(todo.where((f) => f.kind == FileKind.other)));
      await ingest.detectKinds(todo, onDetected: (f) {
        if (mounted) setState(() => _running.remove(f));
      });
      if (!mounted) return;
    }
    for (final f in IngestService.processingOrder(_files)) {
      if (_results[f]?.status == IngestStatus.done) continue;
      setState(() => _running.add(f));
      final outcome = await ingest.ingest(f, subjectId: widget.subject.id);
      if (!mounted) return;
      setState(() {
        _running.remove(f);
        _results[f] = outcome;
      });
      if (outcome.status == IngestStatus.done) Haptics.tap();
      // Today's free Gemini quota is gone: nothing else will work this way.
      if (outcome.status == IngestStatus.failed && (outcome.message?.contains('free Gemini limit') ?? false)) break;
    }
    await ingest.dispose();
    if (!mounted) return;
    Haptics.success();
    setState(() => _busy = false);
  }

  Future<void> _changeKind(PickedFile f) async {
    final k = await showCupertinoModalPopup<FileKind>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(f.name),
        message: const Text('What is this file?'),
        actions: [
          for (final k in FileKind.values)
            CupertinoActionSheetAction(
              isDefaultAction: k == f.kind,
              onPressed: () => Navigator.pop(ctx, k),
              child: Text(k.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (k != null) setState(() => f.kind = k);
  }

  int get _questionsFound => _results.values.fold(0, (s, r) => s + r.questionCount);

  List<IngestOutcome> get _toReview =>
      _results.values.where((r) => r.paper != null && r.status == IngestStatus.done).toList();

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final reviewable = _toReview;
    final finished = _results.isNotEmpty && !_busy;
    final pending = _files.where((f) => _results[f]?.status != IngestStatus.done).length;

    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(finished ? 'Done' : 'Cancel', style: TextStyle(fontSize: 17, color: rx.tint)),
        ),
        leadingWidth: 84,
        title: const Text('Add material'),
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                Text(widget.subject.name, style: RX.serif(26, weight: 560, color: rx.fg)),
                const SizedBox(height: 6),
                Text(
                  'Syllabus, past papers, IMP lists and notes — PDF, Word, PowerPoint or photos. We guess what each file is; tap the label to change it.',
                  style: TextStyle(fontSize: 14.5, height: 1.45, color: rx.fg2),
                ),
                const SizedBox(height: 18),
                Row(children: [
                  _Source(icon: CupertinoIcons.folder, label: 'Files', onTap: _busy ? null : _fromFiles),
                  const SizedBox(width: 10),
                  _Source(icon: CupertinoIcons.photo_on_rectangle, label: 'Photos', onTap: _busy ? null : _fromPhotos),
                  const SizedBox(width: 10),
                  _Source(icon: CupertinoIcons.camera, label: 'Camera', onTap: _busy ? null : _fromCamera),
                ]),
                const SizedBox(height: 18),
                if (_files.isEmpty)
                  NoteBanner(
                    icon: CupertinoIcons.lightbulb,
                    text: 'Tip: add the syllabus first — it lets every question be sorted into its unit.',
                  ).animate().fadeIn(duration: 300.ms)
                else
                  for (final (i, f) in _files.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Dismissible(
                        key: ObjectKey(f),
                        direction: _busy || _results.containsKey(f) ? DismissDirection.none : DismissDirection.endToStart,
                        onDismissed: (_) => setState(() => _files.remove(f)),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 22),
                          decoration: ShapeDecoration(color: rx.danger, shape: RX.shape()),
                          child: const Icon(CupertinoIcons.trash, color: Colors.white),
                        ),
                        child: _FileRow(
                          file: f,
                          running: _running.contains(f),
                          outcome: _results[f],
                          enabled: !_busy && !_results.containsKey(f),
                          onKind: () => _changeKind(f),
                        ),
                      ).enter(i),
                    ),
                if (finished) ...[
                  const SizedBox(height: 6),
                  RXCard(
                    child: Row(children: [
                      Icon(CupertinoIcons.checkmark_seal_fill, color: rx.ok, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            'Saved · ${_results.values.where((r) => r.status == IngestStatus.done).length} file${_results.values.where((r) => r.status == IngestStatus.done).length == 1 ? '' : 's'}, $_questionsFound questions',
                            style: RX.serif(20, weight: 560, color: rx.fg),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_usedAi ? 'Read with Gemini.' : 'Read on this phone.'} Find them under Files. Reviewing papers once improves accuracy.',
                            style: TextStyle(fontSize: 13, color: rx.fg2),
                          ),
                        ]),
                      ),
                    ]),
                  ).animate().fadeIn(duration: 350.ms).scale(begin: const Offset(0.96, 0.96), curve: Motion.emphasized),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: reviewable.isNotEmpty && !_busy
                  ? PrimaryButton(
                      key: const ValueKey('review'),
                      label: 'Review ${reviewable.length} paper${reviewable.length == 1 ? '' : 's'}',
                      icon: CupertinoIcons.checkmark_rectangle,
                      onTap: () async {
                        await pushPage(context, ReviewScreen(outcomes: reviewable));
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    )
                  : PrimaryButton(
                      key: const ValueKey('read'),
                      label: pending == 0 && _files.isNotEmpty ? 'Done' : 'Read $pending file${pending == 1 ? '' : 's'}',
                      busy: _busy,
                      busyLabel: 'Reading ${_results.length + 1} of ${_files.length}…',
                      onTap: _files.isEmpty
                          ? null
                          : pending == 0
                              ? () => Navigator.of(context).pop()
                              : _readAll,
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Source extends StatelessWidget {
  const _Source({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Expanded(
      child: RXCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(children: [
          Icon(icon, size: 26, color: onTap == null ? rx.fg3 : rx.tint),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: rx.fg)),
        ]),
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.running, required this.outcome, required this.enabled, required this.onKind});
  final PickedFile file;
  final bool running;
  final IngestOutcome? outcome;
  final bool enabled;
  final VoidCallback onKind;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final status = outcome?.status;
    final checks = outcome?.issues.where((i) => i.level == IssueLevel.check).length ?? 0;
    final (Color color, String note) = switch (status) {
      null => (
          rx.fg3,
          running && file.kind == FileKind.other
              ? 'Reading to work out what this is…'
              : [
                  if (file.kind == FileKind.other) 'Will be read and sorted automatically',
                  if (file.detected) 'Detected from its content',
                  if (file.guess.unit != null) 'Unit ${file.guess.unit}',
                ].join(' · ')
        ),
      IngestStatus.done => (
          rx.ok,
          outcome!.message ?? '${outcome!.questionCount} questions${checks == 0 ? '' : ' · $checks to check'}'
        ),
      IngestStatus.duplicate => (rx.warn, outcome!.message ?? 'Duplicate'),
      IngestStatus.skipped => (rx.fg3, outcome!.message ?? ''),
      IngestStatus.failed => (rx.danger, outcome!.message ?? 'Couldn’t read this file'),
      _ => (rx.fg3, ''),
    };
    final lower = file.name.toLowerCase();
    final icon = lower.endsWith('.pdf')
        ? CupertinoIcons.doc_text
        : lower.endsWith('.docx')
            ? CupertinoIcons.doc_plaintext
            : lower.endsWith('.pptx')
                ? CupertinoIcons.rectangle_on_rectangle
                : CupertinoIcons.photo;
    return RXCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 26,
          height: 26,
          child: AnimatedSwitcher(
            duration: Motion.medium,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
            child: running
                ? Padding(
                    key: const ValueKey('run'),
                    padding: const EdgeInsets.all(4),
                    child: CircularProgressIndicator(strokeWidth: 2, color: rx.tint),
                  )
                : Icon(
                    switch (status) {
                      IngestStatus.done => CupertinoIcons.checkmark_circle_fill,
                      IngestStatus.failed => CupertinoIcons.exclamationmark_circle_fill,
                      IngestStatus.duplicate => CupertinoIcons.square_on_square,
                      _ => icon,
                    },
                    key: ValueKey(status),
                    size: 22,
                    color: status == null ? rx.fg2 : color,
                  ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: rx.fg)),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.curve,
              alignment: Alignment.topLeft,
              child: note.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(note, style: TextStyle(fontSize: 12.5, height: 1.35, color: color)),
                    ),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Pressable(
          onTap: enabled ? onKind : null,
          scale: 0.92,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: ShapeDecoration(color: rx.tint.withValues(alpha: enabled ? 0.14 : 0.07), shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(file.kind.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: rx.tint)),
              if (enabled) ...[
                const SizedBox(width: 3),
                Icon(CupertinoIcons.chevron_down, size: 11, color: rx.tint),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}
