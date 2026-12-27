import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/snackbar.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

class WalletHelp extends StatelessWidget {
  const WalletHelp({super.key});

  static const _sections = [
    (
      'Начните с причины ограничения',
      'Свяжитесь с банком и попросите объяснить, что именно произошло: вам отказали в переводе, заблокировали карту или ограничили доступ к счёту? Попросите письменный ответ с основанием, датой операции и списком необходимых документов.',
    ),
    (
      'Если вы торговали на криптобирже',
      'Соберите историю сделок и выписки из банка и с биржи. По каждой спорной операции укажите её номер, дату, сумму и источник денег. Если был перевод в блокчейне, приложите идентификатор транзакции.\n\nЕсли данные плательщика не совпали с ордером, честно опишите ситуацию. Сохраните переписку и обращения в поддержку биржи. Не подделывайте документы.',
    ),
    (
      '115-ФЗ • отказ в операции',
      'Объясните банку, за что вы получили или отправили деньги, и передайте документы через официальный канал. Попросите пересмотреть решение. Сохраните подтверждение приёма заявления.\n\nНа пересмотр отказа в операции у банка есть 7 рабочих дней. Если вам снова отказали, можно обжаловать решение в Межведомственной комиссии при Банке России. Приложите ответ банка и подтверждающие документы.',
    ),
    (
      '161-ФЗ • сведения в базе Банка России',
      'Если ваши реквизиты попали в базу мошеннических переводов и вы считаете это ошибкой, подайте заявление через свой банк или интернет-приёмную Банка России. Укажите запрошенные данные и объясните ситуацию, приложив подтверждения.\n\nБанк России принимает решение в течение 15 рабочих дней с регистрации заявления. Если ограничен только один перевод, уточните у банка, как подтвердить операцию.',
    ),
    (
      'Берегите свои данные',
      'Никому не сообщайте пароли, коды из СМС, приватные ключи или сид-фразу. Не переводите спорные деньги на другие реквизиты по просьбе незнакомца. Обсудите возврат с банком и биржей. Решение по каждому обращению принимается индивидуально.',
    ),
  ];

  static const _sources = [
    (
      'Отказ в операции по 115-ФЗ',
      'https://www.cbr.ru/protection_rights/rassmotrenie-obrascheniy-potrebiteley-finansovykh-uslug/',
    ),
    (
      'Обжалование ограничения по 161-ФЗ',
      'https://www.cbr.ru/contactBR/161-FZ/',
    ),
    ('Интернет-приёмная Банка России', 'https://www.cbr.ru/Reception/'),
  ];

  Future<void> _open(BuildContext context, String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (context.mounted) {
      showBeautifulSnackBar(context, message: 'Не удалось открыть страницу');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(17, 18, 17, 22),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        Row(
          children: [
            Icon(Icons.help_outline_rounded, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Как снять 115 и 161?',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        for (final section in _sections) ...[
          const SizedBox(height: 18),
          Text(
            section.$1,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            section.$2,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.42),
          ),
        ],
        const SizedBox(height: 14),
        for (final source in _sources)
          PressScale(
            scrollAxis: Axis.vertical,
            enableTilt: true,
            softTilt: true,
            samplingQuality: FilterQuality.high,
            child: TextButton.icon(
              onPressed: () => _open(context, source.$2),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: TiltLabel(
                child: Text(
                  source.$1,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
