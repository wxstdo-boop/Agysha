import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../services/json_file.dart';
import '../services/prefs.dart';

/// Keep the persisted index space and ordering used by both engines.
const adaAvatarVariantCount = 120;

/// Mirror orientation is encoded in the existing saved index so the
/// call, chat and external overlay always draw the same portrait.
bool adaPortraitIsMirrored(int index) => index.isOdd;

/// Сохранённый индекс варианта (переживает перезапуск; общий для движков).
int savedAdaAvatarIndex() => (globalPrefs.getInt('ada_avatar_variant') ?? 0)
    .clamp(0, adaAvatarVariantCount - 1);

/// Живой индекс значка Ады: ВСЕ аватарки (шапка, пузыри сообщений,
/// плавающее мини-окошко) следят за ним и меняются мгновенно и плавно,
/// где бы их ни нажали. Общий для обоих движков.
final ValueNotifier<int> adaAvatarVariant = ValueNotifier<int>(
  savedAdaAvatarIndex(),
);

/// Перечитывает сохранённый вариант после инициализации prefs.
///
/// Notifier создаётся при первом обращении, а оно может случиться раньше,
/// чем `initPrefs()`: тогда индекс читается как 0 и все аватарки Ады
/// «меняются» на первый вариант. Вызывается из старта, когда prefs уже готов.
void reloadAdaAvatarVariant() {
  try {
    adaAvatarVariant.value = savedAdaAvatarIndex();
  } catch (_) {}
}

/// Сохраняет выбранный индекс (общий для движков) и уведомляет аватарки.
void setAdaAvatarVariant(int index) {
  final v = index.clamp(0, adaAvatarVariantCount - 1);
  adaAvatarVariant.value = v;
  try {
    globalPrefs.setInt('ada_avatar_variant', v);
  } catch (_) {}
}

/// Синхронизация между ДВУМЯ движками (главный чат ↔ мини-окошко):
/// shared_preferences кэширует значение в памяти каждого движка, поэтому
/// пишем состояние в ФАЙЛ (JsonFile читает с диска) — другой движок увидит
/// изменение опросом, без хрупкого канала сообщений.
Future<void> writeAdaSyncState({
  int? avatar,
  String? model,
  int? historyRev,
}) async {
  try {
    final raw = await JsonFile.read('ada_sync_state');
    final map = (raw != null && raw.isNotEmpty)
        ? (jsonDecode(raw) as Map<String, dynamic>)
        : <String, dynamic>{};
    if (avatar != null) map['avatar'] = avatar;
    if (model != null && model.isNotEmpty) map['model'] = model;
    if (historyRev != null) map['historyRev'] = historyRev;
    map['ts'] = DateTime.now().millisecondsSinceEpoch;
    await JsonFile.writeWithSnapshot('ada_sync_state', jsonEncode(map), raw);
  } catch (_) {}
}

/// Читает синхронизированное состояние ({'avatar': int?, 'model': String?}).
Future<Map<String, dynamic>> readAdaSyncState() async {
  try {
    final raw = await JsonFile.read('ada_sync_state');
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    return jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return <String, dynamic>{};
  }
}

/// Общая аватарка чата, звонка и мини-окошка: тональный портрет,
/// который меняется без цветных эмодзи и системных пиктограмм.
class AdaAvatar extends StatelessWidget {
  final double size;
  final int variantIndex;

  /// Нейтральная плита, без примеси акцентного цвета.
  final bool monochrome;
  final bool themedBackground;
  final bool showRing;
  final bool showGlow;
  final bool dimensional;

  const AdaAvatar({
    super.key,
    this.size = 34,
    this.variantIndex = -1,
    this.monochrome = false,
    this.themedBackground = true,
    this.showRing = true,
    this.showGlow = true,
    this.dimensional = false,
  });

  @override
  Widget build(BuildContext context) {
    if (variantIndex >= 0 && variantIndex < adaAvatarVariantCount) {
      return _core(context, variantIndex);
    }
    return ValueListenableBuilder<int>(
      valueListenable: adaAvatarVariant,
      builder: (context, idx, _) => RepaintBoundary(
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 340),
          switchInCurve: Curves.easeInOut,
          switchOutCurve: Curves.easeInOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.center,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(
            key: ValueKey('ada_av_$idx'),
            child: _core(context, idx),
          ),
        ),
      ),
    );
  }

  Widget _core(BuildContext context, int index) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final near = dark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest;
    final far = dark ? cs.surfaceContainerLowest : cs.surfaceContainerHighest;
    final accent = monochrome || !themedBackground ? cs.onSurface : cs.primary;

    final portrait = AdaPortraitGlyph(
      size: size * 0.83,
      variantIndex: index,
      color: Color.lerp(cs.onSurface, accent, dimensional ? 0.17 : 0.26)!,
      relief: showGlow,
    );
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.45, -0.55),
          radius: 1.15,
          colors: <Color>[
            if (dimensional)
              Color.lerp(near, Colors.white, dark ? 0.14 : 0.58)!
            else
              Color.lerp(near, accent, dark ? 0.13 : 0.07)!,
            near,
            dimensional ? Color.lerp(far, cs.shadow, dark ? .15 : .07)! : far,
          ],
          stops: const [0, 0.46, 1],
        ),
        boxShadow: dimensional
            ? [
                BoxShadow(
                  color: cs.shadow.withValues(alpha: dark ? .38 : .16),
                  blurRadius: size * .15,
                  offset: Offset(0, size * .065),
                ),
              ]
            : null,
        border: showRing
            ? Border.all(
                color: cs.onSurface.withValues(alpha: dark ? 0.18 : 0.13),
                width: size < 24 ? 0.7 : 1,
              )
            : null,
      ),
      child: dimensional
          ? Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: dark ? .11 : .48),
                      width: size >= 48 ? 1 : .65,
                    ),
                    gradient: RadialGradient(
                      center: const Alignment(-.58, -.72),
                      radius: .88,
                      colors: [
                        Colors.white.withValues(alpha: dark ? .12 : .50),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                Center(child: portrait),
              ],
            )
          : portrait,
    );
  }
}

