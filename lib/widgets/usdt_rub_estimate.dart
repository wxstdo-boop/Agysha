import 'package:material_ui/material_ui.dart';

import '../services/ton_service.dart';
import 'tilt_surface.dart';

/// Рублёвая подпись баланса на карточке кошелька: примерная стоимость по
/// живому курсу и рядом, в скобках, ориентир по 96 ₽ (коридор 95–97 ₽).
class UsdtRubEstimate extends StatelessWidget {
  const UsdtRubEstimate({
    super.key,
    required this.amount,
    required this.rate,
    this.owner,
  });

  /// Баланс в микро-USDT (1 USDT = 1 000 000).
  final BigInt? amount;

  /// Живой курс USDT → ₽ в копейках, как его отдаёт TonCenter.
  final int? rate;
  final String? owner;

  static String formatRub(int rubles) => rubles.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]} ',
      );

  /// Как раньше форматировалась сумма по живому курсу: рубли и копейки
  /// без знака ₽ (он стоит в конце всей строки).
  static String formatCents(int cents) {
    final coins = (cents % 100).toString().padLeft(2, '0');
    final whole = formatRub(cents ~/ 100);
    return coins == '00' ? whole : '$whole,$coins';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cents = amount == null
        ? null
        : amount == BigInt.zero
        ? BigInt.zero
        : rate == null
        ? null
        : (amount! * BigInt.from(rate!) + BigInt.from(500000)) ~/
              BigInt.from(1000000);
    final rubles = cents != null && cents.isValidInt ? cents.toInt() : null;
    final reference = amount == null ? null : usdtRubles(amount!);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 760),
            curve: Curves.easeInOutSine,
            alignment: Alignment.centerLeft,
            child: KeyedSubtree(
              key: ValueKey(owner),
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 660),
                switchInCurve: const Interval(.26, 1, curve: Curves.easeInOutSine),
                switchOutCurve: const Interval(.45, 1, curve: Curves.easeInOutSine),
                layoutBuilder: (current, old) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (old.isNotEmpty)
                      Positioned(
                        left: 0,
                        child: ExcludeSemantics(child: old.last),
                      ),
                    ?current,
                  ],
                ),
                child: rubles == null
                    ? const TiltLabel(
                        key: ValueKey('missing_rubles'),
                        stable: true,
                        child: Text('—'),
                      )
                    : TweenAnimationBuilder<int>(
                        key: ValueKey(owner),
                        tween: IntTween(begin: rubles, end: rubles),
                        duration: Duration(
                          milliseconds:
                              MediaQuery.disableAnimationsOf(context) ? 0 : 880,
                        ),
                        curve: Curves.easeInOutSine,
                        builder: (_, value, _) => Text(
                          '≈ ${formatCents(value)}',
                          key: const ValueKey('rub_equivalent'),
                        ),
                      ),
              ),
            ),
          ),
          if (reference != null)
            TiltLabel(
              stable: true,
              child: Text(
                ' (${formatRub(reference)} по $usdtReferenceRubRate)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: .68),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          const TiltLabel(stable: true, child: Text(' / 50 000 ₽')),
        ],
      ),
    );
  }
}
