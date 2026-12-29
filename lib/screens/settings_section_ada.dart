part of 'settings_screen.dart';

/// Ада: включение, ключ, слежение и утренний/вечерний разбор.
extension _SettingsSectionAda on _SettingsScreenState {
  Future<void> _chooseLocalTone() async {
    if (_toneBusy) return;
    _refresh(() => _toneBusy = true);
    try {
      String? path;
      {
        systemUiActive = true;
        try {
          final picked = await FilePicker.pickFile(type: FileType.any);
          if (picked == null || !mounted) return;
          path = picked.path;
          if (path == null ||
              !picked.name.toLowerCase().endsWith('.agyvoice')) {
            throw const FormatException();
          }
        } finally {
          systemUiActive = false;
        }
      }
      final ok = await AdaVoiceService.instance.setLocalTone(path);
      if (!ok) throw const FormatException();
    } catch (_) {
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: Translations.t('toneFailed', context),
        );
      }
    } finally {
      if (mounted) _refresh(() => _toneBusy = false);
    }
  }

  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsAdaSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) => <Widget>[
    const SizedBox(height: 8),
    // === Искусственный проводник: мини-чат с ИИ у кнопки «+». ===
    _searchable(
      const [
        'ада',
        'ии',
        'голос',
        'тембр',
        'озвучка',
        'нейросеть',
        'провайдер',
        'api',
        'ключ',
        'ai',
        'ada',
        'voice',
        'llm',
        'провайдеры',
      ],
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
                  TiltLabel(
                    stable: true,
                    child: Text(
                      Translations.t('aiGuide', context, 'AI guide'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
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
                  leading: const _ThemedSettingIcon(
                    Icons.auto_awesome,
                    glyph: _ThreeStarsMark(size: 22),
                  ),
                  title: _SettingsTiltText(
                    Translations.t('aiGuideToggle', context, 'Enable AI guide'),
                  ),
                  subtitle: _SettingsTiltText(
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
                            const SizedBox(height: 10),
                            TiltLabel(
                              stable: true,
                              child: Text(
                                Translations.t(
                                  'aiGuideKeysTitle',
                                  context,
                                  'Provider key',
                                ),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            TiltLabel(
                              stable: true,
                              child: Text(
                                Translations.t(
                                  'aiGuideKey',
                                  context,
                                  'Your own key is needed for paid models',
                                ),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            AnimatedBuilder(
                              animation: _keyPulse,
                              builder: (_, _) {
                                final ink = theme.colorScheme.glassText;
                                final alpha = Curves.easeInOutSine.transform(
                                  _keyPulse.value,
                                );
                                return TextField(
                                  selectionControls: SmoothTyping.balls(
                                    context,
                                  ),
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: ink.withValues(alpha: ink.a * alpha),
                                  ),
                                  cursorColor: theme.colorScheme.primary
                                      .withValues(alpha: alpha),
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
                                    suffixIcon: PressScale(
                                      pressedScale: .76,
                                      softTilt: true,
                                      minTapProgress: .7,
                                      duration: const Duration(
                                        milliseconds: 175,
                                      ),
                                      releaseDuration: const Duration(
                                        milliseconds: 390,
                                      ),
                                      child: IconButton(
                                        tooltip: _aiKeyVisible
                                            ? 'Скрыть ключ'
                                            : 'Показать ключ',
                                        onPressed: _toggleKeyVisibility,
                                        icon: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 340,
                                          ),
                                          switchInCurve: Curves.easeInOutSine,
                                          switchOutCurve: Curves.easeInOutSine,
                                          child: Icon(
                                            _aiKeyVisible
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                            key: ValueKey(
                                              'ai_key_eye_$_aiKeyVisible',
                                            ),
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      borderSide: BorderSide(
                                        color: theme.colorScheme.outline
                                            .withValues(alpha: .58),
                                        width: 1.5,
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      borderSide: BorderSide(
                                        color: theme.colorScheme.primary
                                            .withValues(alpha: .8),
                                        width: 1.5,
                                      ),
                                    ),
                                  ),
                                  onChanged: (v) {
                                    _aiKey = v;
                                    _scheduleKeySave(v);
                                  },
                                  onSubmitted: (v) =>
                                      SettingsService.saveAiKey(v),
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            // Карточка (а не строка текста) про бесплатный
                            // режим: владелец просил вернуть именно её.
                            const AdaFreeProvidersCard(),
                            if (_toneSupported)
                              PressScale(
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  leading: const _ThemedSettingIcon(
                                    Icons.graphic_eq_rounded,
                                  ),
                                  title: _SettingsTiltText(
                                    Translations.t('toneLocal', context),
                                  ),
                                  onTap: () async {
                                    final ok = await AdaVoiceService.instance.downloadKrai();
                                    if (!ok && context.mounted) {
                                      showBeautifulSnackBar(context, message: Translations.t('toneFailed', context));
                                    }
                                  },
                                  onLongPress: () => _chooseLocalTone(),
                                  trailing: const Icon(Icons.downloading_rounded),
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
                                leading: const _ThemedSettingIcon(
                                  Icons.wb_sunny_outlined,
                                  color: Color(0xFFE89B3C),
                                ),
                                title: _SettingsTiltText(
                                  Translations.t(
                                    'adaTracking',
                                    context,
                                    'Ada tracking',
                                  ),
                                ),
                                subtitle: _SettingsTiltText(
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
                                leading: const _ThemedSettingIcon(
                                  Icons.widgets_outlined,
                                ),
                                title: _SettingsTiltText(
                                  Translations.t(
                                    'adaQuickTile',
                                    context,
                                    'Ada in Quick Settings',
                                  ),
                                ),
                                subtitle: _SettingsTiltText(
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

/// Свой значок «трёх звёзд» для строки проводника: крупная четырёхлучевая
/// звезда и две малые спутницы. Рисуется вручную, чтобы не повторять
/// системный `auto_awesome`.
class _ThreeStarsMark extends StatelessWidget {
  const _ThreeStarsMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = Color.lerp(
      Theme.of(context).colorScheme.primary,
      Colors.white,
      0.32,
    )!;
    return CustomPaint(
      size: Size.square(size),
      painter: _ThreeStarsPainter(ink),
    );
  }
}

class _ThreeStarsPainter extends CustomPainter {
  const _ThreeStarsPainter(this.ink);

  final Color ink;

  Path _star(Offset c, double r, {double waist = 0.30}) {
    // Четырёхлучевая «искра» с вогнутыми сторонами.
    final p = Path()..moveTo(c.dx, c.dy - r);
    p.quadraticBezierTo(c.dx + r * waist, c.dy - r * waist, c.dx + r, c.dy);
    p.quadraticBezierTo(c.dx + r * waist, c.dy + r * waist, c.dx, c.dy + r);
    p.quadraticBezierTo(c.dx - r * waist, c.dy + r * waist, c.dx - r, c.dy);
    p.quadraticBezierTo(c.dx - r * waist, c.dy - r * waist, c.dx, c.dy - r);
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final paint = Paint()..color = ink;
    // Большая звезда чуть слева от центра, две малые — справа, веером.
    canvas.drawPath(_star(Offset(s * 0.40, s * 0.56), s * 0.36), paint);
    canvas.drawPath(
      _star(Offset(s * 0.78, s * 0.24), s * 0.20, waist: 0.34),
      Paint()..color = ink.withValues(alpha: 0.94),
    );
    canvas.drawPath(
      _star(Offset(s * 0.80, s * 0.76), s * 0.15, waist: 0.34),
      Paint()..color = ink.withValues(alpha: 0.78),
    );
  }

  @override
  bool shouldRepaint(covariant _ThreeStarsPainter oldDelegate) =>
      oldDelegate.ink != ink;
}
