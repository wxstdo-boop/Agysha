# Иконка Агуши

Исходник знака — [agysha-clay.png](agysha-clay.png): мягкий белый пластилин с вмятиной на тёмной глине. В шторке Android используется упрощённый белый силуэт; большая обложка медиауведомления использует полноценную версию.

В корне репозитория запустить `python3 tool/render_brand.py` (Pillow). Получаются иконки Android, iOS, Web, Fastlane и Windows ICO. При замене обложки обновить версию имени кэш-файла в `MusicService.notificationArtUri()`.
