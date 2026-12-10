import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/ada_voice_service.dart';

/// Installs the single selected local voice, not another voice picker.
class AdaVoicePackTile extends StatefulWidget {
  const AdaVoicePackTile({super.key});

  @override
  State<AdaVoicePackTile> createState() => _AdaVoicePackTileState();
}

class _AdaVoicePackTileState extends State<AdaVoicePackTile> {
  final _voice = AdaVoiceService.instance;
  AdaLocalVoicePack? _status;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final status = await _voice.voicePackStatus();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _change({required bool remove}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final changed = remove
        ? await _voice.removeVoicePack()
        : await _voice.installVoicePack();
    final status = await _voice.voicePackStatus();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = !changed;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null || status == AdaLocalVoicePack.unavailable) {
      return const SizedBox.shrink();
    }
    final installed = status == AdaLocalVoicePack.installed;
    final css = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            Translations.t('adaVoiceALabel', context),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            Translations.t(
              _busy
                  ? 'adaVoiceAWorking'
                  : installed
                  ? 'adaVoiceAInstalled'
                  : 'adaVoiceAAvailable',
              context,
            ),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: css.onSurfaceVariant),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            ),
          if (_failed)
            Text(
              Translations.t('adaVoiceAError', context),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: css.error),
            ),
          const SizedBox(height: 5),
          OutlinedButton.icon(
            key: ValueKey(
              installed ? 'ada_voice_pack_remove' : 'ada_voice_pack_install',
            ),
            onPressed: _busy ? null : () => _change(remove: installed),
            label: Text(
              Translations.t(
                installed ? 'adaVoiceARemove' : 'adaVoiceAInstall',
                context,
              ),
            ),
            icon: Icon(
              installed ? Icons.delete_outline : Icons.file_download_outlined,
            ),
          ),
        ],
      ),
    );
  }
}
