part of 'ai_guide.dart';

class _BubbleHandles extends BeautifulSelectionControls
    with TextSelectionHandleControls {}

// SelectionArea keeps native endpoints, handles and copying. Paint the
// highlight from the actual paragraph boxes so markdown and wraps line up.
class _MessageSelection extends StatefulWidget {
  const _MessageSelection({required this.span});
  final InlineSpan span;
  @override
  State<_MessageSelection> createState() => _MessageSelectionState();
}

class _MessageSelectionState extends State<_MessageSelection> {
  final notifier = SelectionListenerNotifier();
  final paragraph = GlobalKey();

  @override
  void dispose() {
    notifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionListener(
    selectionNotifier: notifier,
    child: DefaultSelectionStyle.merge(
      selectionColor: Colors.transparent,
      child: CustomPaint(
        painter: _SelectionInk(
          notifier,
          paragraph,
          Theme.of(context).colorScheme.primary.withValues(alpha: .24),
        ),
        child: Builder(builder: (ctx) => TiltLabel(
          key: paragraph,
          stable: true,
          selectionActive: () => notifier.registered && notifier.selection.range != null,
          child: RichText(
            textScaler: MediaQuery.textScalerOf(ctx),
            selectionRegistrar: SelectionContainer.maybeOf(ctx),
            selectionColor: Colors.transparent,
            text: TextSpan(style: DefaultTextStyle.of(ctx).style, children: [widget.span]),
          ),
        )),
      ),
    ),
  );
}

class _SelectionInk extends CustomPainter {
  _SelectionInk(this.notifier, this.paragraph, this.ink)
    : super(repaint: notifier);
  final SelectionListenerNotifier notifier;
  final GlobalKey paragraph;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (!notifier.registered) return;
    final range = notifier.selection.range;
    if (range == null) return;
    RenderParagraph? found;
    void locate(RenderObject node) {
      if (node is RenderParagraph) {
        found = node;
      } else if (found == null) {
        node.visitChildren(locate);
      }
    }

    final root = paragraph.currentContext?.findRenderObject();
    if (root == null) return;
    locate(root);
    final text = found;
    if (text == null || !text.hasSize) return;
    final boxes = text.getBoxesForSelection(
      TextSelection(
        baseOffset: range.startOffset,
        extentOffset: range.endOffset,
      ),
    );
    final paint = Paint()..color = ink;
    Rect? line;
    void flush() {
      if (line != null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(line, const Radius.circular(6)),
          paint,
        );
      }
    }

    for (final box in boxes) {
      final rect = box.toRect();
      if (rect.isEmpty) continue;
      if (line != null &&
          (line.center.dy - rect.center.dy).abs() < rect.height * .45 &&
          rect.left <= line.right + 1 &&
          rect.right >= line.left - 1) {
        line = line.expandToInclude(rect);
      } else {
        flush();
        line = rect;
      }
    }
    flush();
  }

  @override
  bool shouldRepaint(_SelectionInk old) =>
      ink != old.ink || notifier != old.notifier;
}

