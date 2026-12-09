import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/motion_prefs.dart';

/// День, месяц и полный год отправки по локальному времени.
String adaSentDateLabel(int ms) {
  final sent = DateTime.fromMillisecondsSinceEpoch(ms);
  final day = sent.day.toString().padLeft(2, '0');
  final month = sent.month.toString().padLeft(2, '0');
  final year = sent.year.toString().padLeft(4, '0');
  return '$day.$month.$year';
}

/// Подпись «Отправлено 06.12.2026» над действиями ответа Ады. Тот же тихий
/// голос, что у чека «Прочитано» под моим сообщением, только со своей
/// стороны. Одна галочка — «отправлено», две у «Прочитано» — статус
/// читается без слов.
class AdaSentStamp extends StatelessWidget {
  final int sentAt;

  const AdaSentStamp({super.key, required this.sentAt});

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
          '${adaSentDateLabel(sentAt)}',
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

/// Меняет прозрачность и высоту вместе, чтобы отметка не толкала ленту
/// одним кадром. Уже прочитанная история рисуется сразу.
class AdaReceiptReveal extends StatelessWidget {
  final bool visible;
  final Widget child;

  const AdaReceiptReveal({
    super.key,
    required this.visible,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return visible ? child : const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: visible ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeInOutCubic,
      child: child,
      builder: (context, progress, child) => ClipRect(
        child: Align(
          alignment: AlignmentDirectional.topEnd,
          widthFactor: 1,
          heightFactor: progress,
          child: ExcludeSemantics(
            excluding: !visible || progress == 0,
            child: Opacity(opacity: progress, child: child),
          ),
        ),
      ),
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
          color: fill.withValues(alpha: isDark ? 0.025 : 0.015),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              green.withValues(alpha: isDark ? 0.13 : 0.075),
              fill.withValues(alpha: isDark ? 0.035 : 0.02),
            ],
          ),
          border: Border.all(color: green.withValues(alpha: 0.36), width: 0.8),
          boxShadow: [
            BoxShadow(
              color: fill.withValues(alpha: isDark ? 0.11 : 0.08),
              blurRadius: 3,
              offset: const Offset(0, 1.2),
            ),
          ],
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
