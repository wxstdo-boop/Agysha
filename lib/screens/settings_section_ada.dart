part of 'settings_screen.dart';

/// Ада: включение, ключ, слежение и утренний/вечерний разбор.
extension _SettingsSectionAda on _SettingsScreenState {
  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsAdaSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) => <Widget>[
    const SizedBox(height: 8),
    // === Искусственный проводник: мини-чат с ИИ у кнопки «+». ===
    Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Значок Ады: своя «искры-светлячок» вместо общей
                // иконки-компаса — плавная анимация при тапе, как у
                // канарейки в уголке разработчика, только другой персонаж.
                const AdaIcon(size: 34),
                const SizedBox(width: 10),
                Text(
                  Translations.t('aiGuide', context, 'AI guide'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            PressScale(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  Icons.auto_awesome,
                  color: theme.colorScheme.primary,
                ),
                title: Text(
                  Translations.t('aiGuideToggle', context, 'Enable AI guide'),
                ),
                subtitle: Text(
                  Translations.t(
                    'aiGuideDesc',
                    context,
                    'A small circle appears next to the “+” button and opens a mini chat.',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: () async {
                  final newVal = !_aiGuide;
                  await SettingsService.saveAiGuide(newVal);
                  _refresh(() => _aiGuide = newVal);
                },
                trailing: VolumetricSwitch(
                  value: _aiGuide,
                  semanticLabel: Translations.t('aiGuideToggle', context),
                  onChanged: (v) async {
                    await SettingsService.saveAiGuide(v);
                    _refresh(() => _aiGuide = v);
                  },
                  activeColor: theme.colorScheme.primary,
                ),
              ),
            ),
            // Звук клавиш самой клавиатуры Ады: свой «ток» на каждое
            // нажатие. Включён по умолчанию; здесь его можно выключить,
            // не трогая остальные звуки приложения.
            PressScale(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(
                  Icons.volume_up_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: Text(
                  Translations.t('keySoundToggle', context, 'Key sound'),
                ),
                subtitle: Text(
                  Translations.t(
                    'keySoundDesc',
                    context,
                    'A short click on every key of the built-in keyboard.',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: () async {
                  final v = !_keySound;
                  await KeySound.setEnabled(v);
                  _refresh(() => _keySound = v);
                },
                trailing: VolumetricSwitch(
                  value: _keySound,
                  semanticLabel: Translations.t('keySoundToggle', context),
                  onChanged: (v) async {
                    await KeySound.setEnabled(v);
                    _refresh(() => _keySound = v);
                  },
                  activeColor: theme.colorScheme.primary,
                ),
              ),
            ),
            if (AdaVoiceService.instance.supported)
              PressScale(
                child: ListTile(
                  key: const ValueKey('settings_ada_voice'),
                  contentPadding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(
                    Icons.record_voice_over_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(adaVoicePickerLabel(context)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showAdaVoicePicker(
                    context,
                    languageCode: LocaleProvider.of(context).languageCode,
                  ),
                ),
              ),
            // Поле ключа появляется/исчезает плавно (SizeTransition + fade).
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeInOutCubic,
              switchOutCurve: Curves.easeInOutCubic,
              transitionBuilder: (child, animation) => SizeTransition(
                sizeFactor: animation,
                alignment: AlignmentDirectional.topStart,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: _aiGuide
                  ? Padding(
                      key: const ValueKey('ai_key_fields'),
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          Text(
                            Translations.t(
                              'aiGuideKeysTitle',
                              context,
                              'Provider key',
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            Translations.t(
                              'aiGuideKey',
                              context,
                              'Your own key is needed for paid models',
                            ),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Поле обёрнуто в FadeTransition: при переключении
                          // глазка текст плавно «переливается» (пульсация),
                          // не теряя фокус и не пересоздавая поле.
                          FadeTransition(
                            opacity: Tween<double>(begin: 0.35, end: 1.0)
                                .animate(
                                  CurvedAnimation(
                                    parent: _keyPulse,
                                    curve: Curves.easeOutCubic,
                                  ),
                                ),
                            child: SmoothTyping(
                              controller: _aiKeyController,
                              // Ключ, скрытый «звёздочками», рисует само поле:
                              // по точкам анимация бессмысленна.
                              enabled: _aiKeyVisible,
                              builder: (style) => TextField(
                                style: style,
                                cursorOpacityAnimates: true,
                                magnifierConfiguration:
                                    TextMagnifierConfiguration.disabled,
                                controller: _aiKeyController,
                                contextMenuBuilder: minimalContextMenuBuilder,
                                obscureText: !_aiKeyVisible,
                                textInputAction: TextInputAction.done,
                                maxLength: 500,
                                inputFormatters: const [],
                                enableSuggestions: false,
                                autocorrect: false,
                                maxLines: 1,
                                decoration: InputDecoration(
                                  isDense: true,
                                  counterText: '',
                                  hintText: Translations.t(
                                    'aiGuideKeyHint',
                                    context,
                                    'Paste your Poolside or Agnes key',
                                  ),
                                  suffixIcon: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: ScaleTransition(
                                            scale: animation,
                                            child: child,
                                          ),
                                        ),
                                    child: IconButton(
                                      key: ValueKey(
                                        'ai_key_eye_$_aiKeyVisible',
                                      ),
                                      icon: Icon(
                                        _aiKeyVisible
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        size: 20,
                                      ),
                                      onPressed: () {
                                        _refresh(
                                          () => _aiKeyVisible = !_aiKeyVisible,
                                        );
                                        // Мягкий «перелив» текста ключа.
                                        _keyPulse.forward(from: 0);
                                      },
                                    ),
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onChanged: (v) {
                                  _aiKey = v;
                                  _scheduleKeySave(v);
                                },
                                onSubmitted: (v) =>
                                    SettingsService.saveAiKey(v),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Карточка (а не строка текста) про бесплатный
                          // режим: владелец просил вернуть именно её.
                          PressScale(
                            pressedOpacity: 1.0,
                            child: Container(
                              key: const ValueKey('ada_free_card'),
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.35),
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          Translations.t(
                                            'adaFreeProviders',
                                            context,
                                            'Бесплатно, без ключа',
                                          ),
                                          style: theme.textTheme.labelLarge,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          Translations.t(
                                            'adaFreeProvidersDesc',
                                            context,
                                            'Kilo, Pollinations и AI Horde '
                                                'отвечают без всякого ключа.',
                                          ),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const Divider(height: 20),
                          // Ада-трекинг: утренний отчёт + вечерний разбор.
                          PressScale(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              leading: const Icon(
                                Icons.wb_sunny_outlined,
                                color: Color(0xFFE89B3C),
                              ),
                              title: Text(
                                Translations.t(
                                  'adaTracking',
                                  context,
                                  'Ada tracking',
                                ),
                              ),
                              subtitle: Text(
                                Translations.t(
                                  'adaTrackingDesc',
                                  context,
                                  'Morning report “what is planned today” at 08:00 and evening review at 21:00 as notifications.',
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              onTap: () => _toggleAiTracking(!_aiTracking),
                              trailing: VolumetricSwitch(
                                value: _aiTracking,
                                semanticLabel: Translations.t(
                                  'adaTracking',
                                  context,
                                  'Ada tracking',
                                ),
                                onChanged: _toggleAiTracking,
                                activeColor: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                          const Divider(height: 20),
                          // Плитка в системных быстрых настройках: путь
                          // к Аде без поиска приложения в шторке.
                          PressScale(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              leading: Icon(
                                Icons.widgets_outlined,
                                color: theme.colorScheme.primary,
                              ),
                              title: Text(
                                Translations.t(
                                  'adaQuickTile',
                                  context,
                                  'Ada in Quick Settings',
                                ),
                              ),
                              subtitle: Text(
                                Translations.t(
                                  'adaQuickTileDesc',
                                  context,
                                  'A tile in the shade opens the Ada chat in one tap.',
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              trailing: Icon(
                                Icons.add_circle_outline,
                                color: theme.colorScheme.primary,
                              ),
                              onTap: _addAdaQuickTile,
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('ai_key_hidden')),
            ),
          ],
        ),
      ),
    ),
  ];

  Future<void> _addAdaQuickTile() async {
    final added = await requestAdaQuickTile();
    if (!mounted || !context.mounted) return;
    final ctx = context;
    showBeautifulSnackBar(
      ctx,
      message: Translations.t(
        added ? 'adaQuickTileAdded' : 'adaQuickTileManual',
        ctx,
        added
            ? 'The “Ada” tile was added to Quick Settings'
            : 'Add the “Ada” tile manually: shade → edit',
      ),
      icon: added ? Icons.check_circle_outline : Icons.info_outline,
      iconColor: added ? Colors.greenAccent : Colors.amberAccent,
      groupKey: 'ada_quick_tile',
    );
  }
}
