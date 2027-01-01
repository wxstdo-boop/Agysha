import '../utils/page_transitions.dart' show BackPreview;

import 'package:material_ui/material_ui.dart';

import '../l10n/translations.dart';
import '../utils/context_menu.dart';
import '../utils/name_text.dart';
import '../utils/wide_dash_controller.dart';
import '../utils/wide_dash_formatter.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';
import 'smooth_char_counter.dart';
import 'smooth_typing.dart';

/// The shared rename sheet for categories and music tracks. The dialog owns
/// the editing controller until its exit transition unmounts the field.
Future<String?> showRenameItemDialog(
  BuildContext context, {
  required String value,
  required String title,
  required String label,
  required int maxLength,
  bool waitForExit = false,
  bool showCounter = true,
}) async {
  ModalRoute<dynamic>? route;
  final result = await showDialog<String>(
    context: context,
    builder: (context) {
      route = ModalRoute.of(context);
      return BackPreview(
        child: _RenameItemDialog(
          value: value,
          title: title,
          label: label,
          maxLength: maxLength,
          showCounter: showCounter,
        ),
      );
    },
  );
  // Start the title transition when it is actually visible, not behind the
  // dialog's reverse transition and dimmed barrier.
  if (waitForExit && result != null) await route?.completed;
  return result;
}

class _RenameItemDialog extends StatefulWidget {
  const _RenameItemDialog({
    required this.value,
    required this.title,
    required this.label,
    required this.maxLength,
    required this.showCounter,
  });

  final String value;
  final String title;
  final String label;
  final int maxLength;
  final bool showCounter;

  @override
  State<_RenameItemDialog> createState() => _RenameItemDialogState();
}

class _NameController extends WideDashController {
  _NameController({super.text});

  @override
  TextStyle styleForGlyph(TextStyle base, String glyph) =>
      nameGlyphStyle(super.styleForGlyph(base, glyph), glyph);
}

class _RenameItemDialogState extends State<_RenameItemDialog> {
  late final _controller = _NameController(text: widget.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 320,
      child: AnimatedSize(
        alignment: Alignment.topCenter,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 360),
        curve: Curves.easeInOutSine,
        child: SmoothTyping(
          smoothCursor: true,
          controller: _controller,
          builder: (style) => TextField(
            showCursor: !SmoothTyping.animatedCaret(context),
            selectionControls: SmoothTyping.balls(context),
            style: style,
            cursorOpacityAnimates: true,
            magnifierConfiguration: TextMagnifierConfiguration.disabled,
            controller: _controller,
            contextMenuBuilder: minimalContextMenuBuilder,
            maxLines: widget.showCounter ? 1 : 2,
            textInputAction: TextInputAction.done,
            maxLength: widget.maxLength,
            enableSuggestions: false,
            autocorrect: false,
            buildCounter: widget.showCounter ? smoothCharCounterBuilder : null,
            inputFormatters: [WideDashFormatter()],
            decoration: InputDecoration(
              labelText: widget.label,
              counterText: widget.showCounter ? null : '',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ),
      ),
    ),
    actions: [
      PressScale(
        pressedScale: 0.96,
        duration: const Duration(milliseconds: 200),
        releaseDuration: const Duration(milliseconds: 340),
        child: TextButton(
          onPressed: () => Navigator.pop(context),
          child: TiltLabel(child: Text(Translations.cancelOf(context))),
        ),
      ),
      PressScale(
        curve: Curves.easeInOutSine,
        pressedScale: 0.94,
        duration: const Duration(milliseconds: 200),
        releaseDuration: const Duration(milliseconds: 340),
        pressOverlay: pressGloss(BorderRadius.circular(999), strength: 0.12),
        maxTiltAngle: 0.14,
        child: TextButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: TiltLabel(child: Text(Translations.saveOf(context))),
        ),
      ),
    ],
  );
}
