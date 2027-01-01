part of 'profile_screen.dart';

/// Карточки экрана профиля: шапка с аватаркой и талисманами, имя,
/// онлайн-статус, музыка, рейтинг, очки, подарки и события Agysha.
///
/// Вынесены из `profile_screen.dart` отдельным part-файлом: после нескольких
/// кругов правок файл вырос до трёх тысяч строк, и найти в нём нужную
/// карточку стало дороже, чем открыть новый файл. Поведение не менялось —
/// это тот же класс состояния, расширенный [extension] в той же библиотеке.
extension _ProfileCards on _ProfileScreenState {
  /// Шапка профиля: крупная аватарка со спектром, размашистыми талисманами вокруг карточки, имя и престижный титул.
  Widget _headerCard(ThemeData theme) {
    final name = _service.displayName.isEmpty
        ? Translations.t('profileAnonymous', context, 'Аноним')
        : _service.displayName;
    final talisman = _service.activeTalisman;
    final favGifts = _service.favoriteGifts;
    return _Card(
      child: ProfileGiftOrbit(
        avatarCenterY: Spacing.xs + 63,
        scroll: _scrollCtrl,
        background: AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: favGifts.isNotEmpty
              ? RepaintBoundary(
                  key: ValueKey(
                    'header_talisman_bg_${favGifts.map((g) => g.id).join('_')}',
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.xl),
                    child: CustomPaint(
                      painter: _HeaderCardTalismanPainter(
                        color: favGifts.first.rarity.color,
                        accent: BrandColors.red,
                        colors: favGifts.map((g) => g.rarity.color).toList(),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('no_talisman_header_bg')),
        ),
        gifts: [
          for (final gift in favGifts.take(ProfileService.maxFavoriteGifts))
            ProfileOrbitGift(
              id: gift.id,
              child: PressScale(
                key: ValueKey('floating_talisman_${gift.id}'),
                pressedScale: 0.88,
                maxTiltAngle: .50,
                matchTiltTiming: true,
                softTilt: true,
                artworkPerspective: true,
                planarSprite: true,
                duration: const Duration(milliseconds: 375),
                releaseDuration: const Duration(milliseconds: 580),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.select();
                    showGiftDetailsSheet(context, gift, () {
                      if (mounted) refreshUi(() {});
                    });
                  },
                  child: ProfileDrop(
                    scroll: _scrollCtrl,
                    color: gift.rarity.color,
                    child: ProfileOrbitArtwork(
                      key: ValueKey((gift.id, gift.icon, gift.rarity.color)),
                      child: ArtifactEmblem(
                        giftId: gift.id,
                        icon: gift.icon,
                        color: gift.rarity.color,
                        activeColorOverride: gift.rarity.color,
                        isFavorite: false,
                        size: 30,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
        content: Column(
          children: [
            const SizedBox(height: Spacing.xs),
            ProfileScrollFloat(
              scroll: _scrollCtrl,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.85,
                          end: 1.0,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: talisman != null
                        ? Container(
                            key: ValueKey('talisman_aura_${talisman.id}'),
                            width: 126,
                            height: 126,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  talisman.rarity.color.withValues(alpha: 0.38),
                                  BrandColors.red.withValues(alpha: 0.18),
                                  Colors.transparent,
                                ],
                                stops: const [0.35, 0.70, 1.0],
                              ),
                            ),
                          )
                        : const SizedBox(
                            key: ValueKey('no_talisman_aura'),
                            width: 126,
                            height: 126,
                          ),
                  ),
                  AudioSpectrumRing(
                    radius: 48,
                    playing: _music.playing,
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          // The halo is outside the moving photo and its changing
                          // liquid clip. Its radius and alpha stay fixed on press.
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (_service.avatarImagePath == null
                                            ? profileAvatarColors(_service.avatarIndex).first
                                            : Colors.black).withValues(
                                              alpha: theme.brightness == Brightness.dark ? .34 : .14,
                                            ),
                                        blurRadius: 18,
                                        spreadRadius: 5,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Аватарка с тактильным откликом и плавной сменой
                          PressScale(
                            pressedScale: 0.93,
                            artworkPerspective: true,
                            maxTiltAngle: .36,
                            duration: const Duration(milliseconds: 240),
                            releaseDuration: const Duration(milliseconds: 320),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _pickAvatar,
                              onLongPress: _pickAvatar,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 320),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                      opacity: anim,
                                      child: ScaleTransition(
                                        scale: Tween<double>(
                                          begin: 0.92,
                                          end: 1.0,
                                        ).animate(anim),
                                        child: child,
                                      ),
                                    ),
                                child: ProfileDrop(
                                  scroll: _scrollCtrl,
                                  photoRadius: 48,
                                  downwardOnPositiveScroll: true,
                                  color: const Color(0xff419ffa),
                                  key: ValueKey(
                                    'avatar_${_service.avatarIndex}_${_service.avatarImagePath}',
                                  ),
                                  child: ProfileAvatar(
                                    index: _service.avatarIndex,
                                    size: 96,
                                    glow: true,
                                    imagePath: _service.avatarImagePath,
                                    motion: _scrollCtrl,
                                    motionOf: () =>
                                        _scrollCtrl.positions.length == 1
                                        ? .48 * profileAvatarDropAmount(
                                            _scrollCtrl.offset,
                                          ).abs()
                                        : 0.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Компактный значок смены авы: строго зафиксирован на аватарке, никогда не съезжает
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: PressScale(
                              pressedScale: 0.88,
                              child: GestureDetector(
                                onTap: _pickAvatar,
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: theme.colorScheme.surface,
                                      width: 1.8,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: theme.colorScheme.primary
                                            .withValues(alpha: 0.40),
                                        blurRadius: 5,
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    Icons.photo_camera_rounded,
                                    size: 14,
                                    color: theme.colorScheme.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Spacing.md),
            // Кружок слева от имени
            Center(
              child: Transform.translate(
                offset: Offset(-_dotOverhang, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OnlineDot(
                      size: _dotSize,
                      onTap: _toggleOnline,
                      scroll: _scrollCtrl,
                    ),
                    const SizedBox(width: 1),
                    AnimatedSwitcher(
                      duration: MotionPrefs.shouldReduceMotion
                          ? Duration.zero
                          : Motion.normal,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SizeTransition(
                          axis: Axis.horizontal,
                          sizeFactor: anim,
                          child: child,
                        ),
                      ),
                      child: TiltLabel(
                        key: ValueKey(name),
                        child: Text(
                          name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: Weights.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            // Престижный титул (с непрерывным стадионным скруглением и плавной стрелочкой)
            PressScale(
              softTilt: true,
              pressedScale: 0.96,
              child: GestureDetector(
                onTap: _showPrestigeTitlePicker,
                child: Container(
                  key: const ValueKey('prestige_pill'),
                  decoration: ShapeDecoration(
                    color: BrandColors.red.withValues(alpha: 0.10),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: BrandColors.red.withValues(alpha: 0.42),
                        width: 0.9,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 390),
                            curve: Curves.easeInOutCubic,
                            alignment: Alignment.centerLeft,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 390),
                              // Only the incoming row defines the size. Outgoing text
                              // keeps its own width while the capsule contracts.
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.centerLeft,
                                clipBehavior: Clip.none,
                                children: [
                                  for (final old in previous)
                                    Positioned(left: 0, child: old),
                                  ?current,
                                ],
                              ),
                              switchInCurve: Curves.easeInOutSine,
                              switchOutCurve: Curves.easeInOutSine,
                              transitionBuilder: (child, anim) =>
                                  FadeTransition(
                                    opacity: anim,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, .09),
                                        end: Offset.zero,
                                      ).animate(anim),
                                      child: child,
                                    ),
                                  ),
                              child: Row(
                                key: ValueKey(_service.prestigeTitle),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _titleMark(_service.prestigeTitle, 16),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: TiltLabel(
                                      child: Text(
                                        _service.prestigeTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        ValueListenableBuilder<bool>(
                          valueListenable: _isPrestigePickerOpen,
                          builder: (_, open, child) => AnimatedRotation(
                            turns: open ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeInOutCubic,
                            child: child,
                          ),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.6,
                            ),
                          ),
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
    );
  }

  static const _insignia = <String, String>{
    ProfileService.defaultPrestigeTitle: '🌃',
    'Ронин': '🗡️',
    'Стальной кулак': '🦾',
    'Снайпер': '🎯',
    'Цербер': '🐺',
    'Берсерк': '🪓',
    'Наёмник': '💣',
    'Чужой': '👽',
    'Феникс': '🔥',
    'Безликий': '🎭',
    'Чёрная вдова': '🕷️',
    'Мятежник': '🏴‍☠️',
    'Чёрный лёд': '🧊',
    'Вне закона': '⛓️',
    'Гремучая змея': '🐍',
    'Призрак': '👻',
    'Кровавый барон': '🩸',
    'Последний самурай': '⚔️',
  };
  static final _prestigeTitles = _insignia.keys.toList(growable: false);

  // Previously selected titles stay readable after a catalogue change.
  static const _legacyMarks = {
    'Громила': '🔨',
    'Решала': '♠️',
    'Кочевник': '🧭',
    'Отступник': '🏴',
    'Бессмертный': '♾️',
    'Безымянный': '🕶️',
    'Палач': '💀',
    'Бунтарь': '✊',
    'Ночной волк': '🌙',
    'Мясник': '🔪',
  };

  Widget _titleMark(String title, double size) {
    final glyph = _insignia[title] ?? _legacyMarks[title] ?? '🏅';
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          glyph,
          key: ValueKey('title_mark_$title'),
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size * 0.82, height: 1),
        ),
      ),
    );
  }

  Future<void> _showPrestigeTitlePicker() async {
    if (_isPrestigePickerOpen.value) return;
    unawaited(Haptics.select());
    FocusManager.instance.primaryFocus?.unfocus();
    _isPrestigePickerOpen.value = true;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final selected = _service.prestigeTitle;
    TransitionRoute<String>? pickerRoute;
    String? picked;
    try {
      picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 465),
                reverseDuration: Duration(milliseconds: 370),
                curve: Curves.easeInOutCubic,
                reverseCurve: Curves.easeInOutCubic,
              ),
        builder: (ctx) {
          pickerRoute = ModalRoute.of<String>(ctx);
          final sheet = Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.62,
            ),
            padding: const EdgeInsets.fromLTRB(
              Spacing.lg,
              Spacing.lg,
              Spacing.lg,
              Spacing.md,
            ),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF12121C) : cs.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              border: Border.all(
                color: BrandColors.red.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.onSurface.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.md),
                  TiltLabel(
                    child: Text(
                      Translations.t(
                        'profilePrestigeTitle',
                        ctx,
                        'Престижный титул профиля',
                      ),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: Weights.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: Spacing.sm),
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Allow two lines per title and adapt for large system fonts.
                        final scale =
                            MediaQuery.textScalerOf(context).scale(12) / 12;
                        final columns =
                            (constraints.maxWidth / (94 * math.max(1.0, scale)))
                                .floor()
                                .clamp(1, 3)
                                .toInt();
                        final rows = [
                          for (
                            var i = 0;
                            i < _prestigeTitles.length;
                            i += columns
                          )
                            _prestigeTitles.skip(i).take(columns).toList(),
                        ];
                        TextStyle chipStyle(bool isSelected) => TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w600,
                          color: isSelected ? Colors.white : cs.glassText,
                        );
                        return ListView.builder(
                          key: const ValueKey('profile_prestige_list'),
                          shrinkWrap: true,
                          primary: false,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(64),
                          padding: EdgeInsets.zero,
                          itemCount: rows.length,
                          addAutomaticKeepAlives: false,
                          itemBuilder: (_, index) => Padding(
                            padding: EdgeInsets.only(
                              bottom: index == rows.length - 1 ? 0 : Spacing.xs,
                            ),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final t in rows[index]) ...[
                                    if (t != rows[index].first)
                                      const SizedBox(width: Spacing.xs),
                                    Expanded(
                                      child: Semantics(
                                        button: true,
                                        selected: selected == t,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            unawaited(Haptics.select());
                                            Navigator.of(ctx).pop(t);
                                          },
                                          child: PressScale(
                                            softTilt: true,
                                            maxTiltAngle: 0.18,
                                            curve: Curves.easeInOutSine,
                                            pressedScale: 0.93,
                                            child: DecoratedBox(
                                              key: ValueKey(
                                                'prestige_chrome_$t',
                                              ),
                                              decoration: BoxDecoration(
                                                color: selected == t
                                                    ? BrandColors.red
                                                    : cs.surfaceContainerHighest
                                                          .withValues(
                                                            alpha: 0.48,
                                                          ),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      Radii.pill,
                                                    ),
                                                border: Border.all(
                                                  color: selected == t
                                                      ? BrandColors.red
                                                      : cs.outline.withValues(
                                                          alpha: 0.28,
                                                        ),
                                                  width: selected == t
                                                      ? 1.4
                                                      : 1,
                                                ),
                                                boxShadow: selected == t
                                                    ? [
                                                        BoxShadow(
                                                          color: BrandColors.red
                                                              .withValues(
                                                                alpha: 0.35,
                                                              ),
                                                          blurRadius: 8,
                                                          offset: const Offset(
                                                            0,
                                                            2,
                                                          ),
                                                        ),
                                                      ]
                                                    : null,
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 8,
                                                    ),
                                                child: ConstrainedBox(
                                                  constraints:
                                                      const BoxConstraints(
                                                        minHeight: 30,
                                                      ),
                                                  child: Center(
                                                    child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .center,
                                                      children: [
                                                        _titleMark(t, 19),
                                                        const SizedBox(
                                                          height: 4,
                                                        ),
                                                        TiltLabel(
                                                          child: Text(
                                                            t,
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: chipStyle(
                                                              selected == t,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
          return RepaintBoundary(child: sheet);
        },
      );
      // The pop result arrives while the sheet is still sliding out. Do not
      // start the profile title animation or rebuild the screen in that frame.
      await pickerRoute?.completed;
    } finally {
      if (mounted) {
        _isPrestigePickerOpen.value = false;
        FocusManager.instance.primaryFocus?.unfocus();
      }
    }
    // Restore the background as soon as the sheet leaves, not after disk I/O.
    if (!mounted || picked == null || picked == selected) return;
    await _service.setPrestigeTitle(picked);
  }

  Widget _giftsCard(ThemeData theme) {
    final gifts = _service.gifts;
    return _Card(
      title: Translations.t(
        'profileArtifactsTitle',
        context,
        'Коллекция артефактов',
      ),
      icon: Icons.auto_awesome,
      // Полосу артефактов режем по краю плашки: с Clip.none карточка,
      // уехавшая за вьюпорт, рисовалась ПОВЕРХ фона страницы («заезжает за
      // фон»), а при нажатии её частично съедал слой прозрачности плашки —
      // она «пропадала» и возвращалась при прокрутке.
      trailing: TiltLabel(
        child: Text(
          Translations.t(
            'countShort',
            context,
            '{n} шт.',
          ).replaceAll('{n}', '${gifts.length}'),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.primary,
          ),
        ),
      ),
      child: SizedBox(
        // 210 px карточка + по 10 px воздуха сверху и снизу: иначе верхняя
        // кромка при наклоне и её тень уходили за границу вьюпорта и
        // «проваливались» под фон плашки.
        height: 230,
        // Ленивый список с фиксированной шириной карточки: коллекция на
        // сотни артефактов раньше строилась вся целиком при каждом кадре
        // прокрутки — отсюда рывки у краёв. Растяжение по краям — Bouncing.
        // Карточку больше не пересобираем на старте и конце прокрутки:
        // раньше из-за этого весь список перестраивался дважды за жест, и
        // на быстром листании карточки успевали пропасть на кадр. Теперь
        // карточка сама отличает листание от игры и гаснет без анимации.
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(vertical: 10),
          // hardEdge: за краем вьюпорта карточка обрезается ровно по
          // границе плашки, а не дорисовывается поверх страницы.
          clipBehavior: Clip.hardEdge,
          physics: const SteadyScrollPhysics(
            parent: BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
          ),
          itemExtent: GiftCard3D.defaultWidth + Spacing.sm,
          // Соседние карточки держим заранее собранными: иначе на быстром
          // листании крайняя карточка успевала появиться и пропасть.
          // Запас по краям шире одной карточки: при быстром листании
          // следующая карточка уже собрана и не успевает «прорадать».
          scrollCacheExtent: const ScrollCacheExtent.pixels(420),
          itemCount: gifts.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(right: Spacing.sm),
            child: GiftCard3D(
              key: ValueKey('gift_card_${gifts[i].id}'),
              gift: gifts[i],
              onFavoriteToggled: () => refreshUi(() {}),
            ),
          ),
        ),
      ),
    );
  }

  /// Видимый диаметр кружка онлайна у имени, px.
  static const double _dotSize = OnlineDot.dotSize;

  /// «Свес» зоны тапа кружка влево от глифа: половина разницы между зоной
  /// тапа и самим глифом. На столько сдвигаем пару «кружок + имя», чтобы имя
  /// осталось по центру карточки.
  static const double _dotOverhang = (OnlineDot.tapTarget - _dotSize) / 2;

  /// Лимит короткого имени: 10 символов. Счётчик под полем не нужен —
  /// ввод просто обрезается, а подпись «Короткое имя» уже всё объясняет.
  static const int _nameMaxLength = ProfileService.maxNameLength;

  Widget _nameCard(ThemeData theme) {
    return _Card(
      title: Translations.t('profileName', context, 'Короткое имя'),
      icon: Icons.badge_outlined,
      // Поле ввода не наклоняем: под пальцем карточка ездила вверх-вниз.
      tilt: false,
      child: Row(
        children: [
          Expanded(
            // Как в остальных полях приложения: буквы проявляются и гаснут
            // по одной ([SmoothTyping]), лупа выделения выключена, меню —
            // короткое (Копировать/Вставить/Вырезать). Само поле прозрачное,
            // «мозг» ввода — настоящий TextField внутри.
            //
            // Подсказка «Как вас звать?» нарисована ПОВЕРХ поля отдельным
            // слоем: штатный `hintText` исчезает мгновенно и не умеет
            // возвращаться плавно, а нам нужен мягкий фейд и при вводе, и при
            // стирании.
            child: Stack(
              children: [
                // Невидимое поле ловит тап и отдаёт фокус: тап по подсказке
                // должен открывать ввод, иначе «поле не работает».
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _nameFocus.requestFocus(),
                  ),
                ),
                SmoothTyping(
                  smoothCursor: true,
                  controller: _nameCtrl,
                  style: theme.textTheme.bodyLarge,
                  builder: (style) => TextField(
                    showCursor: !SmoothTyping.animatedCaret(context),
                    selectionControls: SmoothTyping.balls(context),
                    controller: _nameCtrl,
                    style: style,
                    magnifierConfiguration: TextMagnifierConfiguration.disabled,
                    contextMenuBuilder: minimalContextMenuBuilder,
                    focusNode: _nameFocus,
                    textInputAction: TextInputAction.done,
                    maxLength: _nameMaxLength,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(_nameMaxLength),
                    ],
                    onSubmitted: (_) => _saveName(),
                    cursorOpacityAnimates: true,
                    decoration: _fieldDecoration(theme),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _hintCtrl,
                    builder: (context, _) {
                      final t = _hintCtrl.value;
                      if (t <= 0.001) return const SizedBox.shrink();
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: Spacing.sm),
                          child: Opacity(
                            opacity: t,
                            child: TiltLabel(
                              child: Text(
                                Translations.t(
                                  'profileNameHint',
                                  context,
                                  'Как вас звать?',
                                ),
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Spacing.xs),
          // Отдача «вдавливанием», как у значка «Назад»: кнопка мягко
          // уменьшается под пальцем и так же возвращается.
          PressScale(
            minTapProgress: .52,
            pressedScale: .93,
            child: FilledButton.tonal(
              onPressed: _saveName,
              style: _roundButtonStyle(),
              child: TiltLabel(
                stable: true,
                child: Text(Translations.t('save', context, 'Сохранить'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Логотип Agysha в размере глифа: заголовки карточек остаются одной
  /// высоты, а карточка музыки получает своё лицо.
  Widget _agyshaBadge(ThemeData theme) {
    const size = 20.0;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.asset(
        'assets/music_velvet.webp',
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * dpr * 2).round(),
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Icon(
          Icons.music_note_outlined,
          size: 18,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  Widget _musicCard(ThemeData theme) {
    final tracks = _service.tracks;
    final cs = theme.colorScheme;
    final dur = MotionPrefs.shouldReduceMotion ? Duration.zero : Motion.slow;

    return _Card(
      title: Translations.t('profileMusic', context, 'Твоя музыка'),
      // Вместо глифа ноты — сама Agysha: карточка музыки узнаётся по лицу
      // приложения, а не по безликой иконке.
      badge: _agyshaBadge(theme),
      // Общая отдача карточки: нажатие вдавливает всю плашку, наклон
      // ловит палец. Жесты внутри строк трека сами выигрывают хит-тест,
      // поэтому тап по названию/корзине не спорит с этим эффектом.
      pressable: true,
      // Счётчик подборки меняется ПО ЦИФРАМ, как очки рейтинга: при
      // добавлении/удалении трека разряд не подменяется кадром, а мягко
      // перетекает. Знаменатель — константа, поэтому он статичен.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TiltLabel(
            child: SmoothDigits(
              value: tracks.length,
              sample: '00',
              alignment: Alignment.centerRight,
              style: theme.textTheme.labelLarge?.copyWith(
                color: cs.primary,
                fontWeight: Weights.semibold,
              ),
            ),
          ),
          TiltLabel(
            child: Text(
              '/${ProfileService.maxTracks}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          if (tracks.isNotEmpty) ...[
            const SizedBox(width: Spacing.xs),
            _MusicQueueModeButton(
              key: const ValueKey('profile_music_queue_mode'),
              mode: _music.mode,
              onCycleMode: () {
                Haptics.select();
                unawaited(_music.cycleQueueMode());
              },
            ),
          ],
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Высота блока тянется ОДНИМ AnimatedSize: и появление первого
          // трека, и удаление последнего идут непрерывно. Пустая подсказка
          // живёт ВНУТРИ этого блока и сама схлопывается/раскрывается по
          // высоте — поэтому переход «последний трек → пусто» не дёргает
          // раскладку влево (раньше список и подсказка менялись двумя
          // разными механизмами, и текст прыгал).
          AnimatedSize(
            duration: dur,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _emptyMusicHint(theme, visible: tracks.isEmpty),
                // Строки строятся окном вокруг экрана: подборка бывает в
                // сотни треков, и строить их все сразу — это десятки тысяч
                // виджетов на каждый rebuild профиля (главный источник лагов).
                WindowedColumn(
                  itemCount: tracks.length,
                  itemHeight: _trackRowHeight,
                  itemBuilder: (context, i) => _trackRow(theme, tracks[i]),
                ),
              ],
            ),
          ),
          const SizedBox(height: Spacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PressScale(
                  pressedScale: 0.94,
                  child: FilledButton.tonalIcon(
                    onPressed: _service.canAddTrack ? _addMusic : null,
                    style: _roundButtonStyle(),
                    icon: const Icon(Icons.library_music_outlined),
                    label: TiltLabel(
                      stable: true,
                      child: Text(
                        _service.canAddTrack
                            ? Translations.t(
                                'profileMusicAdd',
                                context,
                                'Добавить',
                              )
                            : Translations.t(
                                'profileMusicFull',
                                context,
                                'Уже 499 треков',
                              ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                // Кнопка поиска без подписи: только значок. Текст рядом с
                // «Добавить» дублировал сам себя и занимал место, а значок
                // читается с одного взгляда. Пока идёт поиск, тот же слот
                // плавно меняет значок на кольцо загрузки — ширина кнопки
                // не прыгает, потому что слот фиксированный.
                PressScale(
                  pressedScale: 0.94,
                  child: SmoothTooltip(
                    message: Translations.t('searchIdle', context, 'Поиск'),
                    child: FilledButton.tonal(
                      onPressed: _service.canAddTrack && !_isSearchingHardtekk
                          ? _searchAndAddHardtekkInline
                          : null,
                      style: _roundButtonStyle().copyWith(
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: Spacing.sm + 2),
                        ),
                        minimumSize: const WidgetStatePropertyAll(Size(44, 44)),
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.86, end: 1.0).animate(
                              CurvedAnimation(
                                parent: anim,
                                curve: Curves.easeOutBack,
                              ),
                            ),
                            child: child,
                          ),
                        ),
                        child: _isSearchingHardtekk
                            ? SizedBox(
                                key: const ValueKey('searching_mode'),
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              )
                            : const Icon(
                                Icons.search_rounded,
                                key: ValueKey('search_idle'),
                                size: 21,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Подсказка «добавьте трек»: растёт из нуля и так же уходит. Живёт в
  /// общем блоке с треками, поэтому переход к пустому состоянию (и обратно)
  /// идёт одной плавной раскладкой, без рывка текста влево.
  Widget _emptyMusicHint(ThemeData theme, {required bool visible}) {
    final dur = MotionPrefs.shouldReduceMotion
        ? Duration.zero
        : _ProfileScreenState._trackCollapse;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: visible ? 1.0 : 0.0),
      duration: dur,
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: v.clamp(0.0, 1.0),
          child: Opacity(opacity: v.clamp(0.0, 1.0), child: child),
        ),
      ),
      child: Padding(
        key: const ValueKey('music_empty'),
        padding: const EdgeInsets.only(bottom: Spacing.xs),
        child: TiltLabel(
          child: Text(
            Translations.t(
              'profileMusicEmpty',
              context,
              'Добавьте свой трек — он будет играть в профиле',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  /// Высота одной строки трека: кнопка проигрывания 48 px задаёт её целиком.
  /// [WindowedColumn] держит пустые проставки ровно этой высоты вне экрана,
  /// поэтому константа обязана совпадать с настоящей строкой (её проверяет
  /// `test/profile_music_window_test.dart`).
  static const double _trackRowHeight = 52;

  /// Одна строка трека: появление «врастает» из нуля, удаление схлопывается.
  /// Длительность и кривая те же, что у [AnimatedSize] над блоком, поэтому
  /// соседи подаются вверх ОДНОЙ анимацией, а не двумя спорящими.
  Widget _trackRow(ThemeData theme, MusicTrack track) {
    final playing = _music.playing && _music.path == track.path;
    final removing = _removingTrackIds.contains(track.id);
    final isNew = _newTrackIds.contains(track.id);
    final dur = MotionPrefs.shouldReduceMotion
        ? Duration.zero
        : _ProfileScreenState._trackCollapse;
    return TweenAnimationBuilder<double>(
      key: ValueKey('track_${track.id}'),
      // Строки строятся окном: у тех, что появляются при прокрутке, нет
      // «появления» — они сразу нормальной высоты, иначе список дёргался бы
      // под пальцем. Из нуля растёт только новый трек и схлопывается удалённый.
      tween: Tween(
        begin: isNew || removing ? 0.0 : 1.0,
        end: removing ? 0.0 : 1.0,
      ),
      duration: dur,
      curve: Curves.easeInOutCubic,
      builder: (context, v, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: v.clamp(0.0, 1.0),
          child: Opacity(
            opacity: Curves.easeOut.transform(v).clamp(0.0, 1.0),
            child: child,
          ),
        ),
      ),
      child: _TrackRow(
        track: track,
        playing: playing,
        growFromZero: isNew,
        onToggle: () => _toggleTrack(track),
        onRename: () => _renameTrack(track),
        onRemove: () => _removeTrack(track),
      ),
    );
  }

  /// Карточка «Твои очки»: итог копилки и разбор «за что начислено».
  ///
  /// Цифры значимые — каждая категория растёт от реального действия, и это
  /// видно прямо здесь: понятно, за что именно набежали очки, а не просто
  /// «какое-то число».
  Widget _scoreCard(ThemeData theme) {
    final breakdown = _service.scoreBreakdown();
    final total = _service.localScore();
    final maxPoints = breakdown.values.fold<int>(0, (a, b) => a > b ? a : b);
    return _Card(
      title: Translations.t('scoreTitle', context, 'Твои очки'),
      icon: Icons.workspace_premium_outlined,
      // Итог и его потолок: цифра — как раньше, под ней полупрозрачной
      // строкой предел копилки, чтобы «сколько ещё осталось» было видно
      // сразу, а не только когда счётчик упрётся.
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TiltLabel(
            child: SmoothDigits(
              value: total,
              sample: '0000',
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: Weights.bold,
              ),
            ),
          ),
          TiltLabel(
            child: Text(
              '(${Translations.t('scoreLimitNote', context, 'лимит 10 000 000 000')})',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 9.5,
                height: 1.2,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.55,
                ),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final kind in ScoreKind.values)
            if (breakdown[kind]! > 0 || _showEmptyScore)
              Padding(
                padding: const EdgeInsets.only(bottom: Spacing.xs),
                child: _scoreRow(
                  theme,
                  kind,
                  breakdown[kind]!,
                  maxPoints: maxPoints,
                ),
              ),
          const SizedBox(height: Spacing.xs),
          TiltLabel(
            child: Text(
              Translations.t(
                'scoreHint',
                context,
                'Очки растут за реальные дела: привычки, задачи, общение с Адой, '
                    'еду и проверки. Их не отбирают — это твои достижения.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Всегда ли показывать нулевые категории. Пока очков нет вовсе — список
  /// пустых строк читался бы «сломанным», поэтому прячем их, но итог держим.
  bool get _showEmptyScore => false;

  Widget _scoreRow(
    ThemeData theme,
    ScoreKind kind,
    int points, {
    required int maxPoints,
  }) {
    final cs = theme.colorScheme;
    final frac = maxPoints <= 0 ? 0.0 : (points / maxPoints).clamp(0.0, 1.0);
    return Row(
      children: [
        SizedBox(
          width: 118,
          child: TiltLabel(
            child: Text(
              _scoreLabel(kind),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
        const SizedBox(width: Spacing.xs),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: frac),
              duration: MotionPrefs.shouldReduceMotion
                  ? Duration.zero
                  : Motion.slow,
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest.withValues(
                  alpha: 0.6,
                ),
                valueColor: AlwaysStoppedAnimation<Color>(
                  cs.primary.withValues(alpha: 0.75),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Spacing.xs),
        SizedBox(
          width: 52,
          child: SmoothDigits(
            value: points,
            sample: '000',
            alignment: Alignment.centerRight,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: Weights.semibold,
              color: cs.primary,
            ),
          ),
        ),
      ],
    );
  }

  String _scoreLabel(ScoreKind kind) => switch (kind) {
    ScoreKind.habit => Translations.t('scoreHabit', context, 'Привычки'),
    ScoreKind.task => Translations.t('scoreTask', context, 'Задачи'),
    ScoreKind.ai => Translations.t('scoreAi', context, 'Общение с Адой'),
    ScoreKind.meal => Translations.t('scoreMeal', context, 'Приёмы пищи'),
    ScoreKind.check => Translations.t(
      'scoreCheck',
      context,
      'Проверки реальности',
    ),
    ScoreKind.day => Translations.t('scoreDay', context, 'Активные дни'),
  };

  Widget _leaderboardCard(ThemeData theme) {
    final rows = _service.leaderboard(
      selfFallback: Translations.t('profileMe', context, 'Я'),
    );
    final glide = MotionPrefs.shouldReduceMotion ? Duration.zero : Motion.glide;
    const leaderCurve = Curves.easeOutCubic;
    return _Card(
      title: Translations.t('profileLeaderboard', context, 'Рейтинг'),
      icon: Icons.emoji_events_outlined,
      // Кнопка «добавить друга» — БЕЗ цветной оправы: красный кант читался
      // случайным ободком вокруг системной иконки. Отдачу под пальцем держит
      // `PressScale`, а сама кнопка остаётся штатной `IconButton`.
      trailing: PressScale(
        pressedScale: 0.86,
        child: IconButton(
          // На пределе (50 друзей) кнопка гаснет: понятно, что дальше
          // добавлять некуда, и не приходится жать «в пустоту».
          onPressed: _service.canAddFriend ? _addFriend : null,
          icon: const Icon(Icons.person_add_alt_1_outlined),
          tooltip: _service.canAddFriend
              ? Translations.t('profileAddFriend', context, 'Добавить друга')
              : Translations.t(
                  'profileFriendsFull',
                  context,
                  'В рейтинге уже 50 друзей',
                ),
        ),
      ),
      // Строки рейтинга ПЕРЕЕЗЖАЮТ плавно: каждая строка лежит в общем
      // «слое» на своей вертикальной позиции (`AnimatedPositioned` по ключу
      // друга), поэтому смена очков меняет места анимацией, а не мгновенной
      // перестановкой. Высоту ведёт сам `_LeaderboardRows` — ОДНОЙ кривой.
      // Раньше поверх стоял ещё `AnimatedSize` той же длительности: он
      // догонял уже анимированную высоту и смягчал её второй раз, поэтому
      // текст и карточки под рейтингом подтягивались рывком (быстро — пауза —
      // доезд). Двойного сглаживания здесь больше нет.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LeaderboardRows(
            rows: rows,
            duration: glide,
            curve: leaderCurve,
            rowBuilder: (f, i) =>
                _leaderRow(theme, f, rank: i + 1, isMe: f.id == 'me'),
          ),
          // Подсказка «добавьте друзей» — единственное, что появляется и
          // исчезает кадром, поэтому высоту ей анимирует свой `AnimatedSize`.
          AnimatedSize(
            duration: glide,
            curve: leaderCurve,
            alignment: Alignment.topCenter,
            child: _service.friends.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: Spacing.xs),
                    child: TiltLabel(
                      child: Text(
                        Translations.t(
                          'profileNoFriends',
                          context,
                          'Добавьте друзей, чтобы сравнивать прогресс',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _leaderRow(
    ThemeData theme,
    ProfileFriend f, {
    required int rank,
    required bool isMe,
  }) {
    final cs = theme.colorScheme;
    return PressScale(
      liquidCard: true,
      pressedScale: 0.94,
      duration: const Duration(milliseconds: 145),
      releaseDuration: const Duration(milliseconds: 280),
      softTilt: true,
      maxTiltAngle: 0.18,
      curve: Curves.easeInOutSine,
      enabled: !isMe,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.sm),
          onTap: isMe ? null : () => _editFriend(f),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: TiltLabel(
                    child: Text(
                      '$rank',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: rank <= 3 ? cs.primary : cs.onSurfaceVariant,
                        fontWeight: Weights.bold,
                      ),
                    ),
                  ),
                ),
                ProfileAvatar(
                  index: f.colorIndex,
                  size: 36,
                  // Своя аватарка из галереи — и в строке «Я» рейтинга, и у
                  // друзей: картинка приходит в самой строке (`f.imagePath`),
                  // поэтому после выбора она сразу и плавно встаёт на место
                  // сгенерированного варианта.
                  imagePath: f.imagePath,
                ),
                const SizedBox(width: Spacing.sm),
                Expanded(
                  child: TiltLabel(
                    child: Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: isMe ? Weights.bold : Weights.regular,
                      ),
                    ),
                  ),
                ),
                // Очки меняются ПО БУКВАМ, тем же приёмом, что и поле «Очки
                // рейтинга» ([SmoothTyping]): изменившаяся цифра проявляется из
                // прозрачного, старая мягко гаснет. Раньше здесь «докатывался»
                // барабан `AnimatedCounter` — при правке счёта он читался грубым
                // подменом. `sample` держит ширину, чтобы при «99 → 100» строка
                // не дёргалась по горизонтали.
                SmoothDigits(
                  value: f.score,
                  sample: '0000',
                  alignment: Alignment.centerRight,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: cs.primary,
                    fontWeight: Weights.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _eventCompletion(ThemeData theme) {
    final event = NewYearEventService();
    final reduce = MotionPrefs.shouldReduceMotion;
    final ink = theme.brightness == Brightness.dark
        ? const Color(0xff83edb4)
        : const Color(0xff12623e);
    return ListenableBuilder(
      listenable: event,
      builder: (context, _) => AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
        child: !event.completed
            ? const SizedBox.shrink()
            : Semantics(
                key: const ValueKey('new_year_completed'),
                label: Translations.t(
                  'eventCompleted',
                  context,
                  'Событие завершено',
                ),
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: DecoratedBox(
                    key: const ValueKey('new_year_completed_pill'),
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: ink.withValues(alpha: .22)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.park_rounded, color: ink, size: 15),
                          Icon(Icons.check_rounded, color: ink, size: 13),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _eventsCard(ThemeData theme) {
    return _Card(
      title: Translations.t('profileEvents', context, 'События'),
      icon: Icons.event_outlined,
      child: Column(
        children: [
          for (final e in _events)
            // Отдача уменьшением + СКРУГЛЁННЫЙ фон зажатия: тап по пункту
            // события читается как нажатие, а подсветка повторяет форму
            // строки, а не заливает квадрат.
            PressScale(
              pressedScale: 0.96,
              pressTint: theme.colorScheme.primary,
              pressTintRadius: BorderRadius.circular(Radii.md),
              pressTintStrength: .15,
              minTapProgress: .64,
              curve: Curves.easeInOutSine,
              releaseCurve: Curves.easeInOutSine,
              duration: const Duration(milliseconds: 260),
              releaseDuration: const Duration(milliseconds: 440),
              child: InkWell(
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                borderRadius: BorderRadius.circular(Radii.md),
                onTap: () => e.banner ? _openEventBanner() : _openEvent(e.url),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Icon(
                          Icons.local_activity_outlined,
                          color: theme.colorScheme.onPrimaryContainer,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: Spacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: TiltLabel(
                                    child: Text(
                                      e.title,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(
                                            fontWeight: Weights.semibold,
                                          ),
                                    ),
                                  ),
                                ),
                                if (e.banner) _eventCompletion(theme),
                              ],
                            ),
                            TiltLabel(
                              child: Text(
                                e.subtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Spacing.sm),
                      Icon(
                        e.banner
                            ? Icons.celebration_outlined
                            : Icons.open_in_new,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          PressScale(
            key: const ValueKey('profile_roulette'),
            pressedScale: .955,
            softTilt: true,
            maxTiltAngle: .08,
            minTapProgress: .64,
            curve: Curves.easeInOutSine,
            releaseCurve: Curves.easeInOutSine,
            duration: const Duration(milliseconds: 260),
            releaseDuration: const Duration(milliseconds: 440),
            pressTint: const Color(0xffcc425b),
            pressTintRadius: BorderRadius.circular(Radii.md),
            pressTintStrength: .16,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.xs),
                child: Row(children: [
                  CircleAvatar(
                    backgroundColor: const Color(0xffcd3456).withValues(alpha: .13),
                    child: CustomPaint(
                      size: const Size.square(26),
                      painter: _RouletteDial(theme.colorScheme.onSurface),
                    ),
                  ),
                  const SizedBox(width: Spacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            TiltLabel(
                              stable: true,
                              child: Text(
                                'Рулетка насмерть',
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.glassText,
                                  fontWeight: Weights.semibold,
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xfff99726).withValues(alpha: .13),
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.circle, size: 7, color: Color(0xfffa9122)),
                                    const SizedBox(width: 5),
                                    TiltLabel(
                                      stable: true,
                                      child: Text(
                                        'В ожидании',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: theme.brightness == Brightness.dark
                                              ? const Color(0xffffb567)
                                              : const Color(0xff944600),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        TiltLabel(
                          stable: true,
                          child: Text(
                            'Сингулярность против 115 и 161',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouletteDial extends CustomPainter {
  const _RouletteDial(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final rim = Rect.fromCircle(center: center, radius: 9);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    const red = Color(0xffe04760);
    for (var i = 0; i < 10; i++) {
      pen.color = i.isEven ? red : ink.withValues(alpha: .72);
      canvas.drawArc(rim, i * math.pi / 5 + .21, .22, false, pen);
    }
    pen.style = PaintingStyle.fill;
    canvas.drawCircle(center, 3.1, pen);
    canvas.drawCircle(center + const Offset(4, -4), 1.6, pen..color = red);
    canvas.drawPath(Path()..moveTo(10, 0)..lineTo(16, 0)..lineTo(13, 5)..close(), pen);
  }

  @override
  bool shouldRepaint(_RouletteDial old) => ink != old.ink;
}

/// Слой строк рейтинга с плавным удалением.
///
/// Владелец: «если у друга меньше очков чем у меня и при удалении он удаляется
/// неплавно». Строка исчезала одним кадром: `AnimatedPositioned` вёз соседей
/// на освободившееся место, а самой удалённой строки уже не было. Здесь она
/// остаётся «призраком» на своём месте и гаснет ровно столько же, сколько едут
/// соседи, — удаление читается как одно движение.
class _LeaderboardRows extends StatefulWidget {
  const _LeaderboardRows({
    required this.rows,
    required this.duration,
    required this.curve,
    required this.rowBuilder,
  });

  final List<ProfileFriend> rows;
  final Duration duration;
  final Curve curve;
  final Widget Function(ProfileFriend friend, int index) rowBuilder;

  @override
  State<_LeaderboardRows> createState() => _LeaderboardRowsState();
}

class _LeaderboardRowsState extends State<_LeaderboardRows> {
  ProfileFriend? _ghost;
  int _ghostIndex = 0;
  int _ghostToken = 0;

  @override
  void didUpdateWidget(covariant _LeaderboardRows old) {
    super.didUpdateWidget(old);
    final oldIds = old.rows.map((f) => f.id).toSet();
    final newIds = widget.rows.map((f) => f.id).toSet();
    if (oldIds.length == newIds.length + 1) {
      final gone = old.rows.where((f) => !newIds.contains(f.id)).toList();
      if (gone.length == 1) {
        _ghost = gone.single;
        _ghostIndex = old.rows.indexOf(gone.single);
        _ghostToken++;
      }
    }
  }

  void _clearGhost() {
    if (_ghost == null || !mounted) return;
    setState(() => _ghost = null);
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final ghost = _ghost;
    // Высота слоя едет к новой ВМЕСТЕ с призраком. Раньше `SizedBox` щёлкал
    // на строку вниз в тот же кадр, и у последнего друга (меньше очков —
    // значит, последняя строка) призрак оказывался ЗА нижним краем: `Stack`
    // режет по своей границе, поэтому строка исчезала мгновенно, хотя
    // соседи ехали плавно. Теперь граница поджимается кривой, а призрак
    // догорает на своём месте.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: rows.length * _leaderRowHeight),
      duration: widget.duration,
      curve: widget.curve,
      builder: (context, height, child) =>
          SizedBox(height: height, child: child),
      // Слои строк строятся один раз на сборку, а не на каждый кадр высоты.
      child: Stack(
        // Не режем по нижнему краю: призрак последней строки должен догореть,
        // пока карточка поджимается (обрежет уже сам край карточки).
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < rows.length; i++)
            AnimatedPositioned(
              // Ключ — id друга: при смене очков Flutter видит тот же виджет
              // на новой позиции и анимирует переезд.
              key: ValueKey(rows[i].id),
              duration: widget.duration,
              curve: widget.curve,
              left: 0,
              right: 0,
              top: i * _leaderRowHeight,
              child: SizedBox(
                height: _leaderRowHeight,
                child: widget.rowBuilder(rows[i], i),
              ),
            ),
          if (ghost != null)
            Positioned(
              key: ValueKey('ghost_${ghost.id}_$_ghostToken'),
              left: 0,
              right: 0,
              top: _ghostIndex * _leaderRowHeight,
              height: _leaderRowHeight,
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 1, end: 0),
                  duration: widget.duration,
                  curve: widget.curve,
                  onEnd: _clearGhost,
                  builder: (context, v, child) =>
                      Opacity(opacity: v.clamp(0.0, 1.0), child: child),
                  child: widget.rowBuilder(ghost, _ghostIndex),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _JournalMark extends CustomPainter {
  const _JournalMark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = color.withValues(alpha:.88)
      ..strokeWidth=1.8..style=PaintingStyle.stroke..strokeCap=StrokeCap.round..strokeJoin=StrokeJoin.round;
    canvas.drawRRect(RRect.fromLTRBR(4.5,3,21,22,const Radius.circular(3.6)),ink);
    for(final y in const [7.0,12.5,18.0]) {
      canvas.drawLine(Offset(2.5,y),Offset(6.6,y),ink);
    }
    canvas.drawPath(Path()..moveTo(14,6)..quadraticBezierTo(14.5,10,18.4,11)
      ..quadraticBezierTo(14.5,11.8,14,16)..quadraticBezierTo(13.4,11.8,9.5,11)
      ..quadraticBezierTo(13.4,10,14,6)..close(),ink..style=PaintingStyle.fill);
    canvas.drawLine(const Offset(10,18.4),const Offset(17.5,18.4),ink..strokeWidth=1.45);
  }
  @override
  bool shouldRepaint(_JournalMark old) => color != old.color;
}
