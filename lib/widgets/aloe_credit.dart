import 'package:material_ui/material_ui.dart';
import '../utils/design_tokens.dart';

class AloeCredit extends StatelessWidget {
  const AloeCredit({super.key});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'ex-AloeShat🏍️',
        style: TextStyle(
          color: Theme.of(context).colorScheme.glassText,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 2),
      const DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0x86E02C43),
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        child: SizedBox(width: 72, height: 2.5),
      ),
    ],
  );
}
