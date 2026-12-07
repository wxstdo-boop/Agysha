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

/// Золотая «VIP»-таблетка рядом со строкой «Agnes • модель». Полупрозрачная
/// заливка, тонкий кант и мягкое свечение: знак того, что отвечает свой
/// ключ, а не бесплатный пул.
class AdaVipBadge extends StatelessWidget {
  const AdaVipBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = isDark ? const Color(0xFFFFD98A) : const Color(0xFFA9760B);
    final fill = isDark ? const Color(0xFFFFC94D) : const Color(0xFFD4A017);
    return Semantics(
      label: 'VIP',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              fill.withValues(alpha: isDark ? 0.26 : 0.18),
              gold.withValues(alpha: isDark ? 0.12 : 0.08),
            ],
          ),
          border: Border.all(color: gold.withValues(alpha: 0.62), width: 0.9),
          boxShadow: [
            BoxShadow(
              color: gold.withValues(alpha: isDark ? 0.20 : 0.12),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          'VIP',
          style: TextStyle(
            fontSize: 8.5,
            height: 1.0,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: gold,
            shadows: [
              Shadow(color: gold.withValues(alpha: 0.35), blurRadius: 4),
            ],
          ),
        ),
      ),
    );
  }
}
