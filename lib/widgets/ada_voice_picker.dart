import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../services/ada_voice_service.dart';
import 'smooth_tooltip.dart';

String _voiceLabel(String lang, String ru, String en, String fr) =>
    switch (lang) {
      'ru' => ru,
      'fr' => fr,
      _ => en,
    };

String adaVoicePickerLabel(BuildContext context) => _voiceLabel(
  LocaleProvider.of(context).languageCode,
  'Голос Ады',
  'Ada’s voice',
  'Voix d’Ada',
);

Future<void> showAdaVoicePicker(
  BuildContext context, {
  required String languageCode,
}) => showDialog<void>(
  context: context,
  builder: (context) => _AdaVoicePicker(languageCode: languageCode),
);

class _AdaVoicePicker extends StatefulWidget {
  const _AdaVoicePicker({required this.languageCode});

  final String languageCode;

  @override
  State<_AdaVoicePicker> createState() => _AdaVoicePickerState();
}

class _AdaVoicePickerState extends State<_AdaVoicePicker> {
  final _voice = AdaVoiceService.instance;
  late final _localVoices = _voice.listLocalVoices(widget.languageCode);
  late String? _selected = _voice.selectedVoice(widget.languageCode);
  bool _previewError = false;
  bool _saveError = false;
  StreamSubscription<void>? _previewErrors;

  @override
  void initState() {
    super.initState();
    _previewErrors = _voice.previewErrors.listen((_) {
      if (mounted) setState(() => _previewError = true);
    });
  }

  String label(String ru, String en, String fr) =>
      _voiceLabel(widget.languageCode, ru, en, fr);

  @override
  void dispose() {
    unawaited(_previewErrors?.cancel());
    unawaited(_voice.stopVoicePreview());
    super.dispose();
  }

  Future<void> _select(String? voiceId) async {
    setState(() {
      _selected = voiceId;
      _saveError = false;
    });
    try {
      await _voice.selectVoice(widget.languageCode, voiceId);
    } catch (_) {
      if (!mounted || _selected != voiceId) return;
      setState(() {
        _selected = _voice.selectedVoice(widget.languageCode);
        _saveError = true;
      });
    }
  }

  Future<void> _preview(String id) async {
    if (_previewError) setState(() => _previewError = false);
    final accepted = await _voice.previewVoice(widget.languageCode, id);
    if (!accepted && mounted) setState(() => _previewError = true);
  }

  String _voiceName(AdaLocalVoice voice, int number) => voice.female
      ? label(
          'Женский голос $number',
          'Female voice $number',
          'Voix féminine $number',
        )
      : label('Голос $number', 'Voice $number', 'Voix $number');

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(label('Голос Ады', 'Ada’s voice', 'Voix d’Ada')),
    content: SizedBox(
      width: 360,
      child: FutureBuilder<List<AdaLocalVoice>>(
        future: _localVoices,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                heightFactor: 1,
                child: CircularProgressIndicator(),
              ),
            );
          }
          final voices = snapshot.data!;
          final selected = voices.any((voice) => voice.id == _selected)
              ? _selected
              : null;
          final automaticIndex = voices.indexWhere((voice) => voice.automatic);
          return ListView(
            shrinkWrap: true,
            children: [
              Text(
                label(
                  'Для звонков. Только голоса, уже установленные на телефоне. Работает без сети.',
                  'For calls. Uses only voices already installed on this phone. Works offline.',
                  'Pour les appels. Seules les voix installées sur ce téléphone sont utilisées, hors ligne.',
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const ValueKey('ada_voice_automatic'),
                contentPadding: EdgeInsets.zero,
                title: Text(label('Автоматически', 'Automatic', 'Automatique')),
                subtitle: automaticIndex < 0
                    ? null
                    : Text(
                        _voiceName(voices[automaticIndex], automaticIndex + 1),
                      ),
                selected: selected == null,
                trailing: selected == null ? const Icon(Icons.check) : null,
                onTap: () => _select(null),
              ),
              if (voices.isEmpty)
                Text(
                  label(
                    'Установленных голосов для этого языка не найдено.',
                    'No installed voices found for this language.',
                    'Aucune voix installée pour cette langue.',
                  ),
                ),
              for (final (index, voice) in voices.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  key: ValueKey('ada_voice_${voice.id}'),
                  selected: selected == voice.id,
                  leading: selected == voice.id
                      ? const Icon(Icons.check)
                      : null,
                  title: Text(_voiceName(voice, index + 1)),
                  subtitle: Text(voice.locale),
                  trailing: SmoothTooltip(
                    message: label('Послушать', 'Listen', 'Écouter'),
                    child: IconButton(
                      key: ValueKey('ada_voice_preview_${voice.id}'),
                      onPressed: () => _preview(voice.id),
                      icon: const Icon(Icons.play_arrow_rounded),
                    ),
                  ),
                  onTap: () => _select(voice.id),
                ),
              if (_saveError)
                Text(
                  label(
                    'Не удалось сохранить выбор.',
                    'Could not save your choice.',
                    'Impossible d’enregistrer le choix.',
                  ),
                ),
              if (_previewError)
                Text(
                  label(
                    'Не удалось воспроизвести пример.',
                    'Could not play the sample.',
                    'Impossible de lire l’extrait.',
                  ),
                ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(label('Готово', 'Done', 'Terminé')),
      ),
    ],
  );
}
