import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Подпись тестеров в самом низу настроек: полупрозрачный текст, под ним
/// в одну строку лицензия MIT и кнопка «• Agysha» (скрытый вход в
/// dev-режим), снизу короткая красноватая полоса. Живёт последним
/// элементом списка — не мешает карточкам и не теряется в пустоте.
class CreditsFooter extends StatelessWidget {
  const CreditsFooter({super.key, this.onAgyshaTap});

  static const String names = 'Лара Понд, Kokos, Grok Premium';

  /// Нажатие на «• Agysha»: открывает тот же диалог dev-режима, что
  /// раньше висел текстом в карточке данных.
  final VoidCallback? onAgyshaTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Тёплый красный, а не чистый primary: подпись должна читаться как
    // акцентная, но не спорить с кнопками раздела.
    final accent = dark ? const Color(0xFFFF5566) : const Color(0xFFC2163A);
    final label = Translations.t('creditsTesters', context, 'тестеры');
    final labelStyle = TextStyle(
      fontSize: 7.5,
      height: 1.0,
      fontWeight: FontWeight.w700,
      letterSpacing: 2.2,
      color: cs.onSurfaceVariant.withValues(alpha: dark ? 0.34 : 0.32),
    );
    final namesStyle = TextStyle(
      fontSize: 11.0,
      height: 1.0,
      fontWeight: FontWeight.w600,
      fontStyle: FontStyle.italic,
      letterSpacing: 0.2,
      color: cs.onSurface.withValues(alpha: dark ? 0.46 : 0.42),
    );
    final licenseStyle = TextStyle(
      fontSize: 8.5,
      height: 1.0,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.8,
      color: cs.onSurfaceVariant.withValues(alpha: dark ? 0.34 : 0.32),
    );
    return Semantics(
      container: true,
      label: '$label: $names',
      child: Padding(
        padding: const EdgeInsets.only(
          top: 10,
          bottom: 22,
          left: 18,
          right: 18,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Эмодзи-семейка слева от подписи с небольшим зазором: не
            // заезжает на первую букву «Т».
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '👪',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(fontSize: 9.0, height: 1.0),
                ),
                const SizedBox(width: 3),
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              names,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: namesStyle,
            ),
            const SizedBox(height: 10),
            // Лицензия и «• Agysha» — в одну строку над красной полосой.
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    Translations.t('license', context),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: licenseStyle,
                  ),
                ),
                const SizedBox(width: 12),
                // «• Agysha» — кнопка со скрытым входом в dev-режим: та же
                // отдача, что у остальных (вдавливание, мягкий наклон и едва
                // заметное пятно со скруглением, равным InkWell).
                PressScale(
                  pressedScale: 0.9,
                  maxTiltAngle: 0.12,
                  pressTint: cs.onSurfaceVariant,
                  pressTintRadius: BorderRadius.circular(8),
                  pressTintStrength: 0.08,
                  child: InkWell(
                    onTap: onAgyshaTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 6,
                      ),
                      child: TiltLabel(
                        child: Text(
                          '• Agysha',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            // Короткая полоса, ровного тона: только намёк на красный,
            // замыкает подпись снизу.
            Container(
              width: 84,
              height: 1.0,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(1),
                color: accent.withValues(alpha: dark ? 0.20 : 0.16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
