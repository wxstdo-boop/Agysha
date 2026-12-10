# Иконка Agysha

Исходник — [agysha-mark.svg](agysha-mark.svg): восстановленный чёрный знак со стилизованной «А» и четырёхлучевой звездой. Векторный контур масштабируется без увеличения старого PNG. Уведомления используют полную обложку или монохромный силуэт в зависимости от размера.

Запустите `python3 tool/render_brand.py` (Pillow и FFmpeg с librsvg), чтобы пересобрать иконки Android, iOS, Web, Fastlane и Windows. При замене обложки обновите имя кэш-файла в `MusicService.notificationArtUri()`.
