part of 'settings_screen.dart';

/// Верх настроек: переключатель проверок реальности, предупреждение о разрешениях.
extension _SettingsSectionTop on _SettingsScreenState {
  void _openPerformance(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'PerfPanelScreen'),
        builder: (_) => const PerfPanelScreen(),
      ),
    );
  }

  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsTopSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) => <Widget>[
    // === Beautiful whole-section toggle for Reality Checks, top of Settings.
    // Adds or removes the 'РП' tab in Home, schedule, and notifications.
    const _RealityCheckToggleCard(),
    const SizedBox(height: 8),
    Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: PressScale(
        child: ListTile(
          contentPadding: const EdgeInsets.only(
            left: 4,
            right: 16,
            top: 4,
            bottom: 4,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: IconButton(
            tooltip: 'Плавность',
            onPressed: () => _openPerformance(context),
            icon: Icon(Icons.speed_rounded, color: theme.colorScheme.primary),
          ),
          title: Text(Translations.t('reduceMotion', context)),
          subtitle: Text(
            Translations.t('reduceMotionDesc', context),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          onTap: () async {
            final v = !_optimize;
            await _setOptimize(v);
          },
          onLongPress: () => _openPerformance(context),
          trailing: VolumetricSwitch(
            value: _optimize,
            onChanged: _setOptimize,
            activeColor: theme.colorScheme.primary,
            semanticLabel: Translations.t('reduceMotion', context),
          ),
        ),
      ),
    ),
    const SizedBox(height: 8),
    Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Translations.themeOf(context),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            // «IT-шник» — отдельная кнопка под барабаном, а не его камора:
            // пока тема включена, барабан не показываем вовсе, чтобы он не
            // подсвечивал чужую камору как выбранную.
            if (SettingsService.exclusiveThemeKeys.contains(appState.themeKey))
              _ItshnikCarouselPause(themeKey: appState.themeKey)
            else
              _buildThemeCarousel(context),
            const SizedBox(height: 14),
            // Обе эксклюзивные темы — одной строкой: две плитки-прямоугольника
            // рядом, а не два отдельных ряда настроек.
            _buildExclusiveThemesRow(context, appState),
            if (appState.themeKey == ItshnikPalette.key) ...[
              const SizedBox(height: 14),
              _buildItshnikStylePanel(context, appState),
            ],
            // «Резидент» и «Cyber psychos» — свои варианты вида и свои обои,
            // отдельно для каждого стиля.
            if (appState.themeKey == ResidentPalette.key ||
                appState.themeKey == CyberPalette.key) ...[
              const SizedBox(height: 14),
              _buildStyleVariantPanel(context, appState, appState.themeKey),
            ],
          ],
        ),
      ),
    ),

    const SizedBox(height: 8),
    Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.text_fields_rounded,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  Translations.t('fontSection', context, 'Шрифт'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Шрифт выбирается так же, как язык: тап по плитке открывает
            // меню-квадрат с иконками, плавной обводкой и галочкой —
            // окно не закрывается при выборе, только тапом вне квадрата.
            // Плитка шрифта: та же отдача и 3D-наклон к пальцу.
            PressScale(
              pressedScale: 0.965,
              enableTilt: true,
              maxTiltAngle: 0.07,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showFontMenu(context, appState),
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
                        Icon(
                          appState.fontFamily == 'caveat'
                              ? Icons.draw_outlined
                              : Icons.font_download_outlined,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            appState.fontFamily == 'caveat'
                                ? 'Caveat'
                                : Translations.t(
                                    'fontOrdinary',
                                    context,
                                    'Обычный',
                                  ),
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurface,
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
    Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Translations.languageOf(context),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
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
              maxTiltAngle: 0.07,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showLanguageMenu(context, appState),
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
                        Icon(
                          Icons.language,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _languageLabel(context, appState.languageCode),
                            style: theme.textTheme.bodyLarge,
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
  ];
}
