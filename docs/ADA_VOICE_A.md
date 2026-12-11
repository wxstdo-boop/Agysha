# Ada’s offline Russian voice A

In the Android GitHub APK: **Settings → Ada → Download voice A**.
This is the single local female F voice, not another voice-selection menu.
The model is downloaded once, only when that button is tapped (about 23.5 MB
from the author's official hosting and PyPI). **Remove voice pack** frees the
model storage and restores the installed Android system voice immediately
for new turns. If the pack is absent, invalid, unable to start, or the reply
contains unsupported input, Ada uses the existing offline system TTS.
The F-Droid build intentionally uses system TTS only; there is no download
option or prebuilt neural runtime in that build.

This feature covers synthesis, not speech recognition or access to the
conversation provider. It does not send reply text, microphone audio,
account credentials, or device identifiers to a voice service. Model
files are pinned by revision, hard size limit, and SHA-256, with allowlisted
HTTPS redirects only. The runtime keeps the installed pack in app-private,
non-backed-up storage, and renders audio into the same anonymous, unlinked
descriptor used by Ada's call player. Closing a call invalidates pending
audio and an explicit interrupt keeps the call fade behavior.

The F preset is from [Tiny Voca RU](https://huggingface.co/egnch/tiny-voca-ru)
(Evgeniy Chetvertkov, Apache-2.0), based on tiny-voca by Muhammed Nazeem.
The frontend uses [RUAccent](https://github.com/Den4ikAI/ruaccent) data
and the stress classifier (MIT). [Training dataset](https://huggingface.co/datasets/egnch/tiny-voca-ru-dataset):
CC BY 4.0. All model and runtime notices are in the GitHub APK assets
under `voice_a/`.

During an active Android call, both voice A and system TTS use the
voice-communication audio profile. On Android 12 and later, Ada uses a
connected call-capable headset if available, including one connected after
the call starts. It keeps an already active headset and returns to the phone
receiver on disconnect if no other eligible headset remains. Bluetooth
media-only outputs are not selected as call devices. The call releases
its route on hang-up and does not change music or alarm audio attributes.

Voice A keeps its female model preset. The offline synthesizer uses slightly
different pace, pauses and pitch movement for questions, upbeat reactions
and softer replies. Tonal balance keeps the same speaker. Voice A playback has up to 3 dB of
headroom-aware lift per clip, without changing Android or music volume. Common call words
(звоно́к, звонка́, позвони́ть) use explicit stress. Simple Russian
durations such as “через 2 минуты” stay on Voice A rather than switching engines. If a valid installed
pack starts slowly or fails temporarily, it retries within the same turn
rather than restating the reply with a different voice. Unsupported input
and a missing or invalid pack still use the ordinary offline fallback. This does not
synthesize recorded laughter or read stage directions aloud. In clear
moments of relief it can voice a short “фух” with the same model inside
the phrase, without playing a separate clip.

## Release/device checks

- Install explicitly, disconnect internet, call Ada about a simple subject,
  and interrupt mid-phrase. No package download should occur at startup.
- Check settings after reinstall/upgrade, removal, a corrupt pack, and
  a network interruption. Voice A remains an explicit download.
- On a physical Android device, start a call, press Home, let several pauses
  pass, then ask a question without reopening the app. Check the call
  notification, whether the recognizer plays any system tones, and that
  hang-up stops recording and playback. Repeat with the mic muted and
  verify no speech is sent. Swiping the app out of Recents ends mic access;
  the foreground service must not restart itself after that.
- On a phone with an earpiece, test A and system TTS: use the volume buttons
  during speech, then hang up and confirm music uses the regular speaker
  again. Repeat with a headset already selected and with the app backgrounded.
  Play a long Ada reply, connect a call-capable Bluetooth or USB/wired
  headset mid-reply, then disconnect it; the same call should continue.
- Listen on a real phone for pronunciation and delay. The Android assembly
  must preserve ONNX Runtime JNI names. The full runtime adds roughly 7 MB
  of compressed ARM64 native code; model files are never bundled in the APK.
- The lite Russian frontend reads supported digital clock values and the
  Agysha name locally. Other unsupported number/Latin forms safely fall
  back to the device's offline system voice.
