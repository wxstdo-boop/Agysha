part of 'settings_screen.dart';

/// Верх настроек: переключатель проверок реальности, предупреждение о разрешениях.
extension _SettingsSectionTop on _SettingsScreenState {
  Widget _compactOptimizeTile(BuildContext context, ThemeData theme) {
    final on = _optimize;
    return _settingsCardMotion(
      _CompactToggle(
        on: on,
        title: Translations.t('reduceMotion', context),
        icon: Icons.speed_rounded,
        onChanged: _setOptimize,
        onLongPress: () => _openPerformance(context),
      ),
    );
  }

  void _openPerformance(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'PerfPanelScreen'),
        transitionDuration: const Duration(milliseconds: 390),
        reverseTransitionDuration: const Duration(milliseconds: 310),
        pageBuilder: (_, _, _) => const BackPreview(child: PerfPanelScreen()),
        transitionsBuilder: (_, animation, _, child) {
          final eased = animation.drive(CurveTween(curve: Curves.easeOutCubic));
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(.08, 0),
              end: Offset.zero,
            ).animate(eased),
            child: FadeTransition(
              opacity: eased,
              child: RepaintBoundary(child: child),
            ),
          );
        },
      ),
    );
  }

  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsTopSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) => <Widget>[
    // Верхние две плашки — одной строкой: два компактных прямоугольника,
    // только названия (без описаний). Высота выравнивается по большей.
    _searchable(
      const [
        'проверки реальности',
        'рп',
        'reality check',
        'rc',
        'плавность',
        'недостающая переменная',
        'оптимизация',
        'анимации',
        'движение',
        'reduce motion',
        'performance',
        'motion',
      ],
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: _RealityCheckToggleCard(compact: true)),
            const SizedBox(width: 10),
            Expanded(child: _compactOptimizeTile(context, theme)),
          ],
        ),
      ),
    ),
    const SizedBox(height: 8),
    _searchable(
      const [
        'тема',
        'оформление',
        'обои',
        'стиль',
        'it-шник',
        'резидент',
        'cyber',
        'cyberpsycho',
        'cyberpsycho resident',
        'recyberpsychos',
        'theme',
        'appearance',
        'palette',
      ],
      Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TiltLabel(
                stable: true,
                child: Text(
                  Translations.themeOf(context),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // «IT-шник» — отдельная кнопка под барабаном, а не его камора:
              // пока тема включена, барабан не показываем вовсе, чтобы он не
              // подсвечивал чужую камору как выбранную.
              if (SettingsService.exclusiveThemeKeys.contains(
                appState.themeKey,
              ))
                _ItshnikCarouselPause(themeKey: appState.themeKey)
              else
                _buildThemeCarousel(context),
              const SizedBox(height: 14),
              // Две эксклюзивные темы — одной строкой: 3D-карточки рядом,
              // «Новый год» из эксклюзивных тем убран.
              _buildExclusiveThemesRow(context, appState),
              if (appState.themeKey == ItshnikPalette.key) ...[
                const SizedBox(height: 14),
                _buildItshnikStylePanel(context, appState),
              ],
              // «RECYBERPSYCHOS» — свои варианты вида и обои, включая
              // неоновый Night City, отдельно для каждого стиля.
              if (appState.themeKey == ResidentPalette.key ||
                  appState.themeKey == CyberPalette.key) ...[
                const SizedBox(height: 14),
                _buildStyleVariantPanel(context, appState, appState.themeKey),
              ],
            ],
          ),
        ),
      ),
    ),

    // Проверяем статус уведомлений — если false и предупреждение не скрыто, показываем карточку.
    // На web статус уведомлений не определить (всегда true), поэтому карточку
    // показываем тоже — иначе «Сбросить предупреждения» не даёт видимого результата.
    if (kIsWeb ||
        _notificationsEnabled == false ||
        _notificationsEnabled == null)
      // AnimatedSize + AnimatedSwitcher: карточка плавно исчезает
      // (fade + сворачивание высоты) при нажатии «Выдать».
      AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: _permissionWarningDismissed
              ? const SizedBox.shrink(key: ValueKey('warn_hidden'))
              : _buildPermissionWarning(context),
        ),
      ),
    _searchable(
      const ['язык', 'перевод', 'локализация', 'language', 'locale'],
      Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TiltLabel(
                stable: true,
                child: Text(
                  Translations.languageOf(context),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Своё «выпадающее» меню вместо DropdownButton: появляется
              // мелким квадратом и плавно растёт в полный рост (scale +
              // fade), по бокам урезано — компактный квадрат со скруглёнными
              // углами, как просил.
              // Плитка языка зажимается и наклоняется к пальцу, как карточки
              // барабана: раньше она «не отвечала» на нажатие вообще.
              PressScale(
                pressedScale: 0.965,
                enableTilt: true,
                maxTiltAngle: .15,
                softTilt: true,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTapDown: (d) => _pickerTapOrigin = d.globalPosition,
                    onTap: () => _showLanguageMenu(
                      context,
                      appState,
                      _pickerTapOrigin ??
                          MediaQuery.sizeOf(context).center(Offset.zero),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.3),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                      child: Row(
                        children: [
                          const _ThemedSettingIcon(
                            Icons.language,
                            glyph: _LanguageMark(size: 18),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TiltLabel(
                                stable: true,
                                child: Text(
                                  _languageLabel(
                                    context,
                                    appState.languageCode,
                                  ),
                                  style: theme.textTheme.bodyLarge,
                                ),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.expand_more,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}
