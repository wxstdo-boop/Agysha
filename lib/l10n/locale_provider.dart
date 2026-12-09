import 'package:material_ui/material_ui.dart';

class LocaleProvider extends InheritedWidget {
  final Locale locale;

  const LocaleProvider({super.key, required this.locale, required super.child});

  static const List<String> _supported = ['en', 'ru', 'fr'];

  static Locale resolve(String languageCode) {
    // Настройки могли не догрузиться (зависший канал, первый запуск):
    // неизвестный код — это «системный», а не `Locale('')` (та падает
    // ассертом и оставляет белый экран).
    if (languageCode != 'system' && _supported.contains(languageCode)) {
      return Locale(languageCode);
    }
    // Use PlatformDispatcher for web compatibility (Platform.localeName crashes on web)
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final candidates = [dispatcher.locale, ...dispatcher.locales];
    for (final l in candidates) {
      final langCode = l.languageCode;
      if (langCode.startsWith('ru')) return const Locale('ru');
      if (langCode.startsWith('fr')) return const Locale('fr');
      if (_supported.contains(langCode)) return Locale(langCode);
    }
    // Если ничего не подошло — дефолт русский
    return const Locale('ru');
  }

  static Locale of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<LocaleProvider>();
    // Виджет может строиться вне корня приложения (превью, виджет-тест,
    // отдельный фрагмент): падать на этом нельзя, отдаём локаль системы.
    return provider?.locale ??
        Localizations.maybeLocaleOf(context) ??
        WidgetsBinding.instance.platformDispatcher.locale;
  }

  @override
  bool updateShouldNotify(LocaleProvider oldWidget) {
    return locale != oldWidget.locale;
  }
}
