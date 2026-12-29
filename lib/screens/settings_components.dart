part of 'settings_screen.dart';

class _RealityCheckToggleCard extends StatelessWidget {
  const _RealityCheckToggleCard({this.compact = false});

  /// Компактный прямоугольник для общей строки с «Плавностью»:
  /// только значок, переключатель и название, без описания.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rc = RealityCheckService();
    return ListenableBuilder(
      listenable: rc,
      builder: (context, _) {
        final on = rc.enabled;
        final title = Translations.t(
          'rcSettingsTitle',
          context,
          Translations.realityChecksOf(context),
        );
        final body = Translations.t(
          'rcSettingsBody',
          context,
          // Аббревиатура из перевода (RC/РП/CR), чтобы даже фолбэк не
          // показывал кириллицу в нерусских языках.
          'Adds or removes the section entirely: the '
              '${Translations.rcOf(context)} tab on the main screen, in notifications and in statistics.',
        );
        // Плавный переход цвета карточки и текста вместо мгновенного прыжка.
        final bgColor = on
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHigh;
        final fgColor = on
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.glassText;
        final fgMuted = on
            ? theme.colorScheme.onPrimaryContainer.withValues(alpha: 0.75)
            : theme.colorScheme.onSurfaceVariant;
        final badgeBg = on
            ? theme.colorScheme.primary.withValues(alpha: 0.15)
            : theme.colorScheme.surface;

        // Внутренняя карточка: плавно перетекают фон, радиус и цвет текста.
        // Обводку-кольцо рисует родитель (см. ниже) — она ОДНА и совпадает
        // по стилю с кольцом на карточке нормы питания.
        // Все слои карточки идут одним шагом (420 мс): фон, текст, значок
        // и обводка. Разные длительности читались как дрожание — фон
        // догонял текст и на миг мигал.
        final inner = AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(22.4),
          ),
          clipBehavior: Clip.antiAlias,
          // Без Material/InkWell: волна нажатия вспыхивала поверх
          // анимирующегося фона и выглядела как мигание. Отклик даёт
          // PressScale ниже — вдавливанием и лёгким затемнением.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggle(context, rc, !on),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Бейдж иконки: круг плавно перекрашивается, значок
                  // остаётся ОДНИМ и тем же — меняется только его цвет и
                  // размер. Подмена outlined→rounded читалась как «нервное
                  // и неправильное» мигание двух разных картинок.
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color:
                            (on
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant)
                                .withValues(alpha: on ? 0.55 : 0.35),
                        width: 1.2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: on ? 1 : 0),
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => Icon(
                        Icons.psychology_rounded,
                        size: 26 + 1.2 * t,
                        color: Color.lerp(
                          theme.colorScheme.onSurfaceVariant,
                          theme.colorScheme.primary,
                          t,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          style: theme.textTheme.titleMedium!.copyWith(
                            fontWeight: FontWeight.w700,
                            color: fgColor,
                          ),
                          child: TiltLabel(stable: true, child: Text(title)),
                        ),
                        const SizedBox(height: 4),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: fgMuted,
                          ),
                          child: TiltLabel(stable: true, child: Text(body)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  VolumetricSwitch(
                    value: on,
                    onChanged: (v) => _toggle(context, rc, v),
                    activeColor: theme.colorScheme.primary,
                    semanticLabel: title,
                  ),
                ],
              ),
            ),
          ),
        );

        if (compact) {
          final tile = AnimatedContainer(
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeInOutSine,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(22.4),
            ),
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.fromLTRB(12, 11, 10, 12),
            child: PressScale(
              pressedScale: 0.955,
              curve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 140),
              releaseDuration: const Duration(milliseconds: 260),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _toggle(context, rc, !on),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 460),
                          curve: Curves.easeInOutSine,
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: badgeBg,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  (on
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outlineVariant)
                                      .withValues(alpha: on ? 0.55 : 0.35),
                              width: 1.4,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: TweenAnimationBuilder<Color?>(
                            duration: const Duration(milliseconds: 460),
                            curve: Curves.easeInOutSine,
                            tween: ColorTween(
                              end: on
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            builder: (_, color, _) => Icon(
                              Icons.psychology_rounded,
                              size: 18,
                              color: color,
                            ),
                          ),
                        ),
                        const Spacer(),
                        VolumetricSwitch(
                          value: on,
                          onChanged: (v) => _toggle(context, rc, v),
                          activeColor: theme.colorScheme.primary,
                          semanticLabel: title,
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 460),
                      curve: Curves.easeInOutSine,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        color: fgColor,
                      ),
                      child: TiltLabel(
                        stable: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          // То же сплошное кольцо, что и у полной карточки: у выключенной
          // плотная нейтральная рамка, у включённой — акцентная; цвет
          // перетекает синхронно с фоном, поэтому обводка не пропадает.
          final card = TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: on ? 1 : 0),
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeInOutSine,
            builder: (context, t, child) {
              final cs = theme.colorScheme;
              final accent = Color.lerp(
                cs.outline.withValues(alpha: 0.85),
                cs.primary,
                t,
              )!;
              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: accent, width: 1.5),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.08 + 0.16 * t),
                      blurRadius: 14,
                      spreadRadius: -6,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(1.4),
                child: child,
              );
            },
            child: tile,
          );
          return _settingsCardMotion(card);
        }

        // Кольцо-обводка как у карточки нормы в питании. Оно есть ВСЕГДА:
        // у выключенной карточки — плотная нейтральная рамка (иначе карточка
        // выглядела без границ), у включённой — акцентная с третичным
        // отливом. Цвет плавно перетекает, а не появляется рывком.
        final card = TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: on ? 1 : 0),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) {
            final cs = theme.colorScheme;
            // Обводка — сплошное кольцо, а не градиент с прозрачными
            // краями: у градиента при выключении гасли участки, и казалось,
            // что обводка пропадает. Здесь она видна ВСЕГДА, плавно меняется
            // только цвет: от нейтрального к цвету темы.
            final accent = Color.lerp(
              cs.outline.withValues(alpha: 0.85),
              cs.primary,
              t,
            )!;
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: accent, width: 1.5),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: 0.08 + 0.16 * t),
                    blurRadius: 14,
                    spreadRadius: -6,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(1.4),
              child: child,
            );
          },
          child: inner,
        );
        return _settingsCardMotion(card);
      },
    );
  }

  void _toggle(BuildContext context, RealityCheckService rc, bool newValue) {
    rc.setEnabled(newValue);
    // When turning off: cancel any scheduled Rb notifications so they don't
    // surprise the user while the section is hidden. Turn-on is left for
    // the Rb screen initState to schedule next time it is shown.
    if (!newValue) {
      notificationService.cancelAllRealityChecks();
    }
    if (!context.mounted) return;
    // groupKey объединяет быстрые ON↔OFF-переключения в одну плашку — не даёт шторм.
    showBeautifulSnackBar(
      context,
      message: newValue
          ? Translations.t(
              'rcSettingsOn',
              context,
              'Раздел «Проверки реальности» включён',
            )
          : Translations.t(
              'rcSettingsOff',
              context,
              'Раздел «Проверки реальности» скрыт',
            ),
      icon: newValue
          ? Icons.check_circle_outline
          : Icons.visibility_off_outlined,
      iconColor: newValue ? Colors.green : Colors.orange,
      groupKey: 'rcSettingsToggle',
    );
  }
}

