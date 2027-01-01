part of 'settings_screen.dart';

/// Диагностика и уголок разработчика.
extension _SettingsSectionDiagnostics on _SettingsScreenState {
  /// Раздел списка настроек. Живёт отдельно, чтобы build оставался читаемым.
  List<Widget> _settingsDiagnosticsSection(
    BuildContext context,
    AgyshaAppState appState,
    ThemeData theme,
  ) => <Widget>[
    const SizedBox(height: 8),
    _searchable(
      const [
        'рай разработчика',
        'уголок разработчика',
        'разработчик',
        'отладка',
        'developer',
        'debug',
        'tools',
      ],
      SizeTransition(
        sizeFactor: _perfScale,
        axis: Axis.vertical,
        child: FadeTransition(
          opacity: _perfFade,

          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: PressScale(
              pressedScale: .966,
              softTilt: true,
              minTapProgress: .32,
              enableTilt: true,
              // Кнопка уголка — такая же карточка, как соседние: полный
              // 3D-наклон, а не только «глубина». Раньше tiltDepthOnly
              // выключал боковую составляющую, и зажатие читалось плоским.
              maxTiltAngle: 0.16,
              curve: Curves.easeInOutCubic,
              releaseCurve: Curves.easeInOutCubic,
              smoothPressOverlay: true,
              duration: const Duration(milliseconds: 820),
              releaseDuration: const Duration(milliseconds: 1020),
              // Подкраска нажатия — своим слоем внутри того же скругления.
              pressOverlay: pressTintOverlay(
                BorderRadius.circular(16),
                color: theme.colorScheme.primary,
                strength: 0.10,
              ),
              child: Container(
                // Заливка и кайма — ОДНИМ BoxDecoration. Раньше рамка рисовалась
                // отдельным слоем поверх заливки: при нажатии две отрисовки
                // расходились по скруглению, и по бокам проступал фон.
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.22 : 0.32,
                  ),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: theme.brightness == Brightness.dark ? 0.16 : 0.24,
                    ),
                    width: 1.0,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    // Отклик — только слой PressScale: ink-волна и highlight
                    // рисовались прямоугольной подложкой поверх каймы.
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    onTap: _showDevToolsScreen,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      leading: const CanaryIcon(size: 40),
                      title: _SettingsTiltText(_developerCornerTitle(context)),
                      trailing: const Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    _searchable(
      const [
        'данные',
        'экспорт',
        'импорт',
        'резервная копия',
        'лицензия',
        'data',
        'export',
        'import',
        'backup',
        'license',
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
                  Icon(
                    Icons.backup_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  TiltLabel(
                    stable: true,
                    child: Text(
                      Translations.t('data', context),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PressScale(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  // Значок плавно меняется при включении/выключении:
                  // контурные часы → залитые + галочка, с fade и «попом».
                  // Значок автоэкспорта плавно меняется при включении/выключении:
                  // чистый кроссфейд (без «попа»-масштаба, который дёргал) между
                  // двумя РАЗНЫМИ значками — ещё и цвет мягко анимируется, чтобы
                  // переход был ощутимо плавным, а не щелчком.
                  leading: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 490),
                    switchInCurve: Curves.easeInOutCubic,
                    switchOutCurve: Curves.easeInOutCubic,
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: Icon(
                      _autoExport
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_sync_outlined,
                      key: ValueKey('autoexport_$_autoExport'),
                      size: 22,
                      color: theme.colorScheme.primary.withValues(
                        alpha: _autoExport ? 1.0 : 0.55,
                      ),
                    ),
                  ),
                  title: _SettingsTiltText(
                    Translations.t('autoExport', context),
                  ),
                  subtitle: _SettingsTiltText(
                    Translations.t('autoExportHourly', context),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () async {
                    final newVal = !_autoExport;
                    await SettingsService.saveAutoExport(newVal);
                    _refresh(() => _autoExport = newVal);
                    if (newVal) {
                      startAutoExport(runImmediately: true);
                    } else {
                      stopAutoExport();
                    }
                  },
                  trailing: VolumetricSwitch(
                    value: _autoExport,
                    semanticLabel: Translations.t('autoExport', context),
                    onChanged: (v) async {
                      await SettingsService.saveAutoExport(v);
                      _refresh(() => _autoExport = v);
                      if (v) {
                        startAutoExport(runImmediately: true);
                      } else {
                        stopAutoExport();
                      }
                    },
                    activeColor: theme.colorScheme.primary,
                  ),
                ),
              ),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PressScale(
                      pressedScale: 0.95,
                      maxTiltAngle: 0.1,
                      child: FilledButton.tonalIcon(
                        onPressed: _exportData,
                        icon: const _TransferGlyph(outgoing: true),
                        label: TiltLabel(
                          stable: true,
                          child: Text(
                            Translations.t('export', context),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSecondaryContainer
                                  .withValues(alpha: .78),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PressScale(
                      pressedScale: 0.95,
                      maxTiltAngle: 0.1,
                      child: FilledButton.tonalIcon(
                        onPressed: _importData,
                        icon: const _TransferGlyph(outgoing: false),
                        label: TiltLabel(
                          stable: true,
                          child: Text(
                            Translations.t('import', context),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSecondaryContainer
                                  .withValues(alpha: .78),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // «Сбросить всё» — сразу под экспортом: чистка записей без
              // пути назад, поэтому только через подтверждение.
              _resetAllPlate(context, theme),
            ],
          ),
        ),
      ),
    ),
  ];
}

class _TransferGlyph extends StatelessWidget {
  const _TransferGlyph({required this.outgoing});
  final bool outgoing;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(21),
    painter: _TransferPainter(
      outgoing,
      IconTheme.of(context).color ?? Theme.of(context).colorScheme.primary,
    ),
  );
}

class _TransferPainter extends CustomPainter {
  const _TransferPainter(this.outgoing, this.color);
  final bool outgoing;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTWH(2, 8, 17, 11),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(box, Paint()..color = color.withValues(alpha: .12));
    canvas.drawPath(
      Path()
        ..moveTo(6, 8)
        ..lineTo(5, 8)
        ..quadraticBezierTo(2, 8, 2, 11)
        ..lineTo(2, 16)
        ..quadraticBezierTo(2, 19, 5, 19)
        ..lineTo(16, 19)
        ..quadraticBezierTo(19, 19, 19, 16)
        ..lineTo(19, 11)
        ..quadraticBezierTo(19, 8, 16, 8)
        ..lineTo(15, 8),
      pen,
    );
    canvas.drawLine(const Offset(10.5, 2), const Offset(10.5, 13), pen);
    final y = outgoing ? 2.0 : 13.0;
    final tail = outgoing ? 5.5 : 9.5;
    canvas.drawPath(
      Path()
        ..moveTo(7, tail)
        ..lineTo(10.5, y)
        ..lineTo(14, tail),
      pen,
    );
    canvas.drawLine(
      const Offset(8, 16),
      const Offset(13, 16),
      pen..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_TransferPainter old) =>
      old.color != color || old.outgoing != outgoing;
}
