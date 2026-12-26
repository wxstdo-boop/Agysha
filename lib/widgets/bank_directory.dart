import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/bank_directory_data.dart';
import '../utils/context_menu.dart';
import '../utils/design_tokens.dart';
import '../utils/snackbar.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Read-only reference. It is not a payment provider or bank selector.
class BankDirectorySection extends StatelessWidget {
  const BankDirectorySection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Список банков',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: Spacing.sm),
        PressScale(
          pressedScale: .97,
          duration: const Duration(milliseconds: 220),
          releaseDuration: const Duration(milliseconds: 380),
          scrollAxis: Axis.vertical,
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.account_balance_rounded),
              title: TiltLabel(
                child: Text('Действующих банков: ${licensedBankNames.length}'),
              ),
              subtitle: const TiltLabel(
                child: Text('Реестр ЦБ · $bankDirectoryAsOf'),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const BankDirectoryScreen(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class BankDirectoryScreen extends StatefulWidget {
  const BankDirectoryScreen({super.key});

  @override
  State<BankDirectoryScreen> createState() => _BankDirectoryScreenState();
}

String _normalize(String input) =>
    input.trim().toLowerCase().replaceAll('ё', 'е');

List<String> searchLicensedBanks(String query) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return licensedBankNames;
  return licensedBankNames
      .where((name) => _normalize(name).contains(normalized))
      .toList(growable: false);
}

class _BankDirectoryScreenState extends State<BankDirectoryScreen> {
  List<String> _matches = licensedBankNames;

  Future<void> _openRegistry() async {
    bool opened;
    try {
      opened = await launchUrl(
        Uri.parse(bankDirectorySource),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      showBeautifulSnackBar(
        context,
        message: 'Не удалось открыть реестр Банка России',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Список банков')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Банки с действующей лицензией · ${licensedBankNames.length}',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: Spacing.xs),
                    Text(
                      'Снимок реестра Банка России на $bankDirectoryAsOf. '
                      'Небанковские организации исключены. Список не подтверждает '
                      'доступность СБП или других услуг.',
                      style: theme.textTheme.bodySmall,
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _openRegistry,
                        child: const Text('Актуальный реестр Банка России'),
                      ),
                    ),
                    TextField(
                      contextMenuBuilder: minimalContextMenuBuilder,
                      onChanged: (value) => setState(() {
                        _matches = searchLicensedBanks(value);
                      }),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        labelText: 'Поиск по названию',
                      ),
                    ),
                    const SizedBox(height: Spacing.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text('Найдено: ${_matches.length}'),
                    ),
                    const SizedBox(height: Spacing.sm),
                  ],
                ),
              ),
              if (_matches.isEmpty)
                const SliverToBoxAdapter(
                  child: Center(child: Text('Ничего не найдено')),
                )
              else
                SliverList.separated(
                  itemCount: _matches.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) => ListTile(
                    key: ValueKey(_matches[index]),
                    title: Text(_matches[index]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