/// Кнопка-«трек» в стиле переключателей: чистый корпус с градиентной
/// заливкой, мягким цветным свечением и белой иконкой-капсулой. БЕЗ нижней
/// полосы-грани — объём только через тень и блик. Зажатие у всех таких
/// кнопок одинаковое: мягкое вдавливание по высоте + схлопывание тени.
/// Кнопка-«таблетка» способа оплаты в окне поддержки: градиентная широкая
/// строка с иконкой в кружке, названием и стрелкой. Используется внутри
/// bottom sheet (Ozon / Boosty и др.). Все таблетки зажимаются одинаково
/// плавно (340 мс); справа — стрелка.
class _SupportPill extends StatefulWidget {
  final String label;
  final IconData icon;
  final List<Color> gradient;
  final Color glow;
  final VoidCallback onTap;

  /// Цвет иконки и текста. Нужен для полупрозрачного алого: там всегда
  /// белый, а не «тёмный на светлой теме».
  final Color? foreground;

  /// Вторая строка: чем именно помогает этот способ. Без неё названия
  /// «Ozon» и «Boosty» выглядели ребусом — человек не понимал, что жмёт.
  final String? subtitle;

  const _SupportPill({
    required this.label,
    required this.icon,
    required this.gradient,
    required this.glow,
    required this.onTap,
    this.subtitle,
    this.foreground,
  });

  @override
  State<_SupportPill> createState() => _SupportPillState();
}

