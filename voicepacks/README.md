# Край

Первый пакет создаётся из пяти синтетических фраз TinyVoca RU F с тёплой окраской. Приложение загружает его только по нажатию в настройках. После загрузки синтез и перенос тембра выполняются на устройстве. Приватные профили сюда не входят.

Пакет содержит заголовок AGYTONE1, 256 значений Float32 LE, SHA-256 профиля и модель OpenVoice с поканальными весами INT8. Основа модели взята из [экспорта seasonstudio](https://huggingface.co/seasonstudio/openvoice_tone_clone_onnx/tree/abb763f5399bed4a70b79f65915259f285b1956b). Сведения об авторах и лицензии см. в LICENSE-OpenVoice и android/app/src/neuralVoice/assets/voice_a/ATTRIBUTION.txt.
