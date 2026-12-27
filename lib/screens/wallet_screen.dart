import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/wallet_api_service.dart';
import '../utils/design_tokens.dart';
import '../utils/snackbar.dart';
import '../widgets/bank_directory.dart';
import '../widgets/wallet_help.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletGarlandPainter extends CustomPainter {
  const _WalletGarlandPainter({required this.progress, required this.colors});

  final double progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(4, 4, size.width - 8, size.height - 8),
          const Radius.circular(Radii.lg),
        ),
      );

    for (final metric in path.computeMetrics()) {
      const bulbCount = 18;
      for (var i = 0; i < bulbCount; i++) {
        final base = i / (bulbCount - 1);
        final distance = metric.length * base;
        final tangent = metric.getTangentForOffset(distance);
        if (tangent == null) continue;
        final wave = (math.sin((progress * math.pi * 2) + i * 1.7) + 1) / 2;
        final color = colors[i % colors.length];
        final bulb = Paint()
          ..color = color.withValues(alpha: 0.42 + wave * 0.58)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(tangent.position, 2.4 + wave * 1.4, bulb);
        canvas.drawCircle(
          tangent.position,
          5.5 + wave * 2,
          Paint()
            ..color = color.withValues(alpha: 0.10 * wave)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WalletGarlandPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _WalletScreenState extends State<WalletScreen>
    with SingleTickerProviderStateMixin {
  final _banks = BankDirectoryController();
  final _api = WalletApiService.instance;
  String _asset = '₽';
  late final AnimationController _garlandController;

  @override
  void initState() {
    super.initState();
    _banks.refresh();
    _garlandController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _banks.dispose();
    _garlandController.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    final fresh = _banks.refresh(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!await fresh && mounted) {
      showBeautifulSnackBar(
        context,
        message: 'Не удалось обновить реестр ЦБ. Сохранён прежний список.',
      );
    }
  }

  // This screen is deliberately read-only. Loading an actual wallet may
  // create one or register credentials; a UI preview must never do either.
  String get _availability => _asset == 'USDT'
      ? 'USDT: кошелёк не подключён'
      : _api.configured
      ? '₽: доступ к кошельку не подтверждён'
      : 'СБП не подключён • рублёвые операции недоступны';

  Future<void> _openNotice({
    required String title,
    required IconData icon,
    required String message,
  }) => showWalletCard(
    context,
    _WalletNotice(title: title, icon: icon, message: message),
    maxHeight: 254,
  );

  Future<void> _topUp() => _openNotice(
    title: 'Пополнение',
    icon: Icons.add_rounded,
    message: '$_availability. Пополнение недоступно в режиме просмотра. '
        'Платёж не создан.',
  );

  Future<void> _withdraw() => _openNotice(
    title: 'Вывод средств',
    icon: Icons.outbox_rounded,
    message: '$_availability. Вывод недоступен в режиме просмотра. '
        'Средства не списаны.',
  );

  Future<void> _checkSbp() => _openNotice(
    title: 'Подключить СБП',
    icon: Icons.qr_code_rounded,
    message: _api.configured
        ? 'СБП пока недоступна. Подключение и право на операции '
            'не подтверждены.'
        : 'СБП пока недоступна. Банк ещё не подключён к кошельку.',
  );

  Future<void> _settings() => _openNotice(
    title: 'Настройки кошелька',
    icon: Icons.settings_rounded,
    message: 'Режим просмотра. Баланс и история недоступны до '
        'подтверждённого подключения. Переключение валют лишь меняет '
        'представление, не переводит и не обменивает деньги.',
  );

  Widget _currency(String value) {
    final theme = Theme.of(context);
    final selected = _asset == value;
    return Semantics(
      selected: selected,
      child: _WalletPress(
        onTap: () => setState(() => _asset = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeInOutSine,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: .17)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          child: TiltLabel(
            child: Text(
              value,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _balanceCard(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onPrimaryContainer;
    final balance = '— $_asset';
    return AnimatedBuilder(
      animation: _garlandController,
      builder: (context, child) => CustomPaint(
        painter: _WalletGarlandPainter(
          progress: _garlandController.value,
          colors: [
            theme.colorScheme.primary,
            theme.colorScheme.tertiary,
            theme.colorScheme.secondary,
          ],
        ),
        child: child,
      ),
      child: RepaintBoundary(
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.fromLTRB(
            Spacing.lg,
            Spacing.lg,
            Spacing.lg,
            Spacing.md,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                theme.colorScheme.primaryContainer,
                theme.colorScheme.secondaryContainer,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(Radii.lg),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.primary.withValues(alpha: .16),
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TiltLabel(
                      child: Text(
                        'Баланс кошелька',
                        style: theme.textTheme.labelLarge?.copyWith(color: color),
                      ),
                    ),
                  ),
                  _WalletPress(
                    onTap: _settings,
                    child: Semantics(
                      label: 'Настройки кошелька',
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.settings_rounded, size: 22),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Row(
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 420),
                      switchInCurve: Curves.easeInOutSine,
                      switchOutCurve: Curves.easeInOutSine,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: SizedBox(
                        key: ValueKey(balance),
                        width: double.infinity,
                        child: TiltLabel(
                          child: Text(
                            balance,
                            textAlign: TextAlign.left,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.8,
                              color: color,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .06),
                      borderRadius: BorderRadius.circular(Radii.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [_currency('USDT'), _currency('₽')],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Spacing.sm),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                switchInCurve: Curves.easeInOutSine,
                switchOutCurve: Curves.easeInOutSine,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, ?current],
                ),
                child: TiltLabel(
                  key: ValueKey(_availability),
                  child: Text(
                    _availability,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: color.withValues(alpha: .78),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: _WalletPress(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 82),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24),
              const SizedBox(height: Spacing.xs),
              TiltLabel(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('AGYЛЁК🦊'),
        leading: const BackButtonTooltip(),
        centerTitle: true,
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            Spacing.lg,
            Spacing.sm,
            Spacing.lg,
            32,
          ),
          children: [
            _balanceCard(context),
            const SizedBox(height: Spacing.md),
            Stack(
              children: [
                const Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(child: _WalletSnow()),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _actionButton(
                          icon: Icons.add_rounded,
                          label: 'Пополнить',
                          onTap: _topUp,
                        ),
                        const SizedBox(width: Spacing.sm),
                        _actionButton(
                          icon: Icons.help_outline_rounded,
                          label: 'Как снять 115 и 161?',
                          onTap: () =>
                              showWalletCard(context, const WalletHelp()),
                        ),
                        const SizedBox(width: Spacing.sm),
                        _actionButton(
                          icon: Icons.outbox_rounded,
                          label: 'Вывести',
                          onTap: _withdraw,
                        ),
                      ],
                    ),
                    const SizedBox(height: Spacing.lg),
                    _WalletPress(
                      onTap: _checkSbp,
                      slow: true,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 76),
                        padding: const EdgeInsets.symmetric(
                          horizontal: Spacing.md,
                          vertical: Spacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(Radii.lg),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.qr_code_rounded,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: Spacing.md),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TiltLabel(
                                    child: Text(
                                      'Подключить СБП',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  TiltLabel(
                                    child: Text(
                                      _api.configured
                                          ? 'Подключение не подтверждено'
                                          : 'Банк пока не подключён',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: Spacing.lg),
                    Text(
                      'История',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: Spacing.sm),
                    const Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(Icons.receipt_long_rounded),
                        title: Text('История недоступна'),
                        subtitle: Text('Подключение кошелька не подтверждено'),
                      ),
                    ),
                    const SizedBox(height: Spacing.lg),
                    BankDirectorySection(controller: _banks),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared text-stable tactile feedback for the wallet's action surfaces.
class _WalletPress extends StatelessWidget {
  const _WalletPress({
    required this.onTap,
    required this.child,
    this.slow = false,
  });

  final bool slow;

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: PressScale(
        pressedScale: .90,
        duration: Duration(milliseconds: slow ? 520 : 430),
        releaseDuration: Duration(milliseconds: slow ? 760 : 680),
        curve: Curves.easeInOutSine,
        releaseCurve: Curves.easeInOutSine,
        enableTilt: true,
        softTilt: true,
        maxTiltAngle: 0.16,
        scrollAxis: Axis.vertical,
        repeatGuard: Duration.zero,
        minTapProgress: .22,
        child: child,
      ),
    ),
  );
}

class _WalletNotice extends StatelessWidget {
  const _WalletNotice({
    required this.title,
    required this.icon,
    required this.message,
  });

  final String title;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: TiltLabel(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(message, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
        const SizedBox(height: 14),
        _WalletPress(
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            padding: const EdgeInsets.all(12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: const TiltLabel(child: Text('Понятно')),
          ),
        ),
      ],
    );
  }
}

class _WalletSnow extends StatefulWidget {
  const _WalletSnow();
  @override
  State<_WalletSnow> createState() => _WalletSnowState();
}

class _WalletSnowState extends State<_WalletSnow>
    with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Snowfall(
      _cycle,
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white
          : const Color(0xff468bc8),
    ),
  );
}

class _Snowfall extends CustomPainter {
  _Snowfall(this.clock, this.color) : super(repaint: clock);
  final Animation<double> clock;
  final Color color;
  static final _flake = Path()
    ..moveTo(-3, 0)
    ..lineTo(3, 0)
    ..moveTo(-1.5, -2.6)
    ..lineTo(1.5, 2.6)
    ..moveTo(-1.5, 2.6)
    ..lineTo(1.5, -2.6);
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // One whole wrap with zero velocity at each end and a quiet hold.
    final u = ((clock.value - .10) / .80).clamp(0.0, 1.0);
    final phase = u - math.sin(2 * math.pi * u) / (2 * math.pi);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = 0; i < 64; i++) {
      final wave = phase * 2 * math.pi;
      final drift = (i * .754877666) % 1;
      final fall = phase + .11 * (math.sin(wave + i) - math.sin(i.toDouble()));
      final y = (i * .618034 + fall * (i % 5 == 0 ? 2 : 1)) % 1;
      final edge = (math.min(y, 1 - y) * 18).clamp(0.0, 1.0);
      ink.color = color.withValues(alpha: edge * (.17 + .045 * (i % 4)));
      final x =
          ((i * .754878 + .03) % 1) * size.width +
          (5 + drift * 13) * math.sin(wave * (1 + i % 3) + i);
      canvas.save();
      canvas.translate(x, y * size.height);
      canvas.rotate(i + wave * (i.isEven ? 1 : -1));
      canvas.scale(.47 + .13 * (i % 4));
      canvas.drawPath(_flake, ink);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Snowfall old) => color != old.color || clock != old.clock;
}