/// Рисуем портрет путями, а не шрифтом. У маленького пузыря поверх других
/// приложений та же форма без свечения, маски и полупрозрачного канта.
class AdaPortraitGlyph extends StatelessWidget {
  const AdaPortraitGlyph({
    super.key,
    required this.size,
    required this.variantIndex,
    required this.color,
    this.relief = true,
  });

  final double size;
  final int variantIndex;
  final Color color;
  final bool relief;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _AdaPortraitPainter(variantIndex, color, relief),
  );
}

class _AdaPortraitPainter extends CustomPainter {
  const _AdaPortraitPainter(this.variant, this.ink, this.relief);

  final int variant;
  final Color ink;
  final bool relief;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = size.shortestSide;
    if (edge <= 0) return;
    canvas
      ..save()
      ..translate((size.width - edge) / 2, (size.height - edge) / 2)
      ..scale(edge / 100);
    // Варианты меняют направление пробора и геометрию пряди, но сохраняют
    // узнаваемую форму бюста. На 18 dp убираем тонкие штрихи.
    if (adaPortraitIsMirrored(variant)) {
      canvas
        ..translate(100, 0)
        ..scale(-1, 1);
    }
    final curl = (variant % 5) * 2.2;
    final waves = (variant ~/ 10 % 4) * 1.5;
    final shoulder = (variant ~/ 40 % 3) * 1.8;
    final silhouette = Path()
      ..moveTo(13, 77)
      ..cubicTo(16, 69 + shoulder, 25, 68, 29, 61)
      ..cubicTo(13, 45, 22, 20, 36, 12)
      ..cubicTo(51, 2, 73 + curl, 10, 78, 28)
      ..cubicTo(84, 40, 73, 52, 83 + waves, 64 - waves)
      ..cubicTo(76, 67, 69, 65, 65, 60)
      ..cubicTo(63, 70, 75, 70 + shoulder, 83, 75 + shoulder)
      ..cubicTo(89, 80, 84, 87, 74, 91)
      ..cubicTo(56, 99, 22, 92, 14, 85)
      ..quadraticBezierTo(10, 82, 13, 77)
      ..close();
    // Отрицательное пространство: дуга пробора и открытый профиль. Через
    // них видна сама плита, поэтому миниатюра не зависит от цвета темы.
    final face = Path()
      ..moveTo(61, 25)
      ..cubicTo(56, 35, 40, 33, 37, 46)
      ..cubicTo(35, 54, 41, 58, 46, 62)
      ..quadraticBezierTo(47, 66, 43, 71)
      ..quadraticBezierTo(55, 74, 62, 67)
      ..quadraticBezierTo(55, 65, 56, 60)
      ..quadraticBezierTo(63, 59, 66, 52)
      ..quadraticBezierTo(72, 50, 69, 46)
      ..quadraticBezierTo(64, 42, 66, 37)
      ..quadraticBezierTo(68, 29, 61, 25)
      ..close();
    final artwork = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(silhouette, Offset.zero)
      ..addPath(face, Offset.zero);
    if (relief) {
      final depth = Color.lerp(ink, Colors.black, 0.45)!;
      final light = Color.lerp(ink, Colors.white, 0.38)!;
      canvas.drawPath(
        artwork.shift(const Offset(0, 2)),
        Paint()..color = depth.withValues(alpha: 0.42),
      );
      canvas.drawPath(
        artwork,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [light, ink, depth],
            stops: const [0, 0.58, 1],
          ).createShader(const Rect.fromLTWH(12, 8, 76, 85)),
      );
      if (edge >= 25) {
        final ridge = Path()
          ..moveTo(30, 36)
          ..cubicTo(34, 20, 50, 12, 65, 19 + curl * 0.45);
        canvas.drawPath(
          ridge,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2
            ..color = light.withValues(alpha: 0.52),
        );
      }
    } else {
      canvas.drawPath(artwork, Paint()..color = ink);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AdaPortraitPainter oldDelegate) =>
      oldDelegate.variant != variant ||
      oldDelegate.ink != ink ||
      oldDelegate.relief != relief;
}
