import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/gemini_client.dart';
import '../main.dart';
import '../theme.dart';
import '../ui/components.dart';

/// Appearance, the optional Gemini key, and what stays on the phone.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _hasKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasKey == null) _refresh();
  }

  Future<void> _refresh() async {
    final has = await ServicesScope.of(context).keys.hasKey();
    if (mounted) setState(() => _hasKey = has);
  }

  Future<void> _openKey() async {
    await showSheet<void>(context, builder: (_) => const _KeySheet());
    await _refresh();
  }

  Future<void> _removeKey() async {
    await ServicesScope.of(context).keys.clearKey();
    Haptics.soft();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final services = ServicesScope.of(context);
    return LargeTitlePage(
      title: 'Settings',
      previousTitle: 'Subjects',
      slivers: [
        const SliverToBoxAdapter(child: SectionLabel('Appearance')),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: services.themeMode,
              builder: (_, mode, __) => Segmented<ThemeMode>(
                value: mode,
                items: const {ThemeMode.system: 'Automatic', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'},
                onChanged: services.setThemeMode,
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SectionLabel('Reading your files')),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: GroupedList(children: [
              GroupedRow(
                leading: CupertinoIcons.device_phone_portrait,
                title: 'On this phone',
                subtitle: 'Always on. Typed PDFs, Word and PowerPoint are read directly; photos and scans with on-device text recognition.',
                trailing: Icon(CupertinoIcons.checkmark_alt, color: rx.ok),
              ),
              GroupedRow(
                leading: CupertinoIcons.sparkles,
                title: 'Gemini (optional)',
                subtitle: _hasKey == true
                    ? 'Connected. Used for messy photos, handwriting and drafting new questions.'
                    : 'Better at messy photos and handwriting, and can draft new questions. Needs your own free key.',
                trailing: _hasKey == true ? Tag('On', color: rx.ok) : null,
                onTap: _openKey,
              ),
              if (_hasKey == true)
                GroupedRow(leading: CupertinoIcons.trash, title: 'Remove Gemini key', destructive: true, onTap: _removeKey),
            ]),
          ),
        ),
        const SliverToBoxAdapter(child: SectionLabel('Privacy')),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: GroupedList(children: [
              const GroupedRow(
                leading: CupertinoIcons.lock,
                title: 'Your files stay here',
                subtitle: 'Papers, notes and results are stored only on this phone. There is no account and no server.',
              ),
              if (_hasKey == true)
                const GroupedRow(
                  leading: CupertinoIcons.info,
                  title: 'When Gemini is on',
                  subtitle: 'Files you add are sent to Google to be read. On the free tier Google may use them to improve its products.',
                ),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Center(child: Text('RepeatX 2.0', style: TextStyle(fontSize: 13, color: rx.fg3))),
          ),
        ),
      ],
    );
  }
}

class _KeySheet extends StatefulWidget {
  const _KeySheet();
  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  final _c = TextEditingController();
  bool _checking = false;
  String? _message;
  bool _good = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _c.text = d!.text!.trim());
  }

  Future<void> _save() async {
    final key = _c.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    final r = await GeminiClient(apiKey: key).checkKey();
    if (!mounted) return;
    final ok = r == KeyCheck.ok || r == KeyCheck.quotaExhausted;
    if (ok) {
      await ServicesScope.of(context).keys.saveKey(key);
      Haptics.success();
    }
    setState(() {
      _checking = false;
      _good = ok;
      _message = switch (r) {
        KeyCheck.ok => 'Connected.',
        KeyCheck.quotaExhausted => 'Saved. Today’s free limit is used up; it resets tomorrow.',
        KeyCheck.invalid => 'That key didn’t work. Copy it again from AI Studio.',
        KeyCheck.networkError => 'Couldn’t reach Google. Check your internet.',
      };
    });
    if (ok) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    Widget step(String n, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: rx.tint.withValues(alpha: 0.15), shape: BoxShape.circle),
              child: Text(n, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: rx.tint)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(fontSize: 14.5, height: 1.4, color: rx.fg))),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Connect Gemini', style: RX.serif(26, weight: 560, color: rx.fg)),
        const SizedBox(height: 6),
        Text('Optional. The app works without it.', style: TextStyle(fontSize: 14.5, color: rx.fg2)),
        const SizedBox(height: 18),
        step('1', 'Open aistudio.google.com/apikey and sign in'),
        step('2', 'Tap “Create API key” — it’s free'),
        step('3', 'Copy it and paste it here'),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _c,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(color: rx.fg),
              decoration: const InputDecoration(hintText: 'AIza…'),
              onChanged: (_) => setState(() => _message = null),
            ),
          ),
          const SizedBox(width: 8),
          SoftButton(label: 'Paste', onTap: _paste),
        ]),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.curve,
          child: _message == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_message!, style: TextStyle(fontSize: 13.5, color: _good ? rx.ok : rx.warn)),
                ),
        ),
        const SizedBox(height: 18),
        PrimaryButton(
          label: 'Save key',
          busy: _checking,
          busyLabel: 'Checking…',
          onTap: _c.text.trim().isEmpty ? null : _save,
        ),
        const SizedBox(height: 10),
        Text('Stored only in this phone’s secure storage.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: rx.fg3)),
      ]),
    );
  }
}
