import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// The free provider summary shown under Ada’s API key field.
class AdaFreeProvidersCard extends StatelessWidget {
  const AdaFreeProvidersCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PressScale(
      liquidCard: true,
      pressedOpacity: 1.0,
      child: Container(
        key: const ValueKey('ada_free_card'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.35,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TiltLabel(
                    stable: true,
                    child: Text(
                      Translations.t(
                        'adaFreeProviders',
                        context,
                        'Бесплатно, без ключа',
                      ),
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(height: 2),
                  TiltLabel(
                    stable: true,
                    child: Text(
                      Translations.t(
                        'adaFreeProvidersDesc',
                        context,
                        'Kilo, Pollinations и AI Horde '
                            'отвечают без всякого ключа.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 1),
                  TiltLabel(
                    stable: true,
                    child: Text(
                      Translations.t('adaProviderPrivacy', context),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: .84,
                        ),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
