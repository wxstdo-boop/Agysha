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

/// Подпись «Доставлено голубиной почтой 🕊️ 06.12.2026» над действиями ответа Ады. Тот же тихий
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
        Flexible(
          child: Text(
            '${Translations.t('sentReceipt', context, 'Доставлено голубиной почтой 🕊️')} '
            '${adaSentDateLabel(sentAt)}',
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 10.5,
              color: muted,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Меняет прозрачность и высоту вместе, чтобы отметка не толкала ленту
/// одним кадром. Уже прочитанная история рисуется сразу.
class AdaReceiptReveal extends StatefulWidget {
  final bool visible;
  final bool enter;
  final Widget child;

  const AdaReceiptReveal({
    super.key,
    required this.visible,
    this.enter = false,
    required this.child,
  });

  @override
  State<AdaReceiptReveal> createState() => _AdaReceiptRevealState();
}

class _AdaReceiptRevealState extends State<AdaReceiptReveal> {
  // Retain the time until the complete receipt has faded out.
  late Widget _receipt = widget.child;

  @override
  void didUpdateWidget(AdaReceiptReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible) _receipt = widget.child;
  }

  @override
  Widget build(BuildContext context) {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return widget.visible ? widget.child : const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: widget.enter ? 0.0 : null,
        end: widget.visible ? 1.0 : 0.0,
      ),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeInOutSine,
      child: RepaintBoundary(child: _receipt),
      builder: (context, progress, child) => Align(
        alignment: AlignmentDirectional.bottomEnd,
        widthFactor: 1,
        heightFactor: progress,
        child: ExcludeSemantics(
          excluding: !widget.visible || progress == 0,
          child: Opacity(opacity: progress, child: child),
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
    final green = isDark ? const Color(0xFFA8EAB6) : const Color(0xFF12451D);
    final fill = isDark ? const Color(0xFF3DDC84) : const Color(0xFF2E7D32);
    return Semantics(
      label: 'VIP',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: fill.withValues(alpha: isDark ? 0.012 : 0.009),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              green.withValues(alpha: isDark ? 0.11 : 0.065),
              fill.withValues(alpha: isDark ? 0.038 : 0.025),
              fill.withValues(alpha: isDark ? 0.018 : 0.012),
            ],
            stops: const [0, 0.32, 1],
          ),
          border: Border.all(color: green.withValues(alpha: 0.24), width: 0.7),
          boxShadow: [
            BoxShadow(
              color: fill.withValues(alpha: isDark ? 0.10 : 0.06),
              blurRadius: 4,
              offset: const Offset(0, 1.2),
            ),
          ],
        ),
        child: Text(
          'VIP',
          style: TextStyle(
            fontSize: 8,
            height: 1.0,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: green.withValues(alpha: isDark ? 0.70 : 0.76),
          ),
        ),
      ),
    );
  }
}