class _EmptyChatPlaceholder extends StatelessWidget {
  const _EmptyChatPlaceholder();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: RepaintBoundary(
          child: GentleFloat(
            amplitude: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    Translations.t('adaEmptyChat', context),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      height: 1.35,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  // Компактный стрик: появляется плавно, когда есть что показать.
                  const SizedBox(height: 14),
                  const SizedBox(
                    height: 36,
                    child: Center(widthFactor: 1, child: HotStreakPill()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Пузырь сообщения с плавным появлением (fade + подъём) при добавлении.
class _MessageBubble extends StatelessWidget {
  final AiMessage message;
  final bool firstInGroup;
  final bool animate;
  final VoidCallback? onRevealed;

  /// Моё сообщение «прочитано»: за ним уже есть ответ Ады.
  final bool read;

  /// Время ответа Ады (мс с эпохи) — показывается в чеке «Прочитано».
  final int? readAt;
  final bool liked;
  final bool pinned;
  final VoidCallback? onLongPress;
  final VoidCallback? onTogglePin;
  final VoidCallback? onRegenerate;
  final Animation<double>? composing;
  final VoidCallback? onToggleLike;
  final VoidCallback? onCopy;
  const _MessageBubble({
    required this.message,
    required this.firstInGroup,
    this.animate = true,
    this.onRevealed,
    this.read = false,
    this.readAt,
    this.liked = false,
    this.pinned = false,
    this.onLongPress,
    this.onTogglePin,
    this.onRegenerate,
    this.composing,
    this.onToggleLike,
    this.onCopy,
  });

  /// Сообщение-награда Ады (стрики/задачи) — особая «подарочная» плашка.
  bool get _isReward =>
      message.text.startsWith('🎖️') ||
      message.text.startsWith('🏆') ||
      message.text.startsWith('🎁');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    // Reveal the finished layout. Resizing the outside of an expanding
    // reverse-list row can keep it at zero height across successive frames.
    final content = Padding(
      key: ValueKey(AiChatStore.identity(message)),
      padding: EdgeInsets.only(top: firstInGroup ? 10 : 4),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            // Тап по сердечку Ады — сменить значок; ЗАЖАТЬ — закрепить вверх.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: cycleAdaAvatar,
              onLongPress: onLongPress,
              child: const LiveAdaAvatar(size: 18),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                PressScale(
                  key: ValueKey('ada_body_${message.ts}'),
                  scrollAxis: Axis.vertical,
                  liquidCard: true,
                  overlayDuration: const Duration(milliseconds: 830),
                  smoothPressOverlay: true,
                  pressOverlay: pressTintOverlay(BorderRadius.circular(15), strength: .09),
                  matchTiltTiming: true,
                  pressedScale: message.text.length > 480 ? .988 : .967,
                  minTapProgress: .58,
                  softTilt: true,
                  maxTiltAngle: message.text.length > 480 ? .028 : .075,
                  elasticEdges: message.text.length <= 480,
                  curve: Curves.easeInOutSine,
                  duration: const Duration(milliseconds: 505),
                  releaseDuration: const Duration(milliseconds: 710),
                  keySurface: DecoratedBox(
                    decoration: _isReward
                        ? BoxDecoration(
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(18),
                              topRight: const Radius.circular(18),
                              bottomLeft: Radius.circular(isUser ? 18 : 6),
                              bottomRight: Radius.circular(isUser ? 6 : 18),
                            ),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFFFF6D8), Color(0xFFFFE1B2)],
                            ),
                            border: Border.all(
                              color: Colors.amber.withValues(alpha: 0.55),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.amber.withValues(alpha: 0.25),
                                blurRadius: 14,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          )
                        : BoxDecoration(
                            color: isUser
                                ? cs.primaryContainer.withValues(alpha: 0.96)
                                : cs.surfaceContainerHigh.withValues(
                                    alpha: 0.95,
                                  ),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(20),
                              topRight: const Radius.circular(20),
                              bottomLeft: Radius.circular(isUser ? 20 : 6),
                              bottomRight: Radius.circular(isUser ? 6 : 20),
                            ),
                            // Обводка — еле заметная: раньше белая кромка
                            // отсвечивала поверх пузыря и читалась как рамка.
                            border: Border.all(
                              color: isUser
                                  ? cs.primary.withValues(alpha: 0.10)
                                  : Colors.white.withValues(
                                      alpha:
                                          Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? 0.045
                                          : 0.10,
                                    ),
                              width: 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? 0.22
                                      : 0.06,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_isReward) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 1, right: 6),
                            child: Icon(
                              Icons.card_giftcard,
                              size: 15,
                              color: const Color(0xFFB0712A),
                            ),
                          ),
                        ],
                        Flexible(
                          child: _isReward
                              ? SelectionContainer.disabled(
                                  child: TiltLabel(
                                    stable: true,
                                    child: Text.rich(
                                      parseMarkdownSpans(
                                        message.displayText,
                                        const TextStyle(
                                          color: Color(0xFF7A4B00),
                                          fontSize: 19.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : SelectionArea(
                                  selectionControls: _BubbleHandles(),
                                  magnifierConfiguration:
                                      TextMagnifierConfiguration.disabled,
                                  contextMenuBuilder: (context, region) =>
                                      SmoothSelectionMenu(
                                        anchors: region.contextMenuAnchors,
                                        buttonItems: region
                                            .contextMenuButtonItems
                                            .where(
                                              (item) =>
                                                  item.type ==
                                                  ContextMenuButtonType.copy,
                                            )
                                            .toList(),
                                      ),
                                  // A selectable paragraph can be sampled at rest. The
                                  // editable layer in SelectableText bypassed TiltLabel.
                                  child: _MessageSelection(
                                      span: parseMarkdownSpans(
                                          message.displayText,
                                          TextStyle(
                                            color: isUser
                                                ? cs.onPrimaryContainer
                                                      .withValues(alpha: .85)
                                                : cs.onSurface.withValues(
                                                    alpha: .82,
                                                  ),
                                            // ВСЕ сообщения (и ответы, и мои) крупные;
                                            // markdown-разметка при этом не растёт — bold/
                                            // italic имеют тот же fontSize, что обычный
                                            // текст (см. parseMarkdownSpans).
                                            fontSize: 19.5,
                                            height: 1.35,
                                          ),
                                        ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Модель под ответом больше не подписываем: она уже есть в
                // шапке чата (аватар + статус), и подпись только дублировала
                // её под каждым пузырём.
                // Дата отправки — НАД действиями: сердечко, копирование и
                // булавка остаются последней строкой под ответом.
                if (!isUser && message.ts != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3, left: 4),
                    child: AdaSentStamp(sentAt: message.ts!),
                  ),
                // Действия под сообщением Ады: сердечко, скопировать, булавка.
                if (!isUser)
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin:
                          animate &&
                              !MotionPrefs.shouldReduceMotion &&
                              !MediaQuery.disableAnimationsOf(context)
                          ? 0.0
                          : 1.0,
                      end: 1.0,
                    ),
                    curve: Curves.easeInOutSine,
                    duration: const Duration(milliseconds: 430),
                    builder: (_, v, child) => Transform.translate(
                      offset: Offset(0, 3 * (1 - v)),
                      child: Opacity(opacity: v, child: child),
                    ),
                    child: _BubbleActions(
                      liked: liked,
                      pinned: pinned,
                      onToggleLike: onToggleLike,
                      onCopy: _isReward ? null : onCopy,
                      onTogglePin: onTogglePin,
                      onRegenerate: onRegenerate,
                    ),
                  ),
                // Чек «Прочитано» под моим сообщением: плавно появляется,
                // когда Ада ответила (обработала) сообщение. У старых
                // сообщений — уже на месте, без анимации.
                if (isUser)
                  AdaReceiptReveal(
                    visible: read,
                    enter: animate,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3, right: 4),
                      child: _ReadReceipt(readAt: readAt),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final reduced =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    // Give outgoing and incoming replies complementary slots. The old one
    // retreats toward the seam and the new one unfolds from it. Clip the
    // translated content, including any shadow and pressed action surface.
    final bubble = isUser
        ? content
        : AnimatedSwitcher(
            duration: reduced ? Duration.zero : adaChatTurnDuration,
            switchInCurve: Curves.easeInOutSine,
            switchOutCurve: Curves.easeInOutSine,
            layoutBuilder: (current, previous) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final scene in [...previous, ?current])
                  ExcludeSemantics(
                    key: scene.key,
                    excluding: scene != current,
                    child: IgnorePointer(
                      ignoring: scene != current,
                      child: scene,
                    ),
                  ),
              ],
            ),
            transitionBuilder: (child, progress) => SizeTransition(
              alignment: Alignment.bottomLeft,
              sizeFactor: progress,
              child: FadeTransition(
                opacity: progress.drive(
                  CurveTween(
                    curve: const Interval(.49, 1, curve: Curves.easeOutSine),
                  ),
                ),
                child: SlideTransition(
                  position: progress.drive(
                    Tween(begin: const Offset(0, .018), end: Offset.zero),
                  ),
                  child: RepaintBoundary(child: child),
                ),
              ),
            ),
            child: composing == null
                ? content
                : _TypingIndicator(
                    key: const ValueKey('ada_regenerating'),
                    animation: composing!,
                  ),
          );
    if (reduced) return bubble;
    // Готовый ответ растёт тем же движением, что сворачивает индикатор.
    return AdaChatReveal(
      visible: true,
      enter: animate,
      onEnd: onRevealed,
      child: bubble,
    );
  }
}

/// Ряд мелких действий под сообщением Ады: сердечко (лайк), скопировать,
/// закрепить. Сердечко плавно меняет значок пустое ↔ залитое.
class _BubbleActions extends StatelessWidget {
  final bool liked;
  final bool pinned;
  final VoidCallback? onToggleLike;
  final VoidCallback? onCopy;
  final VoidCallback? onTogglePin;
  final VoidCallback? onRegenerate;
  const _BubbleActions({
    this.liked = false,
    this.pinned = false,
    this.onToggleLike,
    this.onCopy,
    this.onTogglePin,
    this.onRegenerate,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = cs.onSurfaceVariant.withValues(alpha: 0.75);
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Сердечко анимируется плавно: пустое ↔ залитое с лёгким «попом».
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: _ActionIcon(
              key: ValueKey('like_$liked'),
              icon: liked ? Icons.favorite : Icons.favorite_border,
              size: 14,
              color: liked ? Colors.pink.shade400 : muted,
              onTap: onToggleLike,
              tooltip: Translations.t('like', context, 'Like'),
            ),
          ),
          if (onCopy != null)
            _ActionIcon(
              icon: Icons.copy_outlined,
              size: 13,
              color: muted,
              onTap: onCopy,
              tooltip: Translations.t('copy', context, 'Copy'),
            ),
          // Булавка меняет вид: пустая ↔ залитая (когда закреплена).
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: _ActionIcon(
              key: ValueKey('pin_$pinned'),
              icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
              size: 13,
              color: pinned ? cs.primary : muted,
              onTap: onTogglePin,
              tooltip: pinned
                  ? Translations.t('unpinMsg', context, 'Unpin')
                  : Translations.t('pinMsg', context, 'Pin'),
            ),
          ),
          IgnorePointer(
            ignoring: onRegenerate == null,
            child: AnimatedSwitcher(
              duration:
                  MotionPrefs.shouldReduceMotion ||
                      MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 355),
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              layoutBuilder: (current, previous) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, animation) => SizeTransition(
                axis: Axis.horizontal,
                sizeFactor: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: onRegenerate == null
                  ? null
                  : _ActionIcon(
                      key: const ValueKey('ada_regenerate'),
                      icon: Icons.refresh_rounded,
                      size: 15,
                      color: muted,
                      tooltip: Translations.t('regenerateReply', context),
                      onTap: onRegenerate,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final VoidCallback? onTap;
  final String tooltip;
  const _ActionIcon({
    super.key,
    required this.icon,
    required this.size,
    required this.color,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SmoothTooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: PressScale(
        // Иконки действий реагируют на зажатие так же, как остальные кнопки
        // приложения: уменьшение, наклон за пальцем и плавный возврат.
        pressedScale: 0.86,
        enableTilt: true,
        maxTiltAngle: 0.14,
        duration: const Duration(milliseconds: 140),
        releaseDuration: const Duration(milliseconds: 300),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.select();
            onTap?.call();
          },
          child: SizedBox(
            width: 21,
            height: 25,
            child: Icon(icon, size: size, color: color),
          ),
        ),
      ),
    );
  }
}

/// Чек «Прочитано» под моим сообщением: плавно появляется, когда Ада
/// ответила (обработала) сообщение, и показывает время ответа (HH:MM).
/// У старых сообщений — уже на месте, у новых — мягко всплывает
/// с плавным раскрытием высоты.
class _ReadReceipt extends StatelessWidget {
  /// Время ответа Ады (мс с эпохи); null у старых сообщений — тогда
  /// показываем только галочку, без времени.
  final int? readAt;
  const _ReadReceipt({this.readAt});

  /// HH:MM по локальному времени устройства.
  static String _fmtTime(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = cs.onSurfaceVariant.withValues(alpha: isDark ? 0.92 : 0.85);
    // Галочка «прочитано»: на тёмной теме чистый primary тонул в подложке
    // пузыря — подмешиваем белый, чтобы чек читался.
    final tick = isDark
        ? Color.lerp(cs.primary, Colors.white, 0.45)!
        : cs.primary;
    // «Прочитано в 14:32» — одним слитным текстом (время не отрывается
    // от слова): у старых сообщений без метки — просто «Прочитано».
    final label = readAt != null
        ? '${Translations.t('readReceiptAt', context, 'Прочитано в')} '
              '${_fmtTime(readAt!)}'
        : Translations.t('readReceipt', context, 'Прочитано');
    final receipt = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.done_all, size: 12, color: tick),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: muted,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    return receipt;
  }
}

class _TypingIndicator extends StatelessWidget {
  final Animation<double> animation;
  const _TypingIndicator({super.key, required this.animation});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          const LiveAdaAvatar(size: 18),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(6),
                bottomRight: Radius.circular(18),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // У косинуса нулевая скорость на обоих концах цикла.
                AnimatedBuilder(
                  animation: animation,
                  builder: (context, child) => Opacity(
                    opacity:
                        0.80 + 0.18 * math.cos(animation.value * 2 * math.pi),
                    child: child,
                  ),
                  child: Text(
                    Translations.t('aiComposing', context),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                AdaTypingThread(animation: animation),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Плавная плашка «ИИ на курорте, подожди немного» с кнопкой повтора.
class _AnimatedErrorPlaque extends StatelessWidget {
  final bool visible;
  final bool retrying;
  final String errorMsg;
  final VoidCallback onRetry;
  const _AnimatedErrorPlaque({
    required this.visible,
    this.retrying = false,
    this.errorMsg = '',
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Слот плашки растёт и сжимается по ВЫСОТЕ (AnimatedSize) и только
    // гаснет по прозрачности — без сдвига снизу. Раньше плашка въезжала
    // на 8px вверх, и при повторе (когда лента/поле уже сдвинуты) она
    // словно «поднималась» из-под ввода; теперь она всегда занимает одно
    // и то же поднятое место над чипами и мягко проявляется на нём.
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) =>
            FadeTransition(opacity: anim, child: child),
        child: visible
            ? Padding(
                key: const ValueKey('ai_error_plaque'),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  decoration: BoxDecoration(
                    // Монотонный «стеклянный» снекбар в цветах темы: раньше
                    // это была жёлто-оранжевая плашка, которая спорила с
                    // тёмной темой и выглядела как предупреждение системы.
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.35
                              : 0.08,
                        ),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cs.error.withValues(alpha: 0.9),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              Translations.t(
                                'aiResort',
                                context,
                                'AI is on vacation, wait a bit',
                              ),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: cs.glassText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (errorMsg.isNotEmpty)
                              Text(
                                errorMsg,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                      // Фиксированный слот 34×34: смена иконки на спиннер не
                      // меняет размер плашки и не двигает ленту.
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: retrying
                            ? Center(
                                child: SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: cs.primary,
                                  ),
                                ),
                              )
                            : PressScale(
                                // Отдача как у прочих кнопок Ады: мягкое
                                // вдавливание с 3D-наклоном за пальцем и
                                // плавный возврат. Раньше кнопка повтора
                                // «щёлкала» без отдачи и наклона.
                                pressedScale: 0.86,
                                enableTilt: true,
                                maxTiltAngle: 0.16,
                                duration: const Duration(milliseconds: 170),
                                releaseDuration: const Duration(
                                  milliseconds: 380,
                                ),
                                pressTint: cs.primary,
                                pressTintStrength: 0.10,
                                pressTintRadius: BorderRadius.circular(17),
                                child: SmoothTooltip(
                                  message: Translations.t(
                                    'retry',
                                    context,
                                    'Retry',
                                  ),
                                  child: IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    icon: Icon(
                                      Icons.refresh_rounded,
                                      color: cs.primary,
                                      size: 18,
                                    ),
                                    onPressed: onRetry,
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              )
            : const SizedBox.shrink(key: ValueKey('ai_error_hidden')),
      ),
    );
  }
}

/// Быстрые действия Ады: мелкие чипы, которые подставляют шаблон команды
/// в поле ввода (локальный парсер создаст привычку/задачу/будильник и т.д.
/// мгновенно и без сети).
class _QuickChips extends StatelessWidget {
  final ValueChanged<String> onTap;

  /// Необязательные элементы в начале списка (например, значок веб-поиска
  /// и контекста экрана). Листаются горизонтально вместе с таблетками,
  /// а не приклеены столбом.
  final List<Widget> leading;
  const _QuickChips({required this.onTap, this.leading = const []});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Шаблоны БЕЗ пробела в конце: раньше trailing-пробел вставлялся
    // в поле ввода и выглядел как «странный пробел в конце сообщения».
    final chips = <(String, String, IconData)>[
      (
        Translations.t('aiChipHabit', context, 'Привычка'),
        'Создай привычку',
        Icons.eco_rounded,
      ),
      (
        Translations.t('aiChipTask', context, 'Задача'),
        'Создай задачу',
        Icons.check_circle_outline_rounded,
      ),
      (
        Translations.t('aiChipAlarm', context, 'Будильник'),
        'Поставь будильник на',
        Icons.alarm_rounded,
      ),
      (
        Translations.t('aiChipRC', context, 'Проверка'),
        'Создай проверку реальности',
        Icons.visibility_outlined,
      ),
      (
        Translations.t('aiChipMeal', context, 'Еда'),
        'Запиши приём пищи',
        Icons.restaurant_menu_rounded,
      ),
    ];
    // Keep the seven controls on a retained layer. A drag only moves the
    // viewport, without sliver layout or repainting every glyph and border.
    return RepaintBoundary(
      child: SizedBox(
        height: 40,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(
            context,
          ).copyWith(overscroll: false, scrollbars: false),
          child: SingleChildScrollView(
            // The viewport owns the rebound. No extra Android stretch pass.
            physics: const SteadyScrollPhysics(
              parent: BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
            ),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: RepaintBoundary(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in leading) ...[
                    RepaintBoundary(child: item),
                    const SizedBox(width: 6),
                  ],
                  ...chips
                      .map((chip) {
                        final (label, template, chipIcon) = chip;
                        // Кнопки остаются короткими («Привычка», «Задача»); в поле ввода
                        // уходит команда с заглавной буквы — «Создай привычку».
                        final shown = label;
                        // All five shortcuts stay mounted, including at the scroll edges.
                        return RepaintBoundary(
                          child: PressScale(
                            scrollAxis: Axis.horizontal,
                            pressDelay: const Duration(milliseconds: 75),
                            minTapProgress: .32,
                            pressedScale: 0.93,
                            child: GestureDetector(
                              onTap: () {
                                Haptics.select();
                                // Даже если шаблон когда-то напишут со строчной, в поле
                                // он попадёт с заглавной: «Создай привычку», не «создай».
                                final command = template.isEmpty
                                    ? template
                                    : template[0].toUpperCase() +
                                          template.substring(1);
                                onTap(command);
                              },
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  0,
                                  14,
                                  0,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  // Те же стеклянные таблетки с кровавой кромкой, что у
                                  // разделов и кнопок задачи: чипы больше не «чужой»
                                  // фиолетовой плашкой на фоне чата.
                                  color: Color.lerp(
                                    cs.surface,
                                    cs.primary,
                                    0.06,
                                  )!.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: cs.primary.withValues(alpha: 0.26),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      chipIcon,
                                      size: 15,
                                      color: cs.primary.withValues(alpha: 0.9),
                                    ),
                                    const SizedBox(width: 6),
                                    TiltLabel(
                                      child: Text(
                                        shown,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.1,
                                          color: cs.onSurface.withValues(
                                            alpha: 0.80,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      })
                      .expand((item) => [const SizedBox(width: 6), item])
                      .skip(1),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatefulWidget {
  final bool busy;
  final VoidCallback onTap;
  const _SendButton({required this.busy, required this.onTap});

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton>
    with SingleTickerProviderStateMixin {
  // Пока идёт ответ — сплеш-спиннер плавно вращается.
  late final AnimationController _spin = AnimationController(
    vsync: MotionPrefs.capped(this),
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didUpdateWidget(covariant _SendButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy && !oldWidget.busy) {
      _spin.repeat();
    } else if (!widget.busy && oldWidget.busy) {
      _spin.stop();
      _spin.reset();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Плавное «вдавливание» и закруглённый отклик при зажатии кнопки отправки.
    final control = PressScale(
      enableTilt: false,
      pressTint: cs.primary,
      pressTintStrength: .24,
      pressTintRadius: BorderRadius.circular(48),
      minTapProgress: .76,
      releaseDuration: const Duration(milliseconds: 390),
      releaseCurve: Curves.easeInOutSine,
      pressedScale: 0.90,
      duration: const Duration(milliseconds: 160),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            width: 2.4,
            color: cs.primary.withValues(alpha: .72),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            splashColor: Colors.transparent,
            highlightColor: cs.primary.withValues(alpha: .12),
            onTap: widget.busy
                ? null
                : () {
                    Haptics.light();
                    widget.onTap();
                  },
            // Плавный переход иконок: стрелка ↔ сплеш-спиннер.
            // Без RotationTransition (на слабом GPU поворот при каждой смене
            // «дёргал» переход) — мягкий scale + fade, без overshoot.
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween<double>(begin: 0.82, end: 1).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: widget.busy
                  ? AnimatedBuilder(
                      key: const ValueKey('busy_splash'),
                      animation: _spin,
                      builder: (context, _) => Transform.rotate(
                        angle: _spin.value * 2 * 3.14159,
                        child: Icon(
                          Icons.autorenew,
                          color: cs.primary.withValues(alpha: .82),
                          size: 26,
                        ),
                      ),
                    )
                  : Icon(
                      Icons.arrow_upward_rounded,
                      key: const ValueKey('send_arrow'),
                      color: cs.primary.withValues(alpha: .82),
                      size: 24,
                    ),
            ),
          ),
        ),
      ),
    );
    return SmoothTooltip(
      message: Translations.t('forgeRun', context, 'Send'),
      child: control,
    );
  }
}

/// Закрепы занимают одну строку. Нажатие или свайп листает их по кругу.
class _PinnedBar extends StatefulWidget {
  final List<AiMessage> pinned;
  final ValueChanged<AiMessage> onUnpin;
  const _PinnedBar({required this.pinned, required this.onUnpin});

  @override
  State<_PinnedBar> createState() => _PinnedBarState();
}

class _PinnedBarState extends State<_PinnedBar> {
  late int index = widget.pinned.length - 1;

  @override
  void didUpdateWidget(_PinnedBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pinned.length > oldWidget.pinned.length) {
      index = widget.pinned.length - 1;
    } else {
      index = math.min(index, widget.pinned.length - 1);
    }
  }

  void move(int delta) {
    setState(() => index = (index + delta) % widget.pinned.length);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = widget.pinned[index];
    final count = widget.pinned.length;
    final reduced =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 310);
    final counterStyle = TextStyle(
      fontSize: 11,
      height: 1.2,
      color: cs.onPrimaryContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget number(int value, Alignment alignment) => AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeInOutSine,
      switchOutCurve: Curves.easeInOutSine,
      // Both digits stay flush with the slash. Measure the actual typeface
      // so accessibility text scaling cannot truncate the tenth pin.
      layoutBuilder: (current, outgoing) => Stack(
        alignment: alignment,
        children: [
          ExcludeSemantics(
            child: Opacity(opacity: 0, child: Text('88', style: counterStyle)),
          ),
          ...outgoing,
          ?current,
        ],
      ),
      child: Text(
        '$value',
        key: ValueKey(value),
        style: counterStyle,
        softWrap: false,
      ),
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: .48),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: count > 1 ? () => move(1) : null,
              onHorizontalDragEnd: count > 1
                  ? (d) => move((d.primaryVelocity ?? 0) > 0 ? -1 : 1)
                  : null,
              child: SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Icon(Icons.push_pin_rounded, size: 14, color: cs.primary),
                    SizedBox(
                      width: 34,
                      child: AnimatedOpacity(
                        opacity: count > 1 ? 1 : 0,
                        duration: duration,
                        curve: Curves.easeInOutSine,
                        child: ExcludeSemantics(
                          excluding: count < 2,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              textDirection: TextDirection.ltr,
                              children: [
                                number(index + 1, Alignment.centerRight),
                                Text('/', style: counterStyle),
                                number(count, Alignment.centerLeft),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: duration,
                        switchInCurve: Curves.easeInOutSine,
                        switchOutCurve: Curves.easeInOutSine,
                        child: Align(
                          key: ValueKey(AiChatStore.identity(m)),
                          alignment: Alignment.centerLeft,
                          child: Text(
                            m.displayText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onPrimaryContainer,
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
          SmoothTooltip(
            message: Translations.t('unpinMsg', context, 'Unpin'),
            child: PressScale(
              pressedScale: .85,
              enableTilt: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onUnpin(m),
                child: SizedBox(
                  width: 40,
                  height: 36,
                  child: Icon(Icons.close_rounded, size: 16, color: cs.primary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Плавающее мини-окошко Ады — компактный ЧАТ: шапка с аватаркой, лента
/// последних сообщений и поле ввода. Перемещается пальцем (за шапку),
/// живёт поверх всех экранов и не исчезает при выходе из приложения
/// (режим хранится в prefs). Тап по кнопке «развернуть» плавно открывает
/// полный чат. Скрывается на PIN-локскрине (приватность «недавних»).

String _adaCallRecordHeading(AiMessage message, BuildContext context) {
  final seconds = message.callSeconds ?? 0;
  final minutes = seconds ~/ 60;
  final time = '$minutes.${(seconds % 60).toString().padLeft(2, '0')}';
  return "${Translations.t('adaCallRecord', context)} • $time";
}

/// The latest call's chat entry contains no transcript.
class _AdaCallRecord extends StatefulWidget {
  const _AdaCallRecord({required this.message});

  final AiMessage message;
  @override
  State<_AdaCallRecord> createState() => _AdaCallRecordState();
}

class _AdaCallRecordState extends State<_AdaCallRecord> {
  late int? _rating = AdaCallHistory.ratingFor(widget.message.ts);

  Future<void> _rate(int rating) async {
    if (_rating == rating) return;
    setState(() => _rating = rating);
    Haptics.select();
    await AdaCallHistory.rate(widget.message.ts, rating);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      child: Card(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Icon(
                    Icons.call_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                  Text(_adaCallRecordHeading(widget.message, context)),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  _button(
                    1,
                    Icons.thumb_up_outlined,
                    Icons.thumb_up_rounded,
                    'adaCallRatingUp',
                  ),
                  _button(
                    -1,
                    Icons.thumb_down_outlined,
                    Icons.thumb_down_rounded,
                    'adaCallRatingDown',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(
    int rating,
    IconData icon,
    IconData selectedIcon,
    String label,
  ) {
    final tint = Theme.of(context).colorScheme.primary;
    final motion =
        !MediaQuery.disableAnimationsOf(context) &&
        !MotionPrefs.shouldReduceMotion;
    return PressScale(
      key: ValueKey('ada_call_feedback_press_$rating'),
      enabled: motion,
      pressedScale: 0.92,
      maxTiltAngle: 0.12,
      duration: const Duration(milliseconds: 145),
      releaseDuration: const Duration(milliseconds: 290),
      releaseCurve: Curves.easeInOutCubic,
      child: MergeSemantics(
        child: Semantics(
          label: Translations.t(label, context),
          child: IconButton(
            key: ValueKey('ada_call_feedback_$rating'),
            onPressed: () => unawaited(_rate(rating)),
            isSelected: _rating == rating,
            style: ButtonStyle(
              overlayColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.pressed)) {
                  return tint.withValues(alpha: 0.045);
                }
                if (states.contains(WidgetState.focused)) {
                  return tint.withValues(alpha: 0.08);
                }
                if (states.contains(WidgetState.hovered)) {
                  return tint.withValues(alpha: 0.035);
                }
                return null;
              }),
            ),
            icon: AnimatedSwitcher(
              duration: motion
                  ? const Duration(milliseconds: 220)
                  : Duration.zero,
              child: Icon(
                _rating == rating ? selectedIcon : icon,
                key: ValueKey(_rating == rating),
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
