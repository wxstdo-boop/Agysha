part of 'settings_screen.dart';

/// Внешний вид: темы, язык, шрифт, «О приложении» и ссылки.
extension _SettingsSectionLook on _SettingsScreenState {
  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsLookSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) {
    // Плашки карточки «О приложении» (Заметки о патче, GitHub,
    // GitFlic, GitLab) с круглыми фонами, мягким зажатием и моментальным откликом.
    Widget buildLinkTile({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool isUnderline = true,
      Widget? trailing,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: PressScale(
          pressedScale: 0.98,
          enableTilt: true,
          duration: const Duration(milliseconds: 240),
          releaseDuration: const Duration(milliseconds: 220),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.16 : 0.22,
              ),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.14 : 0.20,
                ),
                width: 1.5,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                splashColor: theme.colorScheme.primary.withValues(alpha: 0.20),
                highlightColor: theme.colorScheme.primary.withValues(
                  alpha: 0.14,
                ),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      _ThemedSettingIcon(icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TiltLabel(stable: true,
                          child: Text(
                            label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.glassText,
                              fontWeight: FontWeight.w700,
                              decorationColor: theme.colorScheme.glassText,
                              decorationThickness: 1.65,
                              decoration: isUnderline
                                  ? TextDecoration.underline
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return <Widget>[
      const SizedBox(height: 8),
      _searchable(
        [
          'о приложении', 'версия', 'about', 'version', 'лицензия', 'agysha',
          'github', 'gitlab', 'gitflic', 'обновления', 'патчи',
          Translations.t('patchNotes', context),
        ],
      Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
        elevation: 0,
        color: theme.colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TiltLabel(stable: true, child: Text(
                Translations.aboutOf(context),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              )),
              const SizedBox(height: 12),
              // «Agysha FOSS» — приписку FOSS выделяем розовым,
              // как она была на сплэше.
              Text.rich(
                TextSpan(
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                  children: [
                    const TextSpan(text: 'Agysha '),
                    const TextSpan(
                      text: 'FOSS',
                      style: TextStyle(
                        color: Color(0xFFF06292),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              // Номер версии — пасхалка: держим палец → конфетти в цветах
              // темы + тост. GestureDetector без ripple, чтобы не портить
              // «информационный» вид строки.
              // Версия (долгое нажатие — пасхалка) и рядом полупрозрачная
              // таблетка «Проверить обновления».
              Row(
                children: [
                  GestureDetector(
                    onLongPress: _onVersionLongPress,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: TiltLabel(stable: true, child: Text(
                        // Версия — из установленного APK (Android) или из
                        // pubspec (web/десктоп). Раньше здесь стояла
                        // захардкоженная «1.3», и приложение на 1.6.72
                        // показывало пользователю старую версию.
                        'v${AppVersion.current}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )),
                    ),
                  ),
                  // «beta» — СТРОКОЙ рядом с версией: канал сборки читается
                  // в одном месте с номером, а название «Agysha FOSS»
                  // остаётся чистым.
                  const SizedBox(width: 6),
                  // Канал сборки — в одной строке с версией.
                  TiltLabel(stable: true, child: Text(
                    'beta',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.62,
                      ),
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  )),
                  const Spacer(),
                ],
              ),
              const SizedBox(height: 16),
              buildLinkTile(
                icon: Icons.history_outlined,
                label: Translations.t('patchNotes', context),
                onTap: _openChangelog,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    if (kSelfUpdateEnabled) ...[
                      const SizedBox(width: 8),
                      const UpdatePill(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 2),
              buildLinkTile(
                icon: Icons.code,
                label: 'GitHub',
                onTap: () => _openGitHub(),
                trailing: Container(
                  padding: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        theme.colorScheme.primary.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.60
                              : 0.45,
                        ),
                        theme.colorScheme.primary.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.12
                              : 0.10,
                        ),
                        theme.colorScheme.tertiary.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.48
                              : 0.30,
                        ),
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withValues(
                        alpha: theme.brightness == Brightness.dark
                            ? 0.72
                            : 0.78,
                      ),
                      borderRadius: BorderRadius.circular(998),
                    ),
                    child: TiltLabel(stable: true, child: Text(
                      'Recommended',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    )),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              buildLinkTile(
                icon: Icons.account_tree,
                label: 'GitFlic',
                onTap: () => _openLink(
                  'https://gitflic.ru/project/wetcorporation/agysha',
                ),
              ),
              const SizedBox(height: 2),
              buildLinkTile(
                icon: Icons.merge,
                label: 'GitLab',
                onTap: _openGitLab,
              ),
            ],
          ),
        ),
      ),
        ),
      const SizedBox(height: 8),
      _searchable(
        [Translations.t('aboutAuthorTitle', context), 'автор', 'author'],
      Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
        elevation: 0,
        color: theme.colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _ThemedSettingIcon(
                    Icons.person_outline,
                    dimension: 32,
                    glyphSize: 18,
                  ),
                  const SizedBox(width: 10),
                  TiltLabel(stable: true, child: Text(
                    Translations.t('aboutAuthorTitle', context),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.15,
                    ),
                  )),
                ],
              ),
              const SizedBox(height: 14),
              _CtaButton(
                label: Translations.t('visitellaName', context, 'Visitella'),
                icon: Icons.rocket_launch_outlined,
                // Вид Visitella: графитовый градиент. В тёмной теме держим
                // тот же графит, что и на светлой, только чуть поднятый:
                // прежний белёсый верх выцветал на тёмной карточке, и кнопка
                // выглядела «вымытой» по сравнению со светлой темой.
                // Ещё прозрачнее: кнопка читается как матовое стекло,
                // сквозь неё видно карточку, а подпись не «кричит».
                gradient: theme.brightness == Brightness.dark
                    ? const [
                        Color(0x8C5A5F69),
                        Color(0x7A2E3036),
                        Color(0x6615161A),
                      ]
                    : const [
                        Color(0x8C525760),
                        Color(0x7A2A2C31),
                        Color(0x66121316),
                      ],
                glow: theme.brightness == Brightness.dark
                    ? const Color(0xFF7D8494)
                    : const Color(0xFF2A2C31),
                onTap: () => _openLink('https://mutilated.pages.dev/#top'),
              ),
              const SizedBox(height: 8),
              TiltLabel(stable: true, child: Text(
                Translations.t(
                  'visitellaDesc',
                  context,
                  'Projects, games, news',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              )),
            ],
          ),
        ),
      ),
        ),
      const SizedBox(height: 8),
      _searchable(
        const ['поддержка', 'visitella', 'support', 'разработчик', 'донат'],
      Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
        elevation: 0,
        color: theme.colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _ThemedSettingIcon(
                    Icons.volunteer_activism_outlined,
                    color: Color(0xFFE91E63),
                    dimension: 34,
                    glyphSize: 19,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TiltLabel(stable: true, child: Text(
                      Translations.t(
                        'supportAuthorTitle',
                        context,
                        'Support the author',
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.15,
                      ),
                    )),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TiltLabel(stable: true, child: Text(
                Translations.t(
                  'supportAuthorBody',
                  context,
                  'If this app helps you, you can thank the developer with a small donation.',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              )),
              const SizedBox(height: 14),
              // Кнопка «Поддержать»: открывает снизу окно с выбором способа
              // оплаты — CloudTips, Boosty (и др.). Внутри окна — крупные
              // градиентные кнопки, каждая открывает свою страницу.
              _CtaButton(
                label: Translations.t('support', context, 'Support'),
                icon: Icons.favorite,
                // Тёплый винный градиент вместо «кроваво-красного»: алый
                // верх бил по глазам, особенно на тёмной теме. Здесь
                // приглушённый розово-винный верх и глубокий бордо.
                // Полупрозрачный красный вместо бордового: бордо с
                // коричневым верхом выглядело грязно. Здесь чистый алый
                // с прозрачностью — кнопка читается как стекло с красным
                // соком, сквозь неё видно карточку.
                gradient: theme.brightness == Brightness.dark
                    ? const [
                        Color(0xE6EC4560),
                        Color(0xD9C41E3E),
                        Color(0xCC8A0F26),
                      ]
                    : const [
                        Color(0xE6F04E67),
                        Color(0xD9CC2240),
                        Color(0xCC9E1229),
                      ],
                glow: const Color(0xFFD42A45),
                onTap: _showSupportSheet,
              ),
            ],
          ),
        ),
      ),
        ),
    ];
  }
}