class _SupportPillState extends State<_SupportPill> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    // Контраст под текущую тему: на светлых темах градиент светлый →
    // тёмный текст, на тёмных → белый.
    final fg =
        widget.foreground ??
        (Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : const Color(0xDE000000));
    // Таблетка наклоняется к пальцу вместе с вдавливанием: без наклона
    // окно поддержки выглядело плоским рядом с остальными кнопками.
    return PressScale(
      pressedScale: .958,
      softTilt: true,
      enableTilt: true,
      maxTiltAngle: .15,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) {
          _setPressed(false);
          widget.onTap();
        },
        onTapCancel: () => _setPressed(false),
        child: AnimatedContainer(
          // «Бусти» зажимается дольше и мягче (340 мс вместо 170): кнопка
          // успевает «просесть» под пальцем и так же плавно вернуться.
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeInOutCubic,
          // Чуть выше прежних 64 px: подписи из двух строк больше не
          // срезаются многоточием.
          height: 72,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: widget.glow.withValues(alpha: _pressed ? 0.2 : 0.35),
                blurRadius: _pressed ? 6 : 14,
                offset: Offset(0, _pressed ? 1 : 4),
              ),
            ],
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: widget.gradient,
            ),
            border: Border.all(color: fg.withValues(alpha: 0.16), width: 1),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fg.withValues(alpha: 0.12),
                  border: Border.all(
                    color: fg.withValues(alpha: 0.26),
                    width: 1,
                  ),
                ),
                // Значок в кружке намеренно приглушён сильнее подписи:
                // внутри окна поддержки всё должно читаться как матовое
                // стекло, а не как плотная кнопка.
                child: Icon(
                  widget.icon,
                  color: fg.withValues(alpha: fg.a * 0.55),
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TiltLabel(
                      stable: true,
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          letterSpacing: 0.4,
                          height: 1.15,
                        ),
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 2),
                      // Две строки: на длинных русских подписях одна строка
                      // обрезалась многоточием посреди слова.
                      TiltLabel(
                        stable: true,
                        child: Text(
                          widget.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.58),
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                            letterSpacing: 0.1,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: fg.withValues(alpha: 0.48),
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CtaButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final List<Color> gradient;
  final Color glow;
  final VoidCallback? onTap;

  const _CtaButton({
    required this.label,
    required this.icon,
    required this.gradient,
    required this.glow,
    this.onTap,
  });

  @override
  State<_CtaButton> createState() => _CtaButtonState();
}

class _CtaButtonState extends State<_CtaButton> {
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Обводка строится ИЗ цвета самой кнопки, а не из белой плёнки, и она
    // полупрозрачная: плотная светлая кромка выглядела как наклейка.
    final rimLight = Color.lerp(
      widget.gradient.first,
      Colors.white,
      dark ? 0.26 : 0.48,
    )!;
    final rimDark = Color.lerp(widget.gradient.last, Colors.black, 0.20)!;
    final iconInk = Color.lerp(widget.gradient.last, Colors.black, 0.15)!;

    // Корпус кнопки. Блика-«пластика» больше нет: он отсвечивал и
    // выцветал текст. Объём держат градиент, светлая кромка и тень.
    final body = Container(
      // Кнопка во всю ширину карточки: после полировки она «похудела» до
      // ширины подписи и рядом с полноширинными карточками выглядела
      // обрубком.
      width: double.infinity,
      height: 56,
      padding: const EdgeInsets.all(1.1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(19),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[rimLight, rimDark],
        ),
        // Свечение в тон кнопки вместо исчезнувшего блика: кнопка
        // «подсвечена изнутри», но текст остаётся чистым.
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: widget.glow.withValues(alpha: dark ? 0.20 : 0.16),
            blurRadius: 16,
            spreadRadius: -8,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17.6),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: widget.gradient,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 31,
              height: 31,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // Значок — часть стеклянной кнопки: белый диск и сама
                // иконка просвечивают так же, как подпись.
                color: Colors.white.withValues(alpha: 0.62),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(
                widget.icon,
                color: iconInk.withValues(alpha: 0.72),
                size: 17,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              // Длинные подписи («Угостить автора», «Offrir un café»)
              // ужимаются многоточием, а не распирают кнопку и не
              // съезжают вверх, как было с FittedBox.
              child: TiltLabel(
                stable: true,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    // Подпись чуть просвечивает: плотный белый «кричал», а
                    // полупрозрачный читается как часть стеклянной кнопки.
                    color: Color(0x99FFFFFF),
                    fontWeight: FontWeight.w900,
                    fontSize: 18.4,
                    height: 1.1,
                    letterSpacing: 0.4,
                    shadows: <Shadow>[
                      Shadow(
                        color: Color(0x66000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // Та же отдача, что у карточек приложения: мягкое вдавливание с
    // 3D-наклоном в сторону пальца и плавным отпусканием. Самодельный
    // AnimatedScale не давал ни наклона, ни плавного возврата.
    return PressScale(
      pressedScale: 0.965,
      pressedOpacity: 0.97,
      duration: const Duration(milliseconds: 170),
      releaseDuration: const Duration(milliseconds: 340),
      enableTilt: true,
      maxTiltAngle: 0.10,
      pressOverlay: (context, p) => IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.white.withValues(alpha: 0.10 * p),
                Colors.transparent,
              ],
            ),
          ),
        ),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => Haptics.medium(),
        onTap: widget.onTap,
        child: body,
      ),
    );
  }
}

/// Одна запись карусели тем: ключ темы и название. Значок рисуется
/// отдельно по ключу (см. [ThemeGlyph]) — у каждой темы свой силуэт.
class _ThemeEntry {
  final String key;
  final String label;
  final bool specialMutilated;

  const _ThemeEntry(this.key, this.label, {this.specialMutilated = false});
}

/// Keep settings descriptions and titles readable while their tile tilts.
class _SettingsTiltText extends StatelessWidget {
  const _SettingsTiltText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String data;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TiltLabel(
    stable: true,
    child: Text(data, style: style, maxLines: maxLines, overflow: overflow),
  );
}
