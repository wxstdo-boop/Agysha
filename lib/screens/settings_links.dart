part of 'settings_screen.dart';

/// Внешние ссылки, окно поддержки, пасхалка версии и очистка кэша.
extension _SettingsLinks on _SettingsScreenState {
  String get _boostyUrl =>
      globalPrefs.getString('boosty_url') ?? 'https://boosty.to/larafut';

  Future<void> _openLink(String url) async {
    final uri = Uri.parse(url);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Окно снизу с выбором способа поддержки: крупные градиентные кнопки
  /// CloudTips и Boosty, каждая открывает свою страницу оплаты. Оформление
  /// строится на цветах ТЕКУЩЕЙ темы — тёмные/светлые темы окно
  /// подхватывает само.
  void _showSupportSheet() {
    showSupportSheet(
      context,
      boostyUrl: _boostyUrl,
      onOpenLink: _openLink,
    );
  }

  /// Пасхалка по долгому нажатию на номер версии: тяжёлый тактильный
  /// отклик, залп конфетти в цветах текущей темы и тост.
  void _onVersionLongPress() {
    Haptics.heavy();
    showConfettiBurst(context);
    showBeautifulSnackBar(
      context,
      message: Translations.t(
        'easterEgg',
        context,
        'Ты нашёл пасхалку. Agysha — свободное приложение.',
      ),
      icon: Icons.celebration_outlined,
      duration: const Duration(milliseconds: 2600),
    );
  }

  Future<void> _openChangelog() async {
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ChangelogScreen()));
  }

  Future<void> _openGitHub() async {
    await _openLink('https://github.com/wxstdo-boop/agysha');
  }

  Future<void> _openGitLab() async {
    // Было: https://gitlab.com/wxstdo/keramika — это ДРУГОЕ приложение. Кнопка
    // «GitLab» в настройках Agysha уводила пользователя в репозиторий Keramika.
    // Зеркала Agysha на GitLab нет: https://gitlab.com/wxstdo/agysha отдаёт
    // редирект на /users/sign_in (403), то есть публичного проекта нет.
    // Поэтому ссылка ведёт на профиль, а не на чужой продукт. Если появится
    // зеркало agysha — поменять на него.
    await _openLink('https://gitlab.com/wxstdo');
  }

  Future<void> _clearCache() async {
    try {
      // Clear in-memory Flutter image cache.
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      // Идёт загрузка обновления — её файлы не трогаем, иначе докачка
      // продолжит писать в удалённый файл и установка сорвётся.
      final progress = UpdateService.downloadProgress.value;
      final downloading = progress > 0 && progress < 1;

      var freed = 0;
      for (final dir in await _cacheDirs()) {
        freed += _purgeDir(dir, skipDownloads: downloading);
      }

      if (mounted) {
        final done = Translations.t('clearCacheDone', context);
        showBeautifulSnackBar(
          context,
          message: freed > 0 ? '$done ${_formatBytes(freed)}' : done,
        );
      }
    } catch (_) {
      if (mounted) {
        showBeautifulSnackBar(
          context,
          message: Translations.t('diagError', context),
          icon: Icons.error_outline,
          iconColor: Colors.red,
        );
      }
    }
  }

  /// Папки, которые считаются кэшем. Временная и кэш-папка приложения на
  /// Android часто совпадают, поэтому пути дедуплицируются: иначе освобождённое
  /// место посчиталось бы дважды.
  Future<List<Directory>> _cacheDirs() async {
    final dirs = <Directory>[];
    final seen = <String>{};
    Future<void> add(Future<Directory?> Function() get) async {
      try {
        final d = await get();
        if (d != null && seen.add(d.path)) dirs.add(d);
      } catch (_) {}
    }

    await add(() async => getTemporaryDirectory());
    await add(() async => getApplicationCacheDirectory());
    await add(() async {
      final docs = await getApplicationDocumentsDirectory();
      return Directory('${docs.path}/updates');
    });
    return dirs;
  }

  /// Удаляет содержимое папки и возвращает, сколько байт освободилось.
  int _purgeDir(Directory dir, {required bool skipDownloads}) {
    if (!dir.existsSync()) return 0;
    var freed = 0;
    for (final entity in dir.listSync()) {
      try {
        if (skipDownloads && entity is File && _isUpdateFile(entity.path)) {
          continue;
        }
        if (entity is File) {
          freed += entity.lengthSync();
          entity.deleteSync();
        } else if (entity is Directory) {
          freed += _dirBytes(entity);
          entity.deleteSync(recursive: true);
        }
      } catch (_) {
        // Файл занят системой — просто оставляем его до следующего раза.
      }
    }
    return freed;
  }

  bool _isUpdateFile(String path) =>
      path.contains('/agysha-') &&
      (path.endsWith('.apk') || path.endsWith('.part'));

  int _dirBytes(Directory dir) {
    var total = 0;
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File) {
          try {
            total += e.lengthSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  /// Размер по-человечески: «12,4 МБ», «860 КБ», «340 Б».
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.round()} КБ';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(1).replaceAll('.', ',')} МБ';
  }
}
