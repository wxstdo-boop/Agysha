import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../services/installer.dart';
import '../services/update_notice.dart';
import '../services/update_service.dart';
import '../utils/design_tokens.dart' show Motion;
import '../utils/motion_prefs.dart';
import '../utils/snackbar.dart';
import 'squirrel_wheel.dart';
import 'tilt_surface.dart';

/// Компактная таблетка «Обновления» рядом с версией в
/// Настройках.
///
/// По тапу: тихо проверяет GitHub-релиз; если версия новее — спрашивает
/// подтверждение, затем скачивает APK (показывая прогресс прямо в таблетке) и
/// запускает системную установку («предложить установить»). Если обновления
/// нет — тихо сообщает, что версия последняя.
class UpdatePill extends StatefulWidget {
  const UpdatePill({super.key, this.checkForUpdate});

  @visibleForTesting
  final Future<UpdateInfo?> Function(InstalledAppInfo info, String abi)?
  checkForUpdate;

  @override
  State<UpdatePill> createState() => _UpdatePillState();
}

class _UpdatePillState extends State<UpdatePill>
    with SingleTickerProviderStateMixin {
  bool _busy = false;

  /// Колесо и бегущий хомяк всегда видны сразу, без задержек и скрытия на старте
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: 1.0,
  );
  late final Animation<double> _enterCurve = CurvedAnimation(
    parent: _enter,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    if (!MotionPrefs.shouldReduceMotion) _enter.forward();
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  Future<void> _onTap() async {
    if (_busy) return;
    Haptics.light();
    setState(() => _busy = true);
    try {
      final info = await Installer.appInfo();
      if (!mounted) return;
      if (info == null) {
        _toast(
          Translations.t(
            'updateAndroidOnly',
            context,
            'Обновления доступны только в Android-сборке',
          ),
        );
        return;
      }
      final abi = await Installer.supportedAbi();
      final testCheck = widget.checkForUpdate;
      var update = testCheck == null
          ? await UpdateService.instance.check(
              abi: abi,
              currentVersionCode: info.versionCode,
              currentVersionName: info.versionName,
              includePrereleases: false,
            )
          : await testCheck(info, abi);
      // Сеть могла не ответить (403/общий IP), но выпуск уже лежит в кэше
      // прошлой проверки. Кнопка «Обновить» обязана работать и в этом
      // случае, иначе она выглядит сломанной.
      update ??= UpdateService.cachedPendingUpdate();
      if (update != null &&
          UpdateService.compareVersionNames(
                update.versionName,
                info.versionName,
              ) <=
              0) {
        update = null;
      }
      if (!mounted) return;
      final ready = update;
      if (ready == null) {
        pendingUpdate.value = null;
        final latestMsg = Translations.t(
          'updateLatest',
          context,
          'У вас последняя версия',
        );
        _toast('$latestMsg · v${info.versionName}');
        return;
      }
      pendingUpdate.value = ready;
      if (!UpdateService.hasValidSha256(ready.sha256)) {
        _toast(
          Translations.t(
            'updateHashMissing',
            context,
            '\u0423 \u0440\u0435\u043b\u0438\u0437\u0430 \u043d\u0435\u0442 \u043a\u043e\u0440\u0440\u0435\u043a\u0442\u043d\u043e\u0433\u043e SHA-256. \u0423\u0441\u0442\u0430\u043d\u043e\u0432\u043a\u0430 \u043e\u0442\u043c\u0435\u043d\u0435\u043d\u0430.',
          ),
        );
        return;
      }

      UpdateNotice.instance.showOffer(
        context,
        ready,
        onAction: () => unawaited(_installConfirmed(ready)),
      );
    } catch (_) {
      if (mounted) {
        _toast(Translations.t('updateError', context, 'Ошибка обновления'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installConfirmed(UpdateInfo ready) async {
    if (!mounted || _busy) return;
    dismissBeautifulSnackBar(groupKey: 'update');
    setState(() => _busy = true);
    try {
      // Качаем и ставим ОДНИМ вызовом сервиса: работа живёт вне экрана.
      // Ушёл из настроек/свернул приложение — загрузка не обрывается, а
      // установка запускается сама, как только APK готов.
      final outcome = await UpdateNotice.instance.installWithProgress(ready);
      if (!mounted || outcome == null) return;
      switch (outcome) {
        case UpdateOutcome.downloadFailed:
          _toast(
            Translations.t(
              'updateDownloadFailed',
              context,
              'Не удалось скачать обновление',
            ),
          );
        case UpdateOutcome.permissionNeeded:
          _toast(
            Translations.t(
              'updateAllowSource',
              context,
              'Разрешите установку из этого источника и нажмите снова',
            ),
          );
        case UpdateOutcome.installFailed:
          _toast(
            Translations.t(
              'updateInstallFailed',
              context,
              'Не удалось запустить установку',
            ),
          );
        case UpdateOutcome.installed:
          break;
      }
    } catch (_) {
      if (!mounted) return;
      _toast(Translations.t('updateError', context, 'Ошибка обновления'));
    } finally {
      if (mounted) {
        // Вход значка — разовый и уже отыграл; тап его не перезапускает.
        setState(() {
          _busy = false;
        });
      }
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    showBeautifulSnackBar(
      context,
      message: message,
      icon: Icons.downloading_rounded,
      groupKey: 'update',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final badgeTextStyle =
        (theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11)).copyWith(
          fontWeight: FontWeight.w800,
        );
    final recommendedMeasure = TextPainter(
      text: TextSpan(text: 'Recommended', style: badgeTextStyle),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    // +2 — на толщину градиентного кольца (padding 1 с каждой стороны),
    // чтобы содержимое не сжималось относительно прежнего размера.
    final badgeWidth = (recommendedMeasure.width + 18).ceilToDouble() + 2;
    final badgeHeight = (recommendedMeasure.height + 8).ceilToDouble() + 2;
    return ValueListenableBuilder<UpdateInfo?>(
      valueListenable: pendingUpdate,
      builder: (context, update, _) {
        return GestureDetector(
          onTap: _onTap,
          behavior: HitTestBehavior.opaque,
          // Обводка-кольцо как у снекбара: тонкий градиентный край
          // (акцент → третичный) вместо плоской каймы — мягкий перелив по
          // периметру. Кольцо — внешний контейнер, фон — полупрозрачный
          // primaryContainer, сквозь который виден фон строки настроек.
          child: Container(
            height: badgeHeight,
            width: badgeWidth,
            padding: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  cs.primary.withValues(alpha: dark ? 0.60 : 0.45),
                  cs.primary.withValues(alpha: dark ? 0.12 : 0.10),
                  cs.tertiary.withValues(alpha: dark ? 0.48 : 0.30),
                ],
                stops: const <double>[0, 0.55, 1],
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                // Ровно тот же вид, что у бейджа «Recommended» в Настройках:
                // одна альфа на два бейджа. Пользователь просил привести
                // таблетку обновления к этому виду — раньше она была заметно
                // прозрачнее и читалась «другой» плашкой.
                color: cs.primaryContainer.withValues(
                  alpha: dark ? 0.72 : 0.78,
                ),
                borderRadius: BorderRadius.circular(998),
              ),
              child: Row(
                children: [
                  SizedBox(
                    // Окно значка с запасом: белке в колесе есть куда
                    // «набухнуть» на входе, и она не «прищемляется» о край.
                    width: 18,
                    height: 18,
                    // Колесо и белочка рисуются ОДИН раз в постоянные слои
                    // (`RepaintBoundary`), а вращение — это `Transform.rotate`
                    // над готовым растром: GPU лишь вращает закэшированную
                    // картинку, кривые за кадр не пересобираются — значит
                    // «Белка» не «лагает» и не «дрожит», как старый прыгающий
                    // зайчик. Колесо крутится непрерывно и плавно.
                    child: SquirrelWheel(
                      size: 18,
                      color: Colors.black.withValues(alpha: .67),
                      enter: _enterCurve,
                      isSpinning: _busy || update != null,
                      period: Motion.ambient,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TiltLabel(
                        child: Text(
                          Translations.t('updateBadge', context, 'Обновление'),
                          maxLines: 1,
                          softWrap: false,
                          style: badgeTextStyle.copyWith(
                            fontSize: 10,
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
        );
      },
    );
  }
}
