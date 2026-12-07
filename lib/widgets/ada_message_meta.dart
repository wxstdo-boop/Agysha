import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';

/// Дата отправки ответа Ады — только числа, без «сегодня» и названий
/// месяцев. Текущий год не подписываем: «06.12» читается сразу, а
/// «06.12.26» остаётся однозначным для старых сообщений.
String adaSentDateLabel(int ms, {DateTime? now}) {
  final sent = DateTime.fromMillisecondsSinceEpoch(ms);
  final today = now ?? DateTime.now();
  final day = sent.day.toString().padLeft(2, '0');
  final month = sent.month.toString().padLeft(2, '0');
  if (sent.year == today.year) return '$day.$month';
  return '$day.$month.${sent.year.toString().substring(2)}';
}

/// Подпись «Отправлено 06.12» над действиями ответа Ады. Тот же тихий
/// голос, что у чека «Прочитано» под моим сообщением, только со своей
/// стороны. Одна галочка — «отправлено», две у «Прочитано» — статус
/// читается без слов.
class AdaSentStamp extends StatelessWidget {
  final int sentAt;
  final DateTime? now;

  const AdaSentStamp({super.key, required this.sentAt, this.now});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = cs.onSurfaceVariant.withValues(alpha: isDark ? 0.92 : 0.85);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.done_rounded, size: 12, color: muted),
        const SizedBox(width: 3),
        Text(
          '${Translations.t('sentReceipt', context, 'Отправлено')} '
          '${adaSentDateLabel(sentAt, now: now)}',
          style: TextStyle(
            fontSize: 10.5,
            color: muted,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Зелёная «VIP»-таблетка рядом со строкой «Agnes • модель». Полупрозрачная
/// заливка и тонкий кант: знак того, что отвечает свой ключ, без лишнего
/// золотого акцента, который перетягивал взгляд с модели.
class AdaVipBadge extends StatelessWidget {
  const AdaVipBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final green = isDark ? const Color(0xFF8BE28B) : const Color(0xFF2E7D32);
    final fill = isDark ? const Color(0xFF3DDC84) : const Color(0xFF2E7D32);
    return Semantics(
      label: 'VIP',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: fill.withValues(alpha: isDark ? 0.16 : 0.09),
          border: Border.all(color: green.withValues(alpha: 0.42), width: 0.8),
        ),
        child: Text(
          'VIP',
          style: TextStyle(
            fontSize: 7.5,
            height: 1.0,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
            color: green.withValues(alpha: 0.92),
          ),
        ),
      ),
    );
  }
}
