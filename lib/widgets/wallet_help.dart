import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/snackbar.dart';
import '../utils/design_tokens.dart';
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
      'ОЗОН Банк • как ответить на запрос',
      'Откройте запрос в банковском разделе Ozon. Уточните, какие операции вызвали вопросы, срок ответа и куда безопасно загрузить документы. Если вход закрыт, позвоните в банк по номеру из реестра Банка России +7 (495) 215-24-08.\n\nЕсли деньги пришли от продаж на площадке, сопоставьте поступления с отчётами о продажах и выплатах, приложите выписку. Если это возврат за покупку, приложите чек и сведения о возврате. Сохраните номер обращения.',
    ),
    (
      'ВБ Банк • как запросить пересмотр',
      'Уточните, ограничен ли доступ к профилю Wildberries или операция по счёту ВБ Банка. По банковской операции обратитесь в ВБ Банк. Телефон для физических лиц по реестру Банка России 8 800 770-77-70. Запросите основание, перечень документов и защищённый канал передачи.\n\nДля перевода между своими счетами приложите выписки из обоих банков. Для выплаты продавцу приложите отчёт Wildberries и поясните, как рассчитана сумма. При отказе в операции прямо попросите пересмотреть отказ по 115-ФЗ и выдать письменный ответ.',
    ),
    (
      'Важно о сроках',
      'Семь рабочих дней относятся к рассмотрению документов по отказу в операции. Ограничение онлайн-доступа или запрос документов сами по себе не означают такой отказ. Универсальной безопасной суммы P2P нет. Снятие ограничения не гарантировано.',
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
              color: theme.colorScheme.cardAccentInk,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            section.$2,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.42),
          ),
          if (section == _sections[1]) ...[
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: theme.colorScheme.primary.withValues(alpha: .075),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: theme.colorScheme.primary.withValues(alpha: .23),
                    width: 1.5,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          color: theme.colorScheme.cardAccentInk,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Как не попасть в «чёрный треугольник» P2P',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Мошенник открывает у вас сделку и даёт ваши реквизиты другому человеку, например покупателю товара. Деньги приходят от покупателя, а криптовалюту забирает мошенник. Потом покупатель обращается в банк, и в переводе видны ваши реквизиты.\n\n'
                      'Перед сделкой сверьте имя владельца счёта с именем участника на площадке. Проверяйте поступление в своём банке. Скриншот или сообщение об оплате легко подделать.\n\n'
                      'Если платит другой человек или вас просят перевести деньги на чужую карту, остановитесь. Не отпускайте криптовалюту и не возвращайте деньги по присланным реквизитам. Откройте спор на площадке, сохраните ордер, переписку и выписку. Если деньги уже пришли, сообщите банку и согласуйте возврат через него.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.42,
                        color: theme.colorScheme.glassText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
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
                stable: true,
                child: Text(
                  source.$1,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.readableInk(
                      theme.colorScheme.primary.withValues(alpha: .77),
                      theme.colorScheme.surfaceContainerLow,
                    ),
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
