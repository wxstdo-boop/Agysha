import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;
import '../widgets/stagger_in.dart';
import '../l10n/translations.dart';
import '../models/changelog_entry.dart';
import '../services/update_service.dart';
import '../services/changelog_digest.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';

/// Набор значков для пунктов «Что нового». Значок у каждого пункта СВОЙ и
/// смещается от карточки к карточке (см. [ChangelogScreen._buildCard]):
/// снежинка остаётся одним из многих, а не лицом каждого релиза.
const List<IconData> _changeIcons = [
  Icons.ac_unit_rounded,
  Icons.auto_awesome_rounded,
  Icons.bolt_rounded,
  Icons.palette_rounded,
  Icons.rocket_launch_rounded,
  Icons.tune_rounded,
  Icons.brush_rounded,
  Icons.insights_rounded,
  Icons.speed_rounded,
  Icons.emoji_objects_rounded,
  Icons.architecture_rounded,
  Icons.water_drop_rounded,
  Icons.eco_rounded,
  Icons.sailing_rounded,
  Icons.nightlight_round,
  Icons.auto_fix_high_rounded,
];

/// Экран «Что нового» в двух режимах.
///
/// * [detailed] = false — для обычного человека из настроек: только суть
///   ([digestChangelog] выбрасывает служебные пункты и оставляет по
///   несколько главных на релиз);
/// * [detailed] = true — подробный журнал в уголке разработчика: все
///   релизы и все пункты, без купюр.
///
/// Список берётся из живых GitHub-релизов ([UpdateService.fetchChangelog]),
/// поэтому он не отстаёт от версии приложения. Пока идёт загрузка — тонкая
/// полоса прогресса, а если сети нет — показывается встроенный список
/// последних значимых версий, чтобы экран никогда не был пустым.
class ChangelogScreen extends StatefulWidget {
  /// Подробный журнал для уголка разработчика.
  final bool detailed;

  const ChangelogScreen({super.key, this.detailed = false});

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  List<ChangelogEntry>? _entries;
  bool _loading = true;

  /// Каскадный вход — только для плиток первого кадра. Дальше список строит
  /// карточки по мере прокрутки, и они обязаны появляться сразу: иначе
  /// `StaggerIn` ждёт index * 55 мс (до 600 мс) и дорисовывает ещё 380 мс
  /// фейда, а человек на скорости листания видит пустые места — список
  /// читался как «сломанный».
  bool _entranceDone = false;

  /// Номер показа списка. Входит в ключ карточек, поэтому обновление
  /// журнала (новый релиз) пересоздаёт их и каскадный вход проигрывается
  /// заново — карточки проявляются и сменяются, а не подменяются кадром.
  int _listGen = 0;

