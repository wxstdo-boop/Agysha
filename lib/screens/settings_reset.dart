part of 'settings_screen.dart';

/// «Сбросить всё» — плашка под экспортом/импортом.
///
/// Чистит ЗАПИСИ приложения (привычки, задачи, будильники, таймеры, проверки,
/// питание, статистику, шапки ивента, историю Ады), но не настройки, тему,
/// PIN и файлы на устройстве. Без подтверждения не срабатывает: кнопка
/// удаляет данные без пути назад.
extension _SettingsReset on _SettingsScreenState {
  /// Плашка в карточке «Данные» — тот же язык, что у остальных строк:
  /// вдавливание под палец и наклон по глубине, только в алом.
  Widget _resetAllPlate(BuildContext context, ThemeData theme) {
    final radius = BorderRadius.circular(14);
    final error = theme.colorScheme.error;
    return PressScale(
      pressedScale: 0.985,
      curve: Curves.easeInOutSine,
      releaseCurve: Curves.easeInOutSine,
      enableTilt: true,
      // Широкая строка: боковой наклон уводил бы её края за края карточки.
      tiltDepthOnly: true,
      maxTiltAngle: 0.08,
      duration: const Duration(milliseconds: 390),
      releaseDuration: const Duration(milliseconds: 610),
      pressOverlay: pressTintOverlay(radius, color: error, strength: 0.10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: error.withValues(alpha: 0.10),
          border: Border.all(color: error.withValues(alpha: 0.28)),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: radius,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            onTap: _confirmResetAll,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: radius),
              leading: _ThemedSettingIcon(Icons.restart_alt_rounded, color: error),
              title: _SettingsTiltText(
                Translations.t('resetAllData', context, 'Сбросить всё'),
                style: TextStyle(color: error, fontWeight: Weights.bold),
              ),
              subtitle: _SettingsTiltText(
                Translations.t(
                  'resetAllDataSubtitle',
                  context,
                  'Привычки, задачи, будильники, таймеры и остальные записи',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmResetAll() async {
    final ok = await showAgyshaConfirm(
      context,
      title: Translations.t('resetAllConfirmTitle', context, 'Сбросить всё?'),
      body: Translations.t(
        'resetAllConfirmBody',
        context,
        'Удалятся все записи: привычки, задачи, будильники, таймеры, '
            'проверки реальности, питание, статистика, шапки ивента и '
            'история Ады. Настройки, тема, PIN и файлы на устройстве '
            'останутся. Вернуть записи можно только из бэкапа.',
      ),
      icon: Icons.restart_alt_rounded,
      confirmLabel: Translations.t('resetAllAction', context, 'Сбросить'),
      cancelLabel: Translations.t('cancel', context, 'Отмена'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await _resetAllData();
  }

  Future<void> _resetAllData() async {
    // Музыка — до чистки: иначе доигрывающий трек остался бы в шторке.
    unawaited(MusicService().stop(fade: false));
    try {
      await HabitService().resetAll();
      await TaskService().resetAll();
      await AlarmService().resetAll();
      await TimerService().resetAll();
      await RealityCheckService().resetAll();
      await NutritionService().resetAll();
      await CompletionLogService().resetAll();
      await NewYearEventService().resetAll();
      await AiChatStore.clear();
      final voice = AdaVoiceService.instance;
      if (await voice.hasLocalTone && !await voice.setLocalTone(null)) {
        throw StateError('Local voice reset failed');
      }
      await rescheduleAllNotifications();
    } catch (_) {
      if (!mounted) return;
      showBeautifulSnackBar(
        context,
        message: Translations.t(
          'resetAllError',
          context,
          'Не удалось сбросить не всё — попробуй ещё раз',
        ),
        icon: Icons.error_outline,
        iconColor: Theme.of(context).colorScheme.error,
      );
      return;
    }
    if (!mounted) return;
    // refreshApp заменяет стек на стартовый экран: контекст настроек
    // после этого мёртв, поэтому снекбар показываем через корневой контекст.
    await AgyshaApp.of(context).refreshApp();
    final rootCtx = navigatorKey.currentContext;
    if (rootCtx == null || !rootCtx.mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (rootCtx.mounted) {
      showBeautifulSnackBar(
        rootCtx,
        message: Translations.t(
          'resetAllDone',
          rootCtx,
          'Все записи удалены',
        ),
      );
    }
  }
}
