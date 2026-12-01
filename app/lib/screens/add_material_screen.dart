import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../ai/gemini_client.dart';
import '../engine/file_kind.dart';
import '../main.dart';
import '../models/subject.dart';
import '../services/ingest_service.dart';
import '../theme.dart';
import 'key_screen.dart';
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

  Future<void> _pick() async {
    final picked = await openFiles(acceptedTypeGroups: const [_types]);
    for (final x in picked) {
      final bytes = await x.readAsBytes();
      _files.add(PickedFile(name: x.name, bytes: bytes, guess: guessFileKind(x.path.isEmpty ? x.name : x.path)));
    }
    if (mounted) setState(() {});
  }

  Future<void> _readAll() async {
    final services = ServicesScope.of(context);
    final key = await services.keys.readKey();
    if (!mounted) return;
    if (key == null || key.isEmpty) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const KeyScreen()));
      return;
    }
    final model = await services.keys.readModel();
    final ingest = IngestService(
      db: services.db,
      gemini: GeminiClient(apiKey: key, model: model ?? GeminiClient.defaultModel),
    );
    setState(() => _busy = true);
    for (final f in IngestService.processingOrder(_files)) {
      if (_results[f]?.status == IngestStatus.done) continue;
      setState(() => _running.add(f));
      final outcome = await ingest.ingest(f, subjectId: widget.subject.id);
      if (!mounted) return;
      setState(() {
        _running.remove(f);
        _results[f] = outcome;
      });
      // Stop early if today's free quota is gone; nothing else will work.
      if (outcome.status == IngestStatus.failed && (outcome.message?.contains('free Gemini limit') ?? false)) {
        break;
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  int get _questionsFound => _results.values.fold(0, (s, r) => s + r.questionCount);

  List<IngestOutcome> get _toReview =>
      _results.values.where((r) => r.paper != null && r.status == IngestStatus.done).toList();

  @override
  Widget build(BuildContext context) {
    final reviewable = _toReview;
    return Scaffold(
      appBar: AppBar(title: Text(widget.subject.name, style: const TextStyle(fontSize: 13, color: RX.fg3))),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Add material', style: RX.serif(30)),
            const SizedBox(height: 6),
            const Text(
              'Pick your syllabus, past papers, IMP lists and notes. We guess what each file is — '
              'tap a label to change it.',
              style: TextStyle(fontSize: 13.5, height: 1.5, color: RX.fg2),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Choose files'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView.separated(
                itemCount: _files.length,
                separatorBuilder: (_, __) => const SizedBox(height: 9),
                itemBuilder: (context, i) => _FileRow(
                  file: _files[i],
                  running: _running.contains(_files[i]),
                  outcome: _results[_files[i]],
                  enabled: !_busy,
                  onKind: (k) => setState(() => _files[i].kind = k),
                ),
              ),
            ),
            if (_results.isNotEmpty) ...[
              Text('$_questionsFound questions found', style: RX.serif(20)),
              const SizedBox(height: 10),
            ],
            if (reviewable.isNotEmpty && !_busy)
              FilledButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ReviewScreen(outcomes: reviewable),
                )),
                child: Text('Review ${reviewable.length} paper${reviewable.length == 1 ? '' : 's'}'),
              )
            else
              FilledButton(
                onPressed: _files.isEmpty || _busy ? null : _readAll,
                child: Text(_busy ? 'Reading…' : 'Read ${_files.length} file${_files.length == 1 ? '' : 's'}'),
              ),
          ]),
        ),
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.file,
    required this.running,
    required this.outcome,
    required this.enabled,
    required this.onKind,
  });
  final PickedFile file;
  final bool running;
  final IngestOutcome? outcome;
  final bool enabled;
  final ValueChanged<FileKind> onKind;

  @override
  Widget build(BuildContext context) {
    final status = outcome?.status;
    final (Color color, String note) = switch (status) {
      null => (RX.fg3, file.guess.unit != null ? 'Unit ${file.guess.unit}' : ''),
      IngestStatus.done => (RX.ok, outcome!.message ?? '${outcome!.questionCount} questions'
          '${outcome!.issues.isEmpty ? '' : ' · ${outcome!.issues.where((i) => i.level.name == 'check').length} to check'}'),
      IngestStatus.duplicate => (RX.warn, outcome!.message ?? 'Duplicate'),
      IngestStatus.skipped => (RX.fg3, outcome!.message ?? ''),
      IngestStatus.failed => (const Color(0xFFE07A6A), outcome!.message ?? 'Failed'),
      _ => (RX.fg3, ''),
    };
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: RX.surface,
        border: Border.all(color: running ? const Color(0xFF3A4256) : RX.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (running)
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Icon(status == IngestStatus.done ? Icons.check : Icons.description_outlined, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(file.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
          ),
          PopupMenuButton<FileKind>(
            enabled: enabled,
            initialValue: file.kind,
            onSelected: onKind,
            itemBuilder: (_) => [
              for (final k in FileKind.values) PopupMenuItem(value: k, child: Text(k.label)),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(color: RX.raised, borderRadius: BorderRadius.circular(7)),
              child: Text(file.kind.label, style: const TextStyle(fontSize: 12, color: RX.accent)),
            ),
          ),
        ]),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(note, style: TextStyle(fontSize: 12, color: color)),
        ],
      ]),
    );
  }
}