  Timer? _entranceTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _scheduleEntranceDone();
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    super.dispose();
  }

  /// Гасит каскад после того, как он отыграл: в ленивом списке карточки,
  /// построенные прокруткой позже, обязаны появляться сразу.
  void _scheduleEntranceDone() {
    _entranceTimer?.cancel();
    _entranceTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() => _entranceDone = true);
    });
  }

  /// Подпись содержимого: версия, дата и пункты каждого релиза. По ней
  /// видно, пришли ли из сети НОВЫЕ данные, или ответ тот же самый —
  /// тогда список не трогаем и ничего не переигрываем.
  String _signature(List<ChangelogEntry>? entries) {
    if (entries == null) return '';
    final b = StringBuffer();
    for (final e in entries) {
      b
        ..write(e.version)
        ..write('|')
        ..write(e.date)
        ..write('|')
        ..write(e.time)
        ..write('|')
        ..write(e.changes.join('~'))
        ..write('\n');
    }
    return b.toString();
  }

  Future<void> _load({bool force = false}) async {
    final fetched = await UpdateService.instance.fetchChangelog(force: force);
    if (!mounted) return;
    final before = _signature(_entries);
    var refreshed = false;
    setState(() {
      // Обновление поверх уже показанного списка не должно подменять его
      // скелетоном: смена целой страницы на «пустую» и обратно читалась как
      // вязкое расплывание. Список остаётся на месте, пока не придут новые
      // данные; при ошибке — тоже остаётся старый, а не экран «нет связи».
      if (fetched != null) {
        refreshed = before.isNotEmpty && _signature(fetched) != before;
        _entries = fetched;
        if (refreshed) _listGen++;
      }
      _loading = false;
      if (refreshed) _entranceDone = false;
    });
    if (refreshed) _scheduleEntranceDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Живой список; если сеть недоступна — встроенный запасной.
    // Живой список; null — ни один источник не ответил (см. _buildOffline).
    final raw = _entries ?? const <ChangelogEntry>[];
    // Обычному человеку — выжимка; в уголке разработчика — полный журнал.
    final entries = widget.detailed ? raw : digestChangelog(raw);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.detailed
              ? Translations.t(
                  'changelogDetailedTitle',
                  context,
                  'Журнал целиком',
                )
              : Translations.t('patchNotes', context),
        ),
        // Задизайненный «Назад» (тултип) — единый стиль со всеми экранами.
        leading: const BackButtonTooltip(),
        centerTitle: true,
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(force: true),
        // Смена «скелет → список» кросс-фейдом, а не кадром: подмена контента
        // читалась как мигание сразу после открытия экрана.
        child: AnimatedSwitcher(
          duration: Motion.normal,
          switchInCurve: Motion.standard,
          switchOutCurve: Curves.easeInCubic,
          child: _loading
              ? const _ChangelogSkeleton(key: ValueKey('changelog_loading'))
              : _entries == null
              ? _buildOffline(theme)
              // ЛЕНИВЫЙ список: живых релизов бывает под сотню, и построение
              // всех карточек одним кадром (ListView(children: […])) держало
              // первый кадр экрана и «съедало» память. ListView.builder строит
              // только видимое + запас, поэтому открытие остаётся мгновенным.
              : ListView.builder(
                  // Ключ постоянный: обновление списка (pull-to-refresh или
                  // новый релиз) меняет его НА МЕСТЕ. Раньше ключ считался от
                  // содержимого, поэтому AnimatedSwitcher кросс-фейдил два
                  // целых списка — текст двоился и «расплывался».
                  key: const ValueKey('changelog_list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(Spacing.md),
                  // Индекс 0 — плашка-заголовок, дальше — карточки релизов.
                  itemCount: entries.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeader(theme, raw.length, entries.length),
                          const SizedBox(height: Spacing.md),
                        ],
                      );
                    }
                    final card = i - 1;
                    // Карточки входят каскадом: длинный список проявляется
                    // мягко, а не возникает одним кадром.
                    return StaggerIn(
                      // Ключ с номером показа: после обновления журнала
                      // карточки монтируются заново и входят каскадом.
                      key: ValueKey('changelog_card_${card}_$_listGen'),
                      index: card,
                      // В ленивом списке анимировать можно только первый
                      // кадр — см. [_entranceDone].
                      animate: !_entranceDone,
                      child: _buildCard(
                        theme,
                        entries[card],
                        cardIndex: card,
                        isLatest: card == 0,
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, int totalReleases, int shownReleases) {
    return PressScale(
      key: const ValueKey('changelog_developing_card'),
      // Плашка «Дорожная карта» живёт в одном языке с
      // карточками релизов: мягкое уменьшение под пальцем и тот же
      // тактильный 3D-наклон, а не «мёртвая» цветная плашка.
      pressedScale: 0.975,
      duration: const Duration(milliseconds: 480),
      releaseDuration: const Duration(milliseconds: 560),
      curve: Curves.easeOutCubic,
      pressedOpacity: 0.96,
      maxTiltAngle: 0.12,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Spacing.lg),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.primaryContainer,
              theme.colorScheme.primaryContainer.withValues(alpha: 0.6),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Заголовок плашки — сразу «Дорожная карта» (без
            // отдельной строки «Список изменений»), а под ним мелким текстом
            // план работ. В конце заголовка — красное сердечко: приложение
            // растёт «с любовью», тем же тёплым акцентом, что и свежий релиз.
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: Translations.t(
                      'patchRoadmapTitle',
                      context,
                      'Roadmap',
                    ),
                  ),
                  const TextSpan(text: '  '),
                  const TextSpan(
                    text: '\u2764',
                    style: TextStyle(color: BrandColors.freshRed),
                  ),
                ],
              ),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: Weights.bold,
              ),
            ),
            const SizedBox(height: Spacing.xxs),
            TiltLabel(
              child: Text(
                widget.detailed
                    // В подробном режиме плашка — счётчик, а не лирика: сразу
                    // видно, сколько релизов подтянулось и сколько показано.
                    ? '${Translations.t('changelogDetailedHint', context, 'Все выпуски и все пункты без купюр')} · '
                          '$shownReleases/$totalReleases'
                    : Translations.t(
                        'patchRoadmap',
                        context,
                        'Minor tweaks, PR in 2027',
                      ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer.withValues(
                    alpha: 0.86,
                  ),
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Карточка одного релиза.
  ///
  /// [cardIndex] — порядковый номер карточки в списке: он сдвигает набор
  /// значков, поэтому у каждого релиза свой первый значок, а не один и тот же
  /// на всех (иначе снежинка снова стала бы «лицом» всего списка).
  ///
  /// [isLatest] — самая свежая версия: её номер мягко подчёркивается
  /// полупрозрачной красной полосой (плавно «прочерчивается» при появлении),
  /// чтобы свежий выпуск читался с первого взгляда.
  Widget _buildCard(
    ThemeData theme,
    ChangelogEntry entry, {
    int cardIndex = 0,
    bool isLatest = false,
  }) {
    // Дата и точное время — через запятую: у авторелизов одной датой
    // выходит по нескольку выпусков подряд, и по одному дню их не различить.
    final stamp = [
      entry.date,
      if (entry.time.isNotEmpty) entry.time,
      // В подробном журнале рядом с версией живёт счётчик пунктов: по нему
      // сразу видно, насколько выпуск «тяжёлый».
      if (widget.detailed) '${entry.changes.length} п.',
    ].where((s) => s.isNotEmpty).join(', ');

    return PressScale(
      // «Отдача» карточки при зажатии: медленное и очень плавное уменьшение,
      // маленькое по величине — карточка мягко «уходит» под палец и так же
      // неспешно возвращается. Быстрый щелчок здесь читался бы дёшево.
      pressedScale: 0.975,
      duration: const Duration(milliseconds: 480),
      releaseDuration: const Duration(milliseconds: 560),
      curve: Curves.easeOutCubic,
      child: Card(
        margin: const EdgeInsets.only(bottom: Spacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(Spacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isLatest)
                    _LatestVersion(version: entry.version)
                  else
                    TiltLabel(
                      child: Text(
                        entry.version,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: Weights.bold,
                        ),
                      ),
                    ),
                  const Spacer(),
                  if (stamp.isNotEmpty)
                    TiltLabel(
                      child: Text(
                        stamp,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Spacing.sm),
              for (var j = 0; j < entry.changes.length; j++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Значок у каждого пункта СВОЙ: набор смещён на номер
                      // карточки, поэтому у каждого релиза свой первый значок
                      // и список не выглядит частоколом одинаковых иконок.
                      Icon(
                        _changeIcons[(j + cardIndex) % _changeIcons.length],
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      // Текст заметки — курсивом: пункты читаются как живая
                      // заметка автора, а не как протокол официального отчёта.
                      Expanded(
                        // Размер — как у обычного bodyMedium: увеличенный
                        // кегль ломал сетку карточки на узких экранах.
                        child: TiltLabel(
                          child: Text(
                            entry.changes[j],
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.4,
                              // Подробный журнал читается как протокол:
                              // курсив — только у тёплой выжимки для человека.
                              fontStyle: widget.detailed
                                  ? FontStyle.normal
                                  : FontStyle.italic,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.94,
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
        ),
      ),
    );
  }

  /// Ни один источник не ответил (нет сети, GitHub режет запросы).
  ///
  /// Раньше здесь подставлялся встроенный список версий 1.6.70–1.6.72: экран
  /// не был пустым, но показывал октябрьские выпуски как свежие — со стороны
  /// это и читалось как «список изменений умер». Честное «нет связи» с
  /// повтором лучше, чем старые новости под видом новых. Как только журнал
  /// хоть раз загрузился, он лежит в prefs и офлайн показывается он же.
  Widget _buildOffline(ThemeData theme) {
    return ListView(
      key: const ValueKey('changelog_offline'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(Spacing.lg),
      children: [
        const SizedBox(height: Spacing.xl),
        Icon(
          Icons.cloud_off_rounded,
          size: 52,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
        ),
        const SizedBox(height: Spacing.md),
        Text(
          Translations.t(
            'changelogOfflineTitle',
            context,
            'Нет связи с GitHub',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: Weights.bold,
          ),
        ),
        const SizedBox(height: Spacing.xs),
        Text(
          Translations.t(
            'changelogOfflineHint',
            context,
            'Журнал собирается из релизов приложения. Проверь соединение и '
                'потяни список вниз — он подтянется.',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
          ),
        ),
        const SizedBox(height: Spacing.lg),
        Center(
          child: FilledButton.icon(
            onPressed: () => _load(force: true),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(Translations.t('retry', context, 'Повторить')),
          ),
        ),
      ],
    );
  }
}

/// Номер САМОЙ СВЕЖЕЙ версии с мягким подчёркиванием.
///
/// Красная полупрозрачная полоса «прочерчивается» слева направо при
/// появлении карточки (scaleX 0→1, easeOutCubic) и остаётся под номером.
/// Рисуется ПОД текстом (Stack + Positioned), поэтому не сдвигает строку
/// и не влияет на соседнюю дату.
class _LatestVersion extends StatefulWidget {
  final String version;

  const _LatestVersion({required this.version});

  @override
  State<_LatestVersion> createState() => _LatestVersionState();
}

class _LatestVersionState extends State<_LatestVersion>
    with SingleTickerProviderStateMixin {
  /// Тот же «кровавый», что у подписи LARAF: свежий релиз помечен тем же
  /// фирменным акцентом, что и сплэш.

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: Weights.bold,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Text(widget.version, style: style),
        Positioned(
          left: 0,
          right: 0,
          bottom: -4,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                // Прочерка слева направо: к моменту окончания контроллера
                // волнистая линия нарисована целиком.
                return SizedBox(
                  height: 5,
                  child: CustomPaint(
                    painter: _WavyUnderlinePainter(
                      progress: Curves.easeOutCubic.transform(_ctrl.value),
                      color: BrandColors.blood.withValues(alpha: 0.5),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Волнистая «извилистая» линия под номером свежей версии.
///
/// Рисуется синусом с плавно убывающей амплитудой к концу: штрих начинается
/// ровно, «дышит» волной в середине и мягко сходит на нет — красивее и
/// живее прямого подчёркивания. [progress] (0..1) задаёт, какая доля линии
/// уже прочерчена.
class _WavyUnderlinePainter extends CustomPainter {
  final double progress;
  final Color color;

  _WavyUnderlinePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || size.width <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final midY = size.height / 2;
    // Амплитуда волны — до 2 px: заметно «извилисто», но не мешает тексту.
    const amp = 2.0;
    final path = Path();
    final steps = (size.width / 2).ceil().clamp(2, 400);
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      if (t > progress) break;
      final x = size.width * t;
      // Волна «живёт» в середине и сходит на нет к обоим краям.
      final envelope = math.sin(math.pi * t);
      final y = midY + amp * envelope * math.sin(t * math.pi * 6);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_WavyUnderlinePainter old) =>
      old.progress != progress || old.color != color;
}

/// Скелет загрузки: три «пустые» карточки-плашки с мягким пульсом.
///
/// Держит высоту и ритм будущего списка, поэтому подмена «скелет → список»
/// читается как догрузка, а не как мигание.
class _ChangelogSkeleton extends StatefulWidget {
  const _ChangelogSkeleton({super.key});

  @override
  State<_ChangelogSkeleton> createState() => _ChangelogSkeletonState();
}

class _ChangelogSkeletonState extends State<_ChangelogSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    // Скелетон-пульс: плавность не важна (это дыхание заглушки), поэтому
    // ему хватает 30 тиков/с — вдвое дешевле на 120-герцовом экране.
    vsync: MotionPrefs.capped(this, fps: 30),
    duration: Motion.ambient,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.colorScheme.onSurface.withValues(alpha: 0.07);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(Spacing.md),
      children: [
        for (var i = 0; i < 3; i++)
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              // Соседние плашки пульсируют вразнобой — скелет «дышит»,
              // а не мигает целиком.
              final v = (0.5 + 0.5 * math.sin(math.pi * (i / 3 + _pulse.value)))
                  .clamp(0.0, 1.0);
              return Padding(
                padding: const EdgeInsets.only(bottom: Spacing.md),
                child: Container(
                  padding: const EdgeInsets.all(Spacing.lg),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(Radii.lg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _bar(base.withValues(alpha: 0.07 + 0.06 * v), 96, 18),
                      const SizedBox(height: Spacing.sm),
                      _bar(base.withValues(alpha: 0.07 + 0.06 * v), 180, 12),
                      const SizedBox(height: Spacing.xs),
                      _bar(base.withValues(alpha: 0.07 + 0.06 * v), 140, 12),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _bar(Color color, double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}
