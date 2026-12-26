import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/snackbar.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

class WalletHelp extends StatelessWidget {
  const WalletHelp({super.key});

  static const _sections = [
    (
      'Сначала узнайте причину',
      'Попросите банк письменно указать основание, дату, номер операции и перечень нужных документов. Уточните, что ограничено — один перевод, карта или доступ к счёту. Порядок пересмотра зависит от причины.',
    ),
    (
      'Если вы торговали на криптобирже',
      'Скачайте историю ордеров и выписку с биржи. Для каждой спорной сделки сопоставьте номер ордера, сумму, время, способ оплаты и банковскую выписку. Приложите подтверждение владения аккаунтом и происхождения денег. Для перевода в блокчейне укажите идентификатор транзакции.\n\nЕсли имя плательщика отличается от данных в ордере, укажите это в объяснении и обратитесь в поддержку биржи. Сохраните переписку и номер обращения.',
    ),
    (
      '115-ФЗ · отказ в операции',
      'Передайте пояснение об экономическом смысле сделки и документы через официальный канал банка. Попросите пересмотреть отказ и сохраните подтверждение приёма.\n\nПри пересмотре отказа в операции банк рассматривает документы в течение 7 рабочих дней. Если банк сообщил, что основания устранить не удалось, можно обратиться в Межведомственную комиссию при Банке России. Приложите ответ банка и подтверждающие документы.',
    ),
    (
      '161-ФЗ · сведения в базе Банка России',
      'Если банк подтвердил включение реквизитов в базу мошеннических операций и вы считаете это ошибкой, подайте заявление об исключении сведений через обслуживающий банк или интернет-приёмную Банка России. Выберите «Информационная безопасность» и соответствующую тему.\n\nУкажите запрошенные в форме сведения, объясните происхождение переводов и приложите документы по ордерам. Банк России рассматривает заявление в течение 15 рабочих дней. Если приостановлен только один перевод, уточните у банка способ подтверждения операции.',
    ),
    (
      'Защитите свои данные',
      'Не передавайте пароли, коды из СМС, приватные ключи или сид-фразу. Не отправляйте спорный платёж на другие реквизиты по просьбе незнакомца. Обсудите возврат с банком и биржей. Решение принимается индивидуально.',
    ),
  ];

  static const _sources = [
    (
      'Об отказах по 115-ФЗ · Финкульт',
      'https://fincult.info/article/zablokirovali-schet-po-115-fz-chto-delat/',
    ),
    (
      'О блокировке карт · Банк России',
      'https://www.cbr.ru/faq/information_security/blokirovka-kart/',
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
            child: TextButton.icon(
              onPressed: () => _open(context, source.$2),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: TiltLabel(child: Text(source.$1)),
            ),
          ),
      ],
    );
  }
}
