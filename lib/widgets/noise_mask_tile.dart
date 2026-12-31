import 'package:material_ui/material_ui.dart';

import '../l10n/locale_provider.dart';
import '../services/noise_mask_service.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';
import 'volumetric_switch.dart';

/// «Шумоподавление»: тихий дождь в наушниках.
///
/// Смысл — спать в шумном общежитии: тумблер один раз, а дальше дождь
/// сам появляется, когда вставлены наушники, и сам гаснет, когда их
/// вынули. Поэтому в подписи всегда видно, чего сервис ждёт сейчас.
///
/// Плитка отвечает на каждое действие: значок меняется на наушники, пока
/// дождь ждёт гарнитуру, и подсвечивается, пока играет; строка состояния
/// перетекает, а не перещёлкивается; пока рендерится петля — виден
/// маленький круг ожидания.
class NoiseMaskTile extends StatelessWidget {
  static const Color _accent = Color(0xFF64B5F6);

  /// Плитка живёт внутри [devWavyTile] уголка, у которого уже есть своя
  /// отдача и 3D-наклон. Вложенный [PressScale] давал ДВОЙНОЙ наклон и
  /// мигающую синюю подложку — здесь он оставляет только подкраску, а
  /// масштаб и наклон ведёт наружная плашка, как у соседних карточек.
  final bool embedded;

  const NoiseMaskTile({super.key, this.embedded = false});

  static String _text(String code, String ru, String fr, String en) =>
      switch (code) {
        'ru' => ru,
        'fr' => fr,
        _ => en,
      };

  @override
  Widget build(BuildContext context) {
    final code = LocaleProvider.of(context).languageCode;
    var origin = Alignment.center;
    final service = NoiseMaskService.instance;
    final title = _text(
      code,
      'Шумоподавление',
      'Masquage du bruit',
      'Noise mask',
    );
    final hint = _text(
      code,
      'Дождь в наушниках, чтобы уснуть в шумной комнате',
      'Pluie dans le casque pour dormir dans une pièce bruyante',
      'Rain in headphones to sleep in a noisy room',
    );
    return ValueListenableBuilder<bool>(
      valueListenable: service.playing,
      builder: (context, playing, _) => ValueListenableBuilder<bool>(
        valueListenable: service.headphonesConnected,
        builder: (context, headphones, _) => ValueListenableBuilder<bool>(
          valueListenable: service.enabled,
          builder: (context, enabled, _) {
            final waiting = enabled && !headphones;
            final preparing = enabled && headphones && !playing;
            final state = switch ((enabled, headphones, playing)) {
              (false, _, _) => _text(code, 'Выключено', 'Désactivé', 'Off'),
              (true, false, _) => _text(
                code,
                'Включено · ждёт наушников',
                'Activé · en attente du casque',
                'On · waiting for headphones',
              ),
              (true, true, false) => _text(
                code,
                'Включено · готовится дождь',
                'Activé · préparation de la pluie',
                'On · preparing rain',
              ),
              _ => _text(
                code,
                'Включено · дождь играет',
                'Activé · pluie en cours',
                'On · rain is playing',
              ),
            };
            // Значок говорит то же, что и строка: наушники, пока ждём
            // гарнитуру, капля — когда дождь идёт.
            final icon = waiting
                ? Icons.headphones_outlined
                : Icons.water_drop_outlined;
            return Listener(
              onPointerDown: (event) {
                final box = context.findRenderObject();
                if (box is! RenderBox || box.size.isEmpty) return;
                origin = Alignment(
                  2 * event.localPosition.dx / box.size.width - 1,
                  2 * event.localPosition.dy / box.size.height - 1,
                );
              },
              child: PressScale(
                // В уголке масштаб и 3D-наклон ведёт наружная devWavyTile;
                // внутренняя отдача оставляет только синюю подкраску, иначе
                // два наклона складывались и фон «уходил» глубже соседей.
                enableTilt: !embedded,
                pressedScale: embedded ? 1.0 : 0.975,
                curve: Curves.easeInOutSine,
                releaseCurve: Curves.easeInOutSine,
                smoothPressOverlay: true,
                duration: const Duration(milliseconds: 610),
                releaseDuration: const Duration(milliseconds: 850),
                // Подкраска нажатия живёт внутри скругления самой плитки:
                // волна InkWell шла прямоугольником поверх каймы уголка.
                pressOverlay: (_, progress) => DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: RadialGradient(
                      center: origin,
                      radius: .5 + 2.8 * progress,
                      colors: [
                        _accent.withValues(alpha: .16 * progress),
                        _accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 560),
                  curve: Curves.easeInOutSine,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    // Включённая плитка мягко «загорается» подложкой: переход
                    // включения читается целиком, а не только тумблером.
                    color: _accent.withValues(
                      alpha: enabled ? (playing ? 0.10 : 0.07) : 0.0,
                    ),
                  ),
                  // Волна и подсветка InkWell выключены: отклик даёт
                  // PressScale внутри скругления, а ink рисовался
                  // прямоугольником поверх каймы.
                  child: Theme(
                    data: Theme.of(context).copyWith(
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                        ),
                        leading: AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeInOutSine,
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _accent.withValues(
                              alpha: playing ? 0.22 : (enabled ? 0.12 : 0.06),
                            ),
                          ),
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 470),
                              switchInCurve: Curves.easeInOutSine,
                              switchOutCurve: Curves.easeInOutSine,
                              transitionBuilder: (child, animation) =>
                                  ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.82,
                                      end: 1,
                                    ).animate(animation),
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                  ),
                              child: Icon(
                                icon,
                                key: ValueKey(icon),
                                size: 21,
                                color: enabled
                                    ? _accent
                                    : _accent.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ),
                        title: TiltLabel(stable: true, child: Text(title)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TiltLabel(
                              stable: true,
                              child: Text(
                                hint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(height: 2),
                            // Строка состояния перетекает: «ждёт наушников» →
                            // «готовится» → «играет» раньше щёлкала текстом.
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 560),
                              switchInCurve: Curves.easeInOutSine,
                              switchOutCurve: Curves.easeInOutSine,
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.centerLeft,
                                children: <Widget>[...previous, ?current],
                              ),
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.22),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                              child: Row(
                                key: ValueKey(state),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: TiltLabel(
                                      stable: true,
                                      child: Text(
                                        state,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  if (preparing) ...[
                                    const SizedBox(width: 6),
                                    SizedBox.square(
                                      dimension: 12,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.6,
                                        color: _accent.withValues(alpha: .9),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        isThreeLine: true,
                        trailing: RepaintBoundary(
                          child: VolumetricSwitch(
                            value: enabled,
                            onChanged: service.setEnabled,
                            activeColor: _accent,
                            semanticLabel: title,
                            scale: 1.28,
                          ),
                        ),
                        onTap: () => service.setEnabled(!enabled),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
