package com.wetcorp.agysha

import android.app.DownloadManager
import android.app.NotificationManager
import android.app.StatusBarManager
import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.SystemClock
import android.provider.MediaStore
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.LinkedHashSet
import java.util.Locale
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import flutter.overlay.window.flutter_overlay_window.FlutterOverlayWindowPlugin
import flutter.overlay.window.flutter_overlay_window.OverlayService
import java.security.MessageDigest
import java.io.File
import java.io.FileOutputStream
import com.wetcorp.agysha.voice.AdaVoiceOutcome
import com.wetcorp.agysha.voice.AndroidAdaVoice

class MainActivity : AudioServiceActivity() {
    private val CHANNEL = "com.wetcorp.agysha/alarm_payload"
    private val HAPTICS_CHANNEL = "com.wetcorp.agysha/haptics"
    private val LAUNCH_CHANNEL = "com.wetcorp.agysha/launch"
    private val DISPLAY_CHANNEL = "com.wetcorp.agysha/display"
    private val DYNAMIC_COLOR_CHANNEL = "com.wetcorp.agysha/dynamic_color"
    private val SPEECH_CHANNEL = "com.wetcorp.agysha/speech"
    private val TTS_CHANNEL = "com.wetcorp.agysha/tts"
    private val SPEECH_PERMISSION_REQUEST = 0x51A7
    // Свои коды ошибок для событий, которых нет у SpeechRecognizer.
    private val ERROR_UNAVAILABLE = -1
    private val ERROR_PERMISSION = -2
    private val ERROR_CLIENT = 5
    private val LIFECYCLE_PREFS = "agysha_lifecycle"
    private val TASK_CLOSED_KEY = "task_closed"

    /** Ключ в updatePrefs: приложение подняли кнопкой «Обновить» из шторки. */
    private val PENDING_UPDATE_ACTION = "pending_action"

    private var methodChannel: MethodChannel? = null
    private var alarmPreview: AlarmPreview? = null
    private var launchChannel: MethodChannel? = null
    private var speechChannel: MethodChannel? = null
    private var ttsChannel: MethodChannel? = null

    // Голосовой звонок Аде: системный распознаватель речи и TTS.
    private val adaCallForegroundOwner = Any()
    private val adaCallAudioRoute = lazy {
        getSystemService(AudioManager::class.java)?.let(::AdaCallAudioRoute)
    }
    private var priorAdaVolumeStream: Int? = null
    private var adaCallActivityVisible = false
    private var speechRecognizer: SpeechRecognizer? = null
    private var speechGeneration = 0
    private var speechWatch: Runnable? = null
    private val directMic = AdaDirectMic(Build.BRAND, Build.MANUFACTURER)
    private var speechStalls = 0
    private var usingLocalSpeech = false
    private var adaContinuousSpeech: AdaContinuousRecognizer? = null
    private val adaContinuousRecovery = AdaContinuousRecovery()
    private var speechLanguage = "ru-RU"
    private var speechLastLevelAt = 0L
    private val speechMain = Handler(Looper.getMainLooper())
    private val adaRouteExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var pendingSpeechStartRun: Runnable? = null
    private var pendingSpeechStart: (() -> Unit)? = null
    private var pendingSpeechDenied: (() -> Unit)? = null

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsFailed = false
    private var pendingTtsText: String? = null
    private var pendingTtsLanguage = "ru"
    private var ttsRate = 0.98f
    private var ttsSoftVoiceId: String? = null
    private var nextTtsId = 0L
    private var activeTtsId: String? = null
    // Direct system speak has no MediaPlayer route to inspect. Protect the
    // microphone from queue time, not only after its asynchronous onStart.
    @Volatile private var directTtsMayBeAudible = false
    @Volatile private var directTtsTailUntil = 0L
    private val adaPlayback by lazy {
        AdaCallPlayback(cacheDir) { noteAdaAudible() }
    }

    private fun noteAdaAudible() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) adaContinuousSpeech?.beforeAudible()
    }
    private val adaVoiceADelegate = lazy { AndroidAdaVoice(applicationContext, adaPlayback) }
    private val adaVoiceA by adaVoiceADelegate
    private var pendingTtsFallback: String? = null

    // Тап по пузырю Ады поднимает Agysha с меткой в intent'е. Метка живёт
    // до первого запроса из Dart: на холодном старте движок ещё не готов
    // её принять, и без этого флага чат не открывался вообще.
    private var pendingOpenAdaChat = false

    /** Extra ярлыка долгого нажатия и плитки в шторке (см. shortcuts.xml). */
    private val EXTRA_OPEN_ADA_CHAT = "agysha_open_ada_chat"

    /** Окно висит над ключгейрдом ради чата Ады — снимаем, когда ушли в фон. */
    private var adaOverLock = false

    /** Задачу убрали из недавних — Dart должен подняться заново (см. onDestroy). */
    private var taskClosedAfterDestroy = false

    /**
     * Была ли активность уже создана в этом процессе.
     *
     * По ней отличаем первый холодный старт от повторного подъёма активности,
     * когда движок `audio_service` пережил смахивание из недавних. Во втором
     * случае `onCreate` обязан выставить метку «задачу закрыли», иначе новый
     * запуск показывал бы старый экран вместо сплэша.
     */
    private companion object {
        private var activityCreatedOnce = false
        // The Flutter engine can outlive an Android activity. Restore its
        // solid backdrop before the new surface has drawn its first frame.
        private var lastFlutterSurface: Int? = null

        // Женские имена голосов российских движков (RHVoice, Google -ruf и др.).
        val FEMININE_VOICE_NAMES = setOf(
            "anna", "alena", "alyona", "elena", "elen", "irina", "katya", "ksenia",
            "daria", "julia", "yulia", "masha", "maria", "milena", "natasha",
            "анна", "ирина", "алёна", "елена", "милена", "оксана", "наталья",
            "mariya", "oksana", "victoria", "arina", "evgeniya",
            "olga", "svetlana", "tatiana", "tatyana", "vera", "lena", "nina",
        )
    }

    private fun captureOpenAdaChat(intent: Intent?) {
        if (intent == null) return
        if (!intent.getBooleanExtra(EXTRA_OPEN_ADA_CHAT, false)) return
        intent.removeExtra(EXTRA_OPEN_ADA_CHAT)
        pendingOpenAdaChat = true
        // Приложение уже на экране — команду можно отдать сразу. Если Dart
        // ещё не слушает канал, флаг останется и его заберут при старте.
        launchChannel?.invokeMethod("open_ada_chat", null)
    }

    /**
     * Ярлык и плитка Ады открывают чат ПОВЕРХ PIN-экрана телефона.
     *
     * Без этого окно приложения показывается только после разблокировки:
     * человек жмёт «Ада», видит набор PIN и решает, что ярлык не работает.
     * `setShowWhenLocked` разрешает окну висеть над ключгейрдом и получать
     * касания, `setTurnScreenOn` зажигает экран, если телефон лежал с
     * погасшим. Ключгейрд при этом НЕ снимаем (в отличие от будильника) —
     * PIN остаётся за чатом, и после закрытия чата человек снова видит
     * блокировку. Экран не удерживаем: чат не должен жечь батарею.
     *
     * На Android 8.1+ это методы окна, ниже — старые флаги LayoutParams:
     * манифестные атрибуты тут не годятся, потому что действуют не на всех
     * OEM-прошивках и не при переиспользовании уже созданной активности.
     */
    private fun applyAdaWindowFlags() {
        if (intent?.getBooleanExtra(EXTRA_OPEN_ADA_CHAT, false) != true) return
        adaOverLock = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
    }

    private val walletGravity by lazy { WalletGravity(this) }

    /**
     * Флаг «поверх ключгейрда» живёт ровно один показ чата. Ушли в фон или
     * погасили экран — возвращаем обычное поведение, иначе приложение так и
     * висело бы над блокировкой до следующего запуска. Будильник это не
     * задевает: у него свой флаг и своё снятие (см. clearAlarmWakeFlags).
     */
    override fun onStart() {
        super.onStart()
        if (isRealme && Build.VERSION.SDK_INT >= 34 && lastFlutterSurface != null) {
            revealWhenRendered()
        }
        walletGravity.visible(true)
        adaCallActivityVisible = true
    }

    // When Android has evicted the surface, exposing the empty buffer
    // shows a black frame. Let the themed window show until Flutter draws.
    // Never snapshot the previous screen (it may contain private data).
    private var cancelReveal: (() -> Unit)? = null

    private fun revealWhenRendered() {
        cancelReveal?.invoke()
        val renderer = flutterEngine?.renderer ?: return
        if (renderer.isDisplayingFlutterUi) return
        val view = findViewById<android.view.View>(
            io.flutter.embedding.android.FlutterActivity.FLUTTER_VIEW_ID
        ) ?: return
        // Keep the last committed system frame instead of toggling alpha
        // and exposing a blank window. Only wait after a real surface loss.
        val observer = view.viewTreeObserver
        // The view may detach while its observer is merged into a new tree.
        // Never depend on that same view to deliver the unblock callback.
        val deadline = android.os.SystemClock.uptimeMillis() + 100L
        val gate = android.view.ViewTreeObserver.OnPreDrawListener {
            renderer.isDisplayingFlutterUi || android.os.SystemClock.uptimeMillis() >= deadline
        }
        val timeout = Runnable { cancelReveal?.invoke() }
        val listener = object : io.flutter.embedding.engine.renderer.FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() { cancelReveal?.invoke() }
            override fun onFlutterUiNoLongerDisplayed() = Unit
        }
        cancelReveal = {
            cancelReveal = null
            speechMain.removeCallbacks(timeout)
            renderer.removeIsDisplayingFlutterUiListener(listener)
            if (observer.isAlive) observer.removeOnPreDrawListener(gate)
            val current = view.viewTreeObserver
            if (current !== observer && current.isAlive) current.removeOnPreDrawListener(gate)
            view.postInvalidateOnAnimation()
        }
        observer.addOnPreDrawListener(gate)
        speechMain.postDelayed(timeout, 100L)
        renderer.addIsDisplayingFlutterUiListener(listener)
    }

    private var walletProtected = false
    private val lockBackup = Runnable {
        if (walletProtected) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun onPause() {
        lockBackup.run()
        super.onPause()
    }

    override fun onStop() {
        cancelReveal?.invoke()
        walletGravity.visible(false)
        adaCallActivityVisible = false
        // The embedding sets FlutterView to GONE on stop. Keep its layout
        // while hidden so Recents does not collapse and remeasure the
        // attached SurfaceView. The embedding restores visibility on start.
        val retainedView = if (isRealme && Build.VERSION.SDK_INT >= 34) {
            findViewById<android.view.View>(io.flutter.embedding.android.FlutterActivity.FLUTTER_VIEW_ID)
                ?.takeIf { it.visibility == android.view.View.VISIBLE }
        } else null
        super.onStop()
        if (retainedView != null && retainedView.visibility == android.view.View.GONE) {
            retainedView.visibility = android.view.View.INVISIBLE
        }
        if (!adaOverLock) return
        adaOverLock = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
        }
    }

    /**
     * Запоминает, что приложение подняли кнопкой «Обновить» из шторки.
     *
     * Плагин уведомлений отдаёт действие двумя путями: как ответ на
     * действие (Dart видит actionId) и как обычный запуск активности — на
     * части прошивок второй путь и выигрывает, а тогда действие терялось.
     * Здесь ловим extras самого intent'а и отдаём флаг Dart'у через
     * `consumeUpdateAction`.
     */
    private fun captureUpdateAction(intent: Intent?) {
        if (intent == null) return
        // The plugin distinguishes a foreground button from a body tap
        // by intent action even if the OEM drops the custom actionId extra.
        val actionId = intent.getStringExtra("actionId")?.takeIf { it.isNotBlank() }
            ?: if (intent.action == "SELECT_FOREGROUND_NOTIFICATION" &&
                (intent.getIntExtra("notificationId", -1) == 4242 ||
                    intent.getStringExtra("payload")?.startsWith("update:") == true)
            ) "update" else return
        if (actionId != "update") return
        intent.putExtra("actionId", actionId)
        updatePrefs.edit().putString(PENDING_UPDATE_ACTION, actionId).apply()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // SurfaceView already gates first draw on the first Flutter frame.
        // On realme UI the second (system) exit fade can expose the window
        // between the Android splash and Flutter's own animated gradient.
        if (isRealme && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { splash -> splash.remove() }
        }
        if (savedInstanceState != null) {
            lastFlutterSurface?.let { window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(it)) }
        }
        // Flutter paints the selected palette itself. Don't let Android
        // recolour the activity while restoring the first visible frame.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.decorView.isForceDarkAllowed = false
        }
        // Флаг переживает смерть процесса: если задачу снесли, а процесс
        // потом убили, следующий холодный старт всё равно начнётся с чистого
        // листа — метку надо только погасить, чтобы она не «дёрнула»
        // приложение ещё раз на первом resume.
        taskClosedAfterDestroy = getSharedPreferences(LIFECYCLE_PREFS, Context.MODE_PRIVATE)
            .getBoolean(TASK_CLOSED_KEY, false)
        // Активность создаётся повторно в уже живом процессе — это запуск
        // после смахивания задачи (или пересоздание окна). Dart-дерево при
        // этом осталось прежним, поэтому помечаем запуск как новый: первый
        // resume пересоберёт приложение и покажет сплэш, а не старый экран.
        val reusedProcess = activityCreatedOnce
        activityCreatedOnce = true
        if (savedInstanceState == null && reusedProcess) {
            taskClosedAfterDestroy = true
            getSharedPreferences(LIFECYCLE_PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(TASK_CLOSED_KEY, true).apply()
        }
        // Register edge-to-edge once. The starting window and native
        // activity keep the same bar background until Flutter paints it.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.navigationBarColor = android.graphics.Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        applyAlarmWindowFlags()
        // Ярлык/плитка Ады: чат обязан висеть над PIN-экраном телефона.
        // Читаем extra до captureOpenAdaChat — тот её удаляет.
        applyAdaWindowFlags()
        // FIX (swipe не глушит звонок): удаление основного уведомления
        // будильника приходит через deleteIntent (см.
        // AlarmReceiver.showNotification) как Intent с action CANCEL_ALARM.
        // На холодном старте он приходит прямо в onCreate — глушим
        // фоновый звонок/вибрацию там же.
        handleCancelAlarm()
        // Холодный старт по тапу на пузырь Ады.
        captureOpenAdaChat(intent)
        // Холодный старт по кнопке «Обновить» в шторке.
        captureUpdateAction(intent)
    }

    /**
     * Swipe-удаление основного уведомления будильника.
     *
     * Раньше этот Intent НЕ обрабатывался нигде: сервис звонка
     * (AlarmForegroundService: MediaPlayer + циклическая вибрация)
     * доживал до MAX_RING_MS (5 минут) после того, как пользователь
     * уже «выключил» будильник свайпом. Теперь в любом режиме
     * (onCreate / onNewIntent) звонок и вибрация гаснут немедленно.
     */
    private fun handleCancelAlarm() {
        val intent = intent ?: return
        if (intent.action != "com.wetcorp.agysha.CANCEL_ALARM") return
        val aid = intent.getIntExtra("alarm_id", 0)
        Log.i("MainActivity", "CANCEL_ALARM id=$aid — stop ring + clear wake flags")
        AlarmForegroundService.stop(applicationContext)
        cancelAlarmNotifications()
        clearAlarmWakeFlags()
        AlarmReceiver.cancelVibration(applicationContext)
        intent.removeExtra("alarm_id")
        intent.action = null
    }

    /**
     * Оконные флаги для срабатывающего будильника.
     *
     * Манифестных `showWhenLocked`/`turnScreenOn` недостаточно: они
     * описывают окно, но не включают экран и не снимают ключгейрд, когда
     * активность уже была создана ранее (переиспользование задачи). Здесь
     * то же самое делается программно — это работает и при холодном старте,
     * и при `onNewIntent` по живой активности.
     *
     * `FLAG_KEEP_SCREEN_ON` намеренно висит до [clearAlarmWakeFlags]:
     * будильник, который гаснет через 5 секунд, пользователь просто
     * не успевает решить.
     */
    private fun applyAlarmWindowFlags() {
        val isAlarm = intent?.getBooleanExtra("alarm_launch", false) == true ||
            (intent?.getStringExtra("payload")?.startsWith("alarm:") == true)
        if (!isAlarm) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(false)
                setTurnScreenOn(false)
            }
            return
        }
        // FIX (другой путь на экран): AlarmReceiver теперь ВСЕГДА запускает
        // MainActivity при срабатывании будильника (не только при
        // fullscreen=true). Два уровня:
        //  1) ЭКРАН ВСЕГДА ЗАЖИГАЕТСЯ (turnScreenOn + keepScreenOn): будильник
        //     ни при каких настройках не остаётся молчащим — телефон проснётся
        //     и покажет экран задачи. Это и есть «другой способ» в обход
        //     FSI-права.
        //  2) СВЕРХУ БЛОКИРОВКИ (showWhenLocked + снятие ключгейрда) — только
        //     если тумблер «поверх экрана блокировки» включён (extra
        //     alarm_fullscreen). Выключил — задача откроется сразу после
        //     разблокировки (или при снятой блокировке — мгновенно),
        //     ключгейрд мы при этом не рвём.
        val overLock = intent?.getBooleanExtra("alarm_fullscreen", true) ?: true

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setTurnScreenOn(true)
            if (overLock) setShowWhenLocked(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
            if (overLock) {
                @Suppress("DEPRECATION")
                window.addFlags(
                    android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        android.view.WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD,
                )
            }
        }
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        if (overLock) {
            // Снимаем ключгейрд. С PIN/отпечатком система всё равно покажет
            // экран разблокировки — но НАША активность рисуется поверх него
            // (благодаря showWhenLocked), как у системного будильника.
            try {
                val km = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    km.requestDismissKeyguard(this, null)
                }
            } catch (e: Exception) {
                Log.e("MainActivity", "requestDismissKeyguard failed: $e")
            }
        }
    }

    /** Снимает «не гасить экран» после того, как будильник отзвонил. */
    private fun clearAlarmWakeFlags() {
        try {
            // Снимаем ВСЁ, что add'илось в applyAlarmWindowFlags: иначе
            // TURN_SCREEN_ON висел бы вечно — экран телефона не гаснет
            // даже после того, как будильник уже отзвонил.
            @Suppress("DEPRECATION")
            window.clearFlags(
                android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                    android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED,
            )
        } catch (_: Exception) {}
    }

    /**
     * Ограничить окно ближайшим к 60 Гц режимом дисплея.
     *
     * Зачем: на 120-герцовом экране бюджет кадра 8.3 мс, а растровка сложной
     * сцены на Mali-G57 идёт 8–11 мс — приложение честно не успевает, и
     * телефон показывает рваные 90–100 fps. 60 Гц дают 16.6 мс, тот же кадр
     * укладывается, вид и анимации не меняются.
     *
     * `preferredDisplayModeId = 0` возвращает системный выбор. Часть прошивок
     * предпочтение игнорирует — это не ошибка: приложение работает как обычно,
     * поэтому любые сбои только логируем.
     */
    /** Режим, выбранный под 60 Гц (0 — не выбран). */
    private var cappedModeId = 0

    private val isRealme: Boolean
        get() = Build.BRAND.equals("realme", true) || Build.MANUFACTURER.equals("realme", true)
    private var flutterHolder: android.view.SurfaceHolder? = null
    private var seamlessRate: Float? = null
    private fun requestSeamlessRate(holder: android.view.SurfaceHolder?, rate: Float) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val surface = holder?.surface ?: return
        if (!surface.isValid) return
        // Never allow a refresh request to blank the display on resume.
        runCatching {
            surface.setFrameRate(
                rate,
                android.view.Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                android.view.Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
            )
        }.onFailure { Log.w("MainActivity", "Refresh hint unavailable", it) }
    }


    @Suppress("DEPRECATION")
    private fun applyRefreshCap(cap: Boolean): Boolean {
        return try {
            val attrs = window.attributes
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
            val display = windowManager.defaultDisplay
            val current = display.mode
            // A refresh preference must never change the display resolution.
            val modes = display.supportedModes.filter {
                it.physicalWidth == current.physicalWidth &&
                    it.physicalHeight == current.physicalHeight
            }.toTypedArray()
            if (modes.isEmpty()) return false
            if (isRealme && Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val target = if (cap) pickSixty(modes) else modes
                    .filter { it.refreshRate > 60.6f && it.refreshRate <= 120.6f }
                    .maxByOrNull { it.refreshRate }
                cappedModeId = if (cap) target?.modeId ?: 0 else 0
                val rate = target?.refreshRate ?: 0f
                if (seamlessRate != rate) {
                    seamlessRate = rate
                    requestSeamlessRate(flutterHolder, rate)
                }
                return true
            }
            if (!cap) {
                val high = modes.filter { it.refreshRate > 60.6f && it.refreshRate <= 120.6f }
                    .maxByOrNull { it.refreshRate }
                val rate = high?.refreshRate ?: 0f
                cappedModeId = 0
                if (attrs.preferredDisplayModeId == 0 && attrs.preferredRefreshRate == rate) return true
                // Leave adaptive switching and power-saving decisions to Android.
                attrs.preferredDisplayModeId = 0
                attrs.preferredRefreshRate = rate
                window.attributes = attrs
                return true
            }
            val target = pickSixty(modes)
            cappedModeId = target.modeId
            if (attrs.preferredDisplayModeId == 0 &&
                attrs.preferredRefreshRate == target.refreshRate) return true
            // Do not force a physical panel mode transition on every Recents gesture.
            attrs.preferredDisplayModeId = 0
            // Подсказка прошивкам, которые на modeId не смотрят (Realme UI
            // держит свою «умную» частоту и слушает только этот хинт).
            attrs.preferredRefreshRate = target.refreshRate
            window.attributes = attrs
            Log.i("MainActivity", "refresh cap: mode=${target.modeId} ${target.refreshRate} Hz")
            true
        } catch (t: Throwable) {
            Log.w("MainActivity", "setRefreshCap($cap) failed", t)
            false
        }
    }

    /**
     * Режим «60 Гц и не ниже».
     *
     * `minByOrNull { abs(rate - 60) }` на панели с режимами 120/90/48 выбирал
     * 48 Гц: кадр 20.8 мс вместо 16.6 — экран читался хуже, чем рваные 90 на
     * 120 (ровно та жалоба, с которой сюда пришли). Поэтому сначала точные
     * 60, затем ближайший СТАРШИЙ режим, и только если выше ничего нет —
     * самый быстрый из имеющихся.
     */
    @Suppress("DEPRECATION")
    private fun pickSixty(modes: Array<android.view.Display.Mode>): android.view.Display.Mode {
        val exact = modes.filter { kotlin.math.abs(it.refreshRate - 60f) <= 0.6f }
        if (exact.isNotEmpty()) return exact.minByOrNull { it.modeId }!!
        val above = modes.filter { it.refreshRate > 60f }
        if (above.isNotEmpty()) return above.minByOrNull { it.refreshRate }!!
        return modes.maxByOrNull { it.refreshRate }!!
    }

    /**
     * Фактическое состояние частоты окна.
     *
     * `Display.getMode()` — режим, в котором панель реально работает;
     * `Display.getRefreshRate()` на адаптивных экранах возвращает номинал
     * (120), даже когда окно ограничено 60. Без этих чисел панель «Плавность»
     * показывала 120 и считала бюджет кадра по 8.3 мс — то есть объявляла
     * тормозами нормальные кадры 60-герцового режима.
     */
    @Suppress("DEPRECATION")
    private fun displayState(): Map<String, Any> = try {
        val d = windowManager.defaultDisplay
        val modeRate = d.mode?.refreshRate ?: d.refreshRate
        val maxRate = d.supportedModes.maxOfOrNull { it.refreshRate } ?: modeRate
        mapOf(
            "modeRate" to modeRate.toDouble(),
            "maxRate" to maxRate.toDouble(),
            "legacyRate" to d.refreshRate.toDouble(),
            "capped" to (cappedModeId != 0),
            "impeller" to impellerEnabled(),
        )
    } catch (t: Throwable) {
        Log.w("MainActivity", "displayState failed", t)
        emptyMap<String, Any>()
    }

    /// Движок отрисовки — из манифеста, а не из константы: A/B-сборка
    /// отличается только плейсхолдером `enableImpeller`, и панель должна
    /// называть тот движок, который реально в этом APK.
    private fun impellerEnabled(): Boolean = try {
        val info = packageManager.getApplicationInfo(
            packageName,
            PackageManager.GET_META_DATA,
        )
        info.metaData?.getBoolean("io.flutter.embedding.android.EnableImpeller", true) ?: true
    } catch (t: Throwable) {
        true
    }

    private var walletConfirmation: MethodChannel.Result? = null

    @Deprecated("Системное подтверждение для старых версий Android")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 4917 && walletConfirmation != null) {
            val result = walletConfirmation
            walletConfirmation = null
            result?.success(resultCode == android.app.Activity.RESULT_OK && ScreenReaderService.walletVisible)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    // On realme UI the independently composed SurfaceView can turn black
    // while Android scales the activity into Recents. Keep the image and
    // the activity in one composition on these devices.
    override fun getRenderMode(): io.flutter.embedding.android.RenderMode {
        if (isRealme && Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            return io.flutter.embedding.android.RenderMode.texture
        }
        return super.getRenderMode()
    }

    override fun onFlutterTextureViewCreated(view: io.flutter.embedding.android.FlutterTextureView) {
        super.onFlutterTextureViewCreated(view)
        // Expose the themed window until the texture has a frame.
        view.isOpaque = false
    }

    override fun onFlutterSurfaceViewCreated(view: io.flutter.embedding.android.FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(view)
        // Keep the existing surface during brief visibility changes. Android
        // still releases it when the activity's view detaches.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            view.setSurfaceLifecycle(android.view.SurfaceView.SURFACE_LIFECYCLE_FOLLOWS_ATTACHMENT)
            if (isRealme) {
                // A separate opaque SurfaceView gets a black resize layer
                // during IME and Recents transitions. Request RGBA before
                // attachment so Android can composite the themed backdrop
                // instead. Flutter still paints an opaque root each frame.
                view.holder.setFormat(android.graphics.PixelFormat.TRANSLUCENT)
                flutterHolder = view.holder
                view.holder.addCallback(object : android.view.SurfaceHolder.Callback {
                    override fun surfaceCreated(holder: android.view.SurfaceHolder) {
                        seamlessRate?.let { requestSeamlessRate(holder, it) }
                    }
                    override fun surfaceChanged(holder: android.view.SurfaceHolder, format: Int, width: Int, height: Int) = Unit
                    override fun surfaceDestroyed(holder: android.view.SurfaceHolder) = Unit
                })
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agysha/window_surface")
            .setMethodCallHandler { call, result ->
                val color = (call.arguments as? Number)?.toInt()
                if (call.method != "surface" || color == null) {
                    result.notImplemented()
                } else {
                    lastFlutterSurface = color
                    val backdrop = window.decorView.background as? android.graphics.drawable.ColorDrawable
                    if (backdrop == null) {
                        window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(color))
                    } else if (backdrop.color != color) {
                        (backdrop.mutate() as android.graphics.drawable.ColorDrawable).color = color
                    }
                    result.success(null)
                }
            }
        io.flutter.plugin.common.EventChannel(flutterEngine.dartExecutor.binaryMessenger, "agysha/wallet_gravity")
            .setStreamHandler(walletGravity)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agysha/ton_privacy")
            .setMethodCallHandler { call, result ->
                if (call.method == "authenticate") {
                    val manager = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
                    @Suppress("DEPRECATION")
                    val prompt = manager.createConfirmDeviceCredentialIntent("Agysha • TON", null)
                    if (walletConfirmation != null || !ScreenReaderService.walletVisible ||
                        !manager.isDeviceSecure || prompt == null) {
                        result.success(false)
                    } else {
                        walletConfirmation = result
                        try {
                            @Suppress("DEPRECATION")
                            startActivityForResult(prompt, 4917)
                        } catch (_: Exception) {
                            walletConfirmation = null
                            result.success(false)
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "captureBackup" && call.arguments is Boolean) {
                    val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
                    if (!walletProtected) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    speechMain.removeCallbacks(lockBackup)
                    if (call.arguments == true && window.decorView.hasWindowFocus()) {
                        speechMain.postDelayed(lockBackup, 15000L)
                        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
                        window.clearFlags(flag)
                    } else {
                        window.addFlags(flag)
                        if (call.arguments == true) {
                            result.error("inactive", "Wallet not in foreground", null)
                            return@setMethodCallHandler
                        }
                    }
                    result.success(null)
                    return@setMethodCallHandler
                }
                if (call.method != "protect" || call.arguments !is Boolean) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val active = call.arguments == true
                val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
                walletProtected = active
                speechMain.removeCallbacks(lockBackup)
                ScreenReaderService.protectWallet(active)
                if (!active && Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(true)
                if (active) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            }
        AdaReplyService.bindEngine(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        AlarmSchedulerPlugin.registerWith(flutterEngine, applicationContext)
        registerUpdaterChannel(flutterEngine)

        // Канал «подняли тапом по пузырю». Dart либо получает команду
        // сразу, либо забирает флаг на старте — метка из intent'а не
        // теряется, даже если движок поднимался минуту.
        val launch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAUNCH_CHANNEL)
        launch.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeOpenAdaChat" -> {
                    val pending = pendingOpenAdaChat
                    pendingOpenAdaChat = false
                    result.success(pending)
                }
                // Задачу убрали из недавних (см. onDestroy): движок остался
                // живым, и в Dart пора собрать приложение заново, чтобы оно
                // открылось как обычный запуск, а не как «замороженный фон».
                "consumeTaskClosed" -> {
                    val closed = taskClosedAfterDestroy
                    taskClosedAfterDestroy = false
                    getSharedPreferences(LIFECYCLE_PREFS, Context.MODE_PRIVATE)
                        .edit().putBoolean(TASK_CLOSED_KEY, false).apply()
                    result.success(closed)
                }
                else -> result.notImplemented()
            }
        }
        launchChannel = launch

        // Частота окна под «Оптимизацию»: см. applyRefreshCap. Отдельный
        // канал, чтобы Dart мог вернуть системный режим при выключении.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DISPLAY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setRefreshCap" -> {
                        val cap = call.argument<Boolean>("cap") ?: false
                        result.success(applyRefreshCap(cap))
                    }
                    "displayState" -> result.success(displayState())
                    else -> result.notImplemented()
                }
            }

        // Кэш системной палитры обоев. `Resources` держит `ColorStateList`
        // процесса, поэтому после смены обоев `dynamic_color` отдаёт цвет
        // ПРОШЛЫХ обоев, даже если приложение перезапустили без смерти
        // процесса. Сбрасываем кэш перед повторным чтением палитры.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DYNAMIC_COLOR_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "invalidate" -> result.success(invalidateResourcesCache())
                else -> result.notImplemented()
            }
        }

        // Голосовой звонок Аде: системный SpeechRecognizer. Разрешение
        // RECORD_AUDIO спрашиваем в момент старта, а не на входе в
        // приложение: человек может никогда не позвонить, и лишний запрос
        // на старте только пугает.
        val speech = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SPEECH_CHANNEL,
        )
        speech.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(speechAvailable())
                "start" -> startSpeech(
                    call.argument<String>("language") ?: "ru",
                    result,
                )
                "stop" -> {
                    cancelPendingSpeechStart()
                    stopContinuousSpeech()
                    speechRecognizer?.stopListening()
                    result.success(null)
                }
                "cancel" -> {
                    pendingSpeechStart = null
                    pendingSpeechDenied = null
                    cancelPendingSpeechStart()
                    stopContinuousSpeech()
                    releaseSpeechRecognizer()
                    result.success(null)
                }
                "setCallAudioRouteActive" -> {
                    val active = call.argument<Boolean>("active") == true
                    // Смена аудиорежима — binder-вызов к audioserver: на части
                    // прошивок он занимает сотни миллисекунд. Не держим на нём
                    // главный поток в момент входа в звонок.
                    adaRouteExecutor.execute {
                        runCatching { setAdaCallAudioRoute(active) }
                            .onFailure { Log.w("AgyshaAdaAudio", "Audio route change failed", it) }
                        runOnUiThread { result.success(null) }
                    }
                }
                "setReplyPlayback" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        adaContinuousSpeech?.setPlayback(
                            call.argument<Boolean>("active") == true,
                            call.argument<String>("text").orEmpty(),
                        )
                    }
                    result.success(null)
                }
                "endBackgroundCall" -> {
                    pendingSpeechStart = null
                    pendingSpeechDenied = null
                    cancelPendingSpeechStart()
                    destroySpeech()
                    adaContinuousRecovery.reset()
                    setAdaCallAudioRoute(false)
                    AdaCallForegroundService.end(applicationContext, adaCallForegroundOwner)
                    result.success(null)
                }
                "destroy" -> {
                    destroySpeech()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        speechChannel = speech

        // Озвучка ответа Ады. TTS прогревается при старте звонка, чтобы
        // первый ответ не терял первые слова на инициализации движка.
        val ttsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            TTS_CHANNEL,
        )
        ttsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "prepare" -> {
                    val lang = call.argument<String>("language") ?: "ru"
                    // TextToSpeech() на главном потоке тоже умеет подвисать;
                    // прогреваем после того, как звонок уже проявился.
                    speechMain.postDelayed({
                        if (!isDestroyed) prepareTts(lang)
                    }, 360L)
                    result.success(null)
                }
                "prefetch" -> {
                    adaVoiceA.prefetch(call.argument<String>("text").orEmpty(),
                        call.argument<Number>("rate")?.toFloat() ?: 0.98f)
                    result.success(null)
                }
                "speak" -> result.success(
                    speakTts(
                        call.argument<String>("text") ?: "",
                        call.argument<String>("language") ?: "ru",
                        call.argument<Number>("rate")?.toFloat() ?: 0.98f,
                    ),
                )
                "localTone" -> {
                    val path = call.argument<String>("path")
                    if (!adaVoiceA.setTone(path) { result.success(it) }) result.success(false)
                }
                "hasLocalTone" -> result.success(adaVoiceA.hasTone)
                "downloadKrai" -> result.success(adaVoiceA.downloadTone())
                "callToneReady" -> result.success(!adaVoiceA.supported || adaVoiceA.hasXenia)
                "voiceAPackStatus" -> result.success(
                    if (!adaVoiceA.supported) "unsupported"
                    else if (adaVoiceA.downloaded) "installed"
                    else "available",
                )
                "installVoiceAPack" -> {
                    if (!adaVoiceA.installOnExplicitTap { result.success(it) }) result.success(false)
                }
                "removeVoiceAPack" -> {
                    if (!adaVoiceA.remove { result.success(it) }) result.success(false)
                }
                "stopSpeaking" -> {
                    resetTtsPlayback()
                    if (call.argument<Boolean>("gentle") == true) {
                        adaPlayback.interrupt { result.success(null) }
                    } else {
                        adaPlayback.clear()
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        this.ttsChannel = ttsChannel

        // Уведомления НЕ отменяем — fullScreenIntent только что показал
        // alarm-нотификацию с играющим звуком. cancelAlarmNotifications()
        // здесь убьёт и звук, и WakeTaskScreen. Отмена происходит только
        // по stopAlarmSound из Dart после решения задачи.

        // Надёжная тактильная отдача: системный HapticFeedback на MIUI часто
        // подавлен настройками «обратной связи», поэтому бьём напрямую через
        // Vibrator с короткими VibrationEffect (VIBRATE-пермишен уже есть).
        // Любая ошибка обязана уйти в result.error — тогда Dart-фолбэк
        // (HapticFeedback из Flutter) действительно попробует достучаться.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HAPTICS_CHANNEL)
            .setMethodCallHandler { call, result ->
                val kind = call.method
                // Долгая вибрация конца таймера: короткий «щелчок» 26 мс
                // человек в кармане не замечает. Две волны по ~450 мс с
                // паузой — тот же ритм, что у будильника.
                if (kind == "alarmPreview") {
                    AlarmPulse.play(applicationContext, preview = true)
                    result.success(null)
                    return@setMethodCallHandler
                }
                if (kind == "alert") {
                    try {
                        val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            (getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager)
                                .defaultVibrator
                        } else {
                            @Suppress("DEPRECATION")
                            getSystemService(VIBRATOR_SERVICE) as Vibrator
                        }
                        val pattern = longArrayOf(0, 450, 180, 450, 180, 450)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val effect = VibrationEffect.createWaveform(pattern, -1)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                // USAGE_ALARM — единственная категория, которую
                                // HyperOS не гасит в «силе вибрации»: без явного
                                // назначения сигнал уходил в UNKNOWN, а он у
                                // пользователя выключен, и таймер молчал.
                                val attrs = android.os.VibrationAttributes.Builder()
                                    .setUsage(android.os.VibrationAttributes.USAGE_ALARM)
                                    .build()
                                vib.vibrate(effect, attrs)
                            } else {
                                vib.vibrate(effect)
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            vib.vibrate(pattern, -1)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "haptics failed: $e")
                        result.error("VIBRATE_FAILED", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                // Длительности короткие (14-26 мс): длинные one-shot на
                // 30-95 мс, что были раньше, на линейном моторе звучали как
                // «гул», а отдача от кнопок должна быть сухой щёлкающей.
                val fallback = when (kind) {
                    "select" -> 14 to 140
                    "light" -> 17 to 160
                    "medium" -> 22 to 190
                    "heavy" -> 26 to 225
                    else -> 0 to 0
                }
                if (fallback.first == 0) {
                    result.error("UNKNOWN_KIND", call.method, null)
                    return@setMethodCallHandler
                }
                try {
                    val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        (getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager)
                            .defaultVibrator
                    } else {
                        @Suppress("DEPRECATION")
                        getSystemService(VIBRATOR_SERVICE) as Vibrator
                    }
                    // ГЛОБАЛЬНЫЙ фикс HyperOS/MIUI: вибрация без явного
                    // назначения система относит к usage UNKNOWN, а у
                    // пользователя в «Силе вибрации» UNKNOWN и TOUCH стоят в
                    // OFF (замер dumpsys vibrator_manager на Redmi Note 12:
                    // "TOUCH = OFF, UNKNOWN = OFF", мотор при этом жив).
                    // Поэтому просим HARDWARE_FEEDBACK — его люди в life
                    // не трогают, он MEDIUM по умолчанию.
                    val effect = buildHapticEffect(vib, kind, fallback.first, fallback.second)
                    if (effect != null) {
                        // Перегрузка vibrate(effect, attributes) появилась
                        // только в Android 13 (API 33): на 12 вызов упал бы
                        // NoSuchMethodError, поэтому права USAGE_* просим
                        // ровно там, где они есть.
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val attrs = android.os.VibrationAttributes.Builder()
                                .setUsage(android.os.VibrationAttributes.USAGE_HARDWARE_FEEDBACK)
                                .build()
                            vib.vibrate(effect, attrs)
                        } else {
                            vib.vibrate(effect)
                        }
                    } else {
                        // Android 8.0 ещё не умеет VibrationEffect.
                        @Suppress("DEPRECATION")
                        vib.vibrate(fallback.first.toLong())
                    }
                    result.success(true)
                } catch (e: Exception) {
                    Log.e("MainActivity", "haptics failed: $e")
                    result.error("VIBRATE_FAILED", e.message, null)
                }
            }

        // Полноэкранные уведомления (поверх блокировки): проверяем, выдано ли
        // разрешение, чтобы не открывать настройки MIUI при каждом включении
        // переключателя — только когда разрешения реально нет.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.wetcorp.agysha/fullscreen",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                "requestUseFullScreenIntent" -> result.success(
                    // Право уже выдано — НЕ открываем настройки: этот вызов
                    // часть цепочки «Выдать», где следом открывается экран
                    // точных будильников, и два системных экрана поверх друг
                    // друга только путают.
                    if (canUseFullScreenIntent()) false else openFullScreenGrantSettings(),
                )
                // Явное действие пользователя («Открыть настройки» в строке
                // полноэкранных уведомлений) — экран нужен всегда.
                "openGrantSettings" -> result.success(openFullScreenGrantSettings())
                else -> result.notImplemented()
            }
        }

        // Контекст экрана для Ады: текст активного окна другого приложения
        // читает ScreenReaderService (Специальные возможности). Канал только
        // отвечает на вопросы «есть разрешение?» и «дай свежий снимок».
        registerScreenReaderChannel(flutterEngine.dartExecutor.binaryMessenger)
        registerDndChannel(flutterEngine.dartExecutor.binaryMessenger)
        // Мини-окно Ады живёт в ОТДЕЛЬНОМ Flutter-движке: каналы, объявленные
        // здесь, ему не видны (MissingPluginException → «Ада не видит экран»).
        // Плагин оверлея сообщает о создании движка — вешаем те же каналы и там.
        FlutterOverlayWindowPlugin.engineReadyListener =
            FlutterOverlayWindowPlugin.EngineReadyListener { engine ->
                registerScreenReaderChannel(engine.dartExecutor.binaryMessenger)
                registerDndChannel(engine.dartExecutor.binaryMessenger)
            }

        // Системные экраны, которым нужна нативная цепочка: на realme/ColorOS
        // `android_intent_plus` то молча ничего не открывает, то уводит в
        // настройки уведомлений вместо батареи. Здесь пробуем по порядку и
        // возвращаем строкой, что именно открылось (для snackbar/логов).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.wetcorp.agysha/system_settings",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openBatterySettings" -> result.success(openBatterySettings())
                "isIgnoringBatteryOptimizations" -> result.success(isIgnoringBatteryOptimizations())
                else -> result.notImplemented()
            }
        }

        alarmPreview?.close()
        alarmPreview = AlarmPreview(this, flutterEngine.dartExecutor.binaryMessenger)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAlarmPayload" -> {
                    val payload = intent?.getStringExtra("payload")
                    // An early alarm probe must not consume the plugin's
                    // launch payload before notification initialization.
                    val alarmOnly = call.argument<Boolean>("alarmOnly") == true
                    if (alarmOnly && payload?.startsWith("alarm:") != true) {
                        result.success(null)
                    } else {
                        result.success(payload)
                        intent?.removeExtra("payload")
                    }
                }
                "stopAlarmSound" -> {
                    // Пользователь решил задачу пробуждения (или отменил
                    // будильник): снимаем непрерывный звонок сервиса и
                    // убираем уведомление.
                    AlarmForegroundService.stop(applicationContext)
                    cancelAlarmNotifications()
                    // Будильник отзвонил — экран может гаснуть по обычным
                    // правилам, иначе телефон не уснёт никогда.
                    clearAlarmWakeFlags()
                    result.success(true)
                }
                "stopAlarmSoundFor" -> {
                    // Удаление/выключение КОНКРЕТНОГО будильника, пока он
                    // звонит. Отмены AlarmManager и уведомления недостаточно:
                    // звук крутит AlarmForegroundService, и без этого он
                    // продолжал бы играть до 5-минутного таймаута — «удалил
                    // будильник, а он всё равно звенит». Сервис глушит звук
                    // только если звонит именно этот будильник.
                    val code = (call.argument<Any>("id") as? Number)?.toInt() ?: -1
                    AlarmForegroundService.stopFor(applicationContext, code)
                    AlarmReceiver.cancelVibration(applicationContext)
                    // Уведомление этого будильника тоже убираем.
                    val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    nm.cancel(code)
                    result.success(true)
                }
                "getTimeZone" -> {
                    // Returns IANA timezone ID (e.g. "Europe/Moscow") from the system
                    result.success(java.util.TimeZone.getDefault().id)
                }
                "requestAdaQuickTile" -> {
                    // Android 13+: системный диалог «добавить плитку». На
                    // старых версиях плитка доступна только в ручном
                    // редактировании шторки — честно отвечаем false.
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val manager = getSystemService(StatusBarManager::class.java)
                        if (manager == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        manager.requestAddTileService(
                            ComponentName(this, AdaTileService::class.java),
                            getString(R.string.ada_tile_label),
                            Icon.createWithResource(this, R.drawable.ic_ada),
                            mainExecutor,
                        ) { code ->
                            result.success(
                                code == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
                                    code == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED,
                            )
                        }
                    } catch (e: Exception) {
                        Log.e("MainActivity", "requestAdaQuickTile failed: $e")
                        result.success(false)
                    }
                }
                "saveToDownloads" -> {
                    try {
                        val fileName = call.argument<String>("fileName")
                            ?: throw IllegalArgumentException("fileName required")
                        val bytes = call.argument<ByteArray>("bytes")
                            ?: throw IllegalArgumentException("bytes required")
                        val subDir = call.argument<String>("subDir") ?: "Agysha"
                        val path = saveBytesToDownloads(fileName, bytes, subDir)
                        result.success(path)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "saveToDownloads failed: $e")
                        result.error("SAVE_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Перезагрузка телефона (или обновление приложения) стирает все
        // одноразовые setAlarmClock — просим Dart перепланировать будильники
        // и проверки реальности. Задержка: Dart ещё регистрирует обработчик.
        maybeNotifyBootReschedule()
    }

    // ── Голосовой звонок Аде ────────────────────────────────────────────

    private fun normalizeSpeechLanguage(language: String): String {
        return when (language.lowercase(Locale.ROOT).take(2)) {
            "ru" -> "ru-RU"
            "fr" -> "fr-FR"
            else -> "en-US"
        }
    }

    private fun speechAvailable(): Boolean = SpeechRecognizer.isRecognitionAvailable(this) ||
        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(this))

    private fun scheduleSpeechStart() {
        cancelPendingSpeechStart()
        val run = Runnable {
            pendingSpeechStartRun = null
            if (isDestroyed) return@Runnable
            if (!startSpeechInternal()) sendSpeech("error", code = ERROR_UNAVAILABLE)
        }
        pendingSpeechStartRun = run
        // 330 мс длится входная анимация звонка; ещё запас на первый кадр.
        speechMain.postDelayed(run, if (directMic.bypassPipe) 80L else 380L)
    }

    private fun cancelPendingSpeechStart() {
        pendingSpeechStartRun?.let { speechMain.removeCallbacks(it) }
        pendingSpeechStartRun = null
    }

    private fun startSpeech(language: String, result: MethodChannel.Result) {
        speechLanguage = normalizeSpeechLanguage(language)
        val granted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            // Отвечаем сразу, а тяжёлый старт распознавателя откладываем до
            // конца входной анимации звонка: createOnDeviceSpeechRecognizer
            // и checkRecognitionSupport должны идти на главном потоке, но не
            // в кадре, где рисуется оверлей.
            result.success(true)
            scheduleSpeechStart()
            return
        }
        // Avoid requesting microphone access when no provider is installed.
        if (!speechAvailable()) {
            result.success(false)
            sendSpeech("error", code = ERROR_UNAVAILABLE)
            return
        }
        pendingSpeechStart = { scheduleSpeechStart() }
        pendingSpeechDenied = {
            sendSpeech("error", code = ERROR_PERMISSION)
        }
        // Разрешение спрашиваем; итог придёт событием, а не ответом канала.
        result.success(true)
        requestPermissions(
            arrayOf(Manifest.permission.RECORD_AUDIO),
            SPEECH_PERMISSION_REQUEST,
        )
    }

    private fun setAdaCallAudioRoute(active: Boolean) {
        if (active) {
            if (priorAdaVolumeStream == null && adaCallAudioRoute.value?.begin() == true) {
                priorAdaVolumeStream = volumeControlStream
                volumeControlStream = AudioManager.STREAM_VOICE_CALL
            }
        } else {
            if (adaCallAudioRoute.isInitialized()) adaCallAudioRoute.value?.end()
            priorAdaVolumeStream?.let { volumeControlStream = it }
            priorAdaVolumeStream = null
        }
    }

    private fun startSpeechInternal(): Boolean {
        // PackageManager can block on a cold binder call. Check once here,
        // after the transition and before taking the microphone or service.
        if (!speechAvailable()) return false
        // Reuse a live PCM session. Only legacy recognizers need a fresh
        // instance for each phrase.
        releaseSpeechRecognizer()
        forceListenMode()
        if (adaCallActivityVisible) {
            AdaCallForegroundService.begin(
                applicationContext,
                adaCallForegroundOwner,
                ready = { sendSpeech("backgroundReady") },
                lost = { sendSpeech("backgroundLost") },
                hangUp = {
                    destroySpeech()
                    resetTtsPlayback()
                    adaPlayback.clear()
                    setAdaCallAudioRoute(false)
                    sendSpeech("backgroundHangUp")
                },
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            !directMic.bypassPipe && adaContinuousRecovery.canTryContinuous) {
            val continuous = adaContinuousSpeech ?: AdaContinuousRecognizer(
                applicationContext,
                send = { type, text, level -> sendSpeech(type, text = text, level = level) },
                lost = { confirmedSessionMayRecover ->
                    adaContinuousRecovery.onLost(confirmedSessionMayRecover)
                    adaContinuousSpeech = null
                    // Dart restarts only after playback and active turn finish;
                    // a reconnect must not listen to Ada's own voice.
                    sendSpeech("continuousLost")
                },
                actualPlaybackDevice = {
                    if (directTtsMayBeAudible) null else adaPlayback.confirmedOutputType()
                },
                outputMayBeAudible = { directTtsMayBeAudible || adaPlayback.mayBeAudible() },
                inAcousticTail = { now -> now < directTtsTailUntil || adaPlayback.inAcousticTail(now) },
            ).also { adaContinuousSpeech = it }
            if (continuous.start(speechLanguage)) return true
            adaContinuousRecovery.onLost(false)
            stopContinuousSpeech()
        }
        return try {
            val recognizer = ensureSpeechRecognizer()
            // Не зовём cancel() перед startListening: на части прошивок он
            // присылает асинхронный ERROR_CLIENT уже новой сессии, и звонок
            // зацикливается на «перезапуск → ошибка». После onResults/
            // onError распознаватель уже свободен; если всё же занят —
            // придёт ERROR_RECOGNIZER_BUSY, и Dart повторит попытку.
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, speechLanguage)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, speechLanguage)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                putExtra(
                    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                    700L,
                )
                putExtra(
                    RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS,
                    700L,
                )
            }
            armSpeechWatch(8_000L)
            recognizer.startListening(intent)
            true
        } catch (t: Throwable) {
            releaseSpeechRecognizer()
            Log.w("AgyshaSpeech", "start failed", t)
            sendSpeech("error", code = ERROR_CLIENT)
            false
        }
    }

    private fun cancelSpeechWatch() {
        speechWatch?.let { speechMain.removeCallbacks(it) }
        speechWatch = null
    }

    // Some OEM engines go silent after onReadyForSpeech. A successful
    // startListening call is not a recognition result. Never replay audio.
    private fun armSpeechWatch(delay: Long, listening: Boolean = false) {
        cancelSpeechWatch()
        val generation = speechGeneration
        val watch = Runnable {
            if (generation != speechGeneration || speechRecognizer == null) return@Runnable
            directMic.noWords(usingLocalSpeech)
            if (listening) {
                releaseSpeechRecognizer()
                sendSpeech("error", code = 6)
                return@Runnable
            }
            releaseSpeechRecognizer()
            // The first stall reopens the microphone through the normal
            // Dart lifecycle. Bound repeated stalls and expose Retry.
            sendSpeech("error", code = if (++speechStalls < 3) 6 else 3)
        }
        speechWatch = watch
        speechMain.postDelayed(watch, delay)
    }

    private fun ensureSpeechRecognizer(): SpeechRecognizer {
        speechRecognizer?.let { return it }
        val generation = speechGeneration
        val local = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (directMic.preferLocal || !SpeechRecognizer.isRecognitionAvailable(this)) &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(this)) {
            runCatching { SpeechRecognizer.createOnDeviceSpeechRecognizer(this) }.getOrNull()
        } else null
        usingLocalSpeech = local != null
        val recognizer = local ?: SpeechRecognizer.createSpeechRecognizer(this)
        fun live() = generation == speechGeneration && speechRecognizer === recognizer
        recognizer.setRecognitionListener(object : RecognitionListener {
            private var ready = false
            private var begun = false
            private var lastWords = ""

            override fun onReadyForSpeech(params: Bundle?) {
                if (!live()) return
                if (ready || begun) return
                ready = true
                armSpeechWatch(10_000L, listening = true)
                sendSpeech("ready")
            }

            override fun onBeginningOfSpeech() {
                if (!live()) return
                if (begun) return
                begun = true
                armSpeechWatch(14_000L, listening = true)
                sendSpeech("speaking")
            }

            override fun onRmsChanged(rmsdB: Float) {
                if (!live()) return
                val now = SystemClock.elapsedRealtime()
                // RMS units are provider-specific. Never stop the engine
                // on a low reading: whispers can stay below 2 for the
                // entire phrase. Use partial/final text and its own endpoint.
                if (now - speechLastLevelAt < 80) return
                speechLastLevelAt = now
                val level = (rmsdB / 12f).coerceIn(0f, 1f)
                sendSpeech("level", level = level)
            }

            override fun onBufferReceived(buffer: ByteArray?) {}

            override fun onEndOfSpeech() {
                if (!live()) return
                armSpeechWatch(3_000L, listening = lastWords.isBlank())
                sendSpeech("end")
                // End of speech is already terminal for capture. Calling
                // stopListening again races onResults and can emit ERROR_CLIENT.
            }

            override fun onError(error: Int) {
                if (!live()) return
                cancelSpeechWatch()
                if (error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT ||
                    error == SpeechRecognizer.ERROR_NO_MATCH ||
                    error == SpeechRecognizer.ERROR_AUDIO || error == SpeechRecognizer.ERROR_NETWORK ||
                    error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT || error == SpeechRecognizer.ERROR_SERVER) {
                    if (lastWords.isBlank()) directMic.noWords(usingLocalSpeech)
                }
                if (usingLocalSpeech && (error == 12 || error == 13) &&
                    SpeechRecognizer.isRecognitionAvailable(this@MainActivity)) {
                    directMic.localUnavailable()
                    sendSpeech("error", code = 8)
                } else {
                    sendSpeech("error", code = error)
                }
            }

            override fun onResults(results: Bundle?) {
                if (!live()) return
                val text = results
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()
                    .orEmpty()
                cancelSpeechWatch()
                if (text.isNotBlank() || lastWords.isNotBlank()) {
                    directMic.heard(usingLocalSpeech)
                    speechStalls = 0
                } else {
                    directMic.noWords(usingLocalSpeech)
                }
                sendSpeech("final", text = text.ifBlank { lastWords })
            }

            override fun onPartialResults(partialResults: Bundle?) {
                if (!live()) return
                val text = partialResults
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()
                    .orEmpty()
                if (text.isNotBlank() && lastWords != text) {
                    speechStalls = 0
                    lastWords = text
                    armSpeechWatch(8_000L)
                    directMic.heard(usingLocalSpeech)
                    sendSpeech("partial", text = text)
                }
            }

            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        speechRecognizer = recognizer
        return recognizer
    }

    private fun forceListenMode() {
        if (adaCallAudioRoute.isInitialized()) adaCallAudioRoute.value?.setCapturing(true)
        val audio = getSystemService(AudioManager::class.java) ?: return
        runCatching {
            if (audio.mode == AudioManager.MODE_IN_COMMUNICATION) {
                audio.mode = AudioManager.MODE_NORMAL
            }
        }
    }

    private fun releaseSpeechRecognizer() {
        cancelSpeechWatch()
        speechGeneration++
        val old = speechRecognizer
        speechRecognizer = null
        runCatching { old?.cancel() }
        runCatching { old?.destroy() }
    }

    private fun sendSpeech(
        type: String,
        text: String = "",
        code: Int = 0,
        level: Float = -1f,
    ) {
        val args = HashMap<String, Any?>()
        args["type"] = type
        if (text.isNotEmpty()) args["text"] = text
        if (code != 0) args["code"] = code
        if (level >= 0f) args["level"] = level
        // События распознавателя приходят на главном потоке, но подстрахуемся:
        // MethodChannel.invokeMethod обязан идти с него.
        runOnUiThread { speechChannel?.invokeMethod("onSpeech", args) }
    }

    private fun stopContinuousSpeech() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            adaContinuousSpeech?.stop()
            adaContinuousSpeech = null
        }
    }

    private fun destroySpeech() {
        speechStalls = 0
        directMic.reset()
        cancelPendingSpeechStart()
        stopContinuousSpeech()
        releaseSpeechRecognizer()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != SPEECH_PERMISSION_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val onGranted = pendingSpeechStart
        val onDenied = pendingSpeechDenied
        pendingSpeechStart = null
        pendingSpeechDenied = null
        if (granted) onGranted?.invoke() else onDenied?.invoke()
    }

    private fun finishDirectTts() {
        if (directTtsMayBeAudible) {
            directTtsTailUntil = android.os.SystemClock.elapsedRealtime() + 180L
            directTtsMayBeAudible = false
        }
    }

    private fun resetTtsPlayback(advance: Boolean = false) {
        if (!advance && adaVoiceADelegate.isInitialized()) adaVoiceA.clearPreview()
        if (adaVoiceADelegate.isInitialized()) adaVoiceA.cancelPending()
        pendingTtsText = null
        activeTtsId = null
        pendingTtsFallback = null
        // On failed stop keep direct output fail-closed until acknowledged.
        runCatching { tts?.stop() }.onSuccess { if (it != TextToSpeech.ERROR) finishDirectTts() }
    }

    private fun prepareTts(language: String) {
        // Russian answers use Xenia once she is downloaded. Do not bind the
        // system engine for that path: it is the robotic voice the call must not use.
        if (isRussianTts(language) && adaVoiceA.supported) {
            runCatching { adaVoiceA.prepare() }
            return
        }
        ensureTts(language)
    }

    private fun isRussianTts(language: String): Boolean =
        language.lowercase(Locale.ROOT).replace('_', '-').substringBefore('-') == "ru"

    private fun ensureTts(language: String) {
        pendingTtsLanguage = language
        if (tts != null) return
        tts = TextToSpeech(this) { status ->
            Handler(Looper.getMainLooper()).post {
                if (tts == null || isDestroyed) return@post
                if (status == TextToSpeech.SUCCESS) {
                    ttsReady = true
                    ttsFailed = false
                    try {
                        tts?.setAudioAttributes(AdaCallAudioRoute.speechAttributes())
                        tts?.setPitch(1.0f)
                        tts?.setSpeechRate(0.88f)
                    } catch (_: Throwable) {}
                    tts?.setOnUtteranceProgressListener(
                        object : UtteranceProgressListener() {
                            override fun onStart(utteranceId: String?) {
                                runOnUiThread {
                                    if (utteranceId != null && activeTtsId == utteranceId &&
                                        pendingTtsFallback == null
                                    ) {
                                        ttsChannel?.invokeMethod("onTtsStarted", null)
                                    }
                                }
                            }

                            override fun onDone(utteranceId: String?) {
                                finishTts(utteranceId, "onTtsDone", null)
                            }

                            @Deprecated("Deprecated in Java")
                            override fun onError(utteranceId: String?) {
                                finishTts(utteranceId, "onTtsError", null)
                            }

                            override fun onError(utteranceId: String?, errorCode: Int) {
                                finishTts(utteranceId, "onTtsError", errorCode)
                            }
                        },
                    )
                    applyTtsLanguage(pendingTtsLanguage)
                    pendingTtsText?.let { text ->
                        pendingTtsText = null
                        if (!doTtsSpeak(text)) {
                            runOnUiThread { ttsChannel?.invokeMethod("onTtsError", null) }
                        }
                    }
                } else {
                    ttsReady = false
                    ttsFailed = true
                    // A failed warm-up means nothing to an active neural utterance.
                    // Only settle a reply that was waiting for this system engine.
                    val waitingSystemReply = pendingTtsText != null
                    pendingTtsText = null
                    if (waitingSystemReply) {
                        ttsChannel?.invokeMethod("onTtsError", null)
                    }
                }
            }
        }
    }

    private fun speakTts(text: String, language: String, rate: Float): Boolean {
        if (text.isBlank()) return false
        if (adaContinuousSpeech == null && adaCallAudioRoute.isInitialized()) adaCallAudioRoute.value?.setCapturing(false)
        resetTtsPlayback(advance = true)
        adaPlayback.clear()
        ttsRate = if (rate.isFinite()) rate.coerceIn(0.85f, 1.10f) else 0.98f
        if (isRussianTts(language) && adaVoiceA.supported) {
            var audible = false
            val accepted = adaVoiceA.speak(
                text = text,
                rate = ttsRate,
                onStarted = {
                    audible = true
                    ttsChannel?.invokeMethod("onTtsStarted", null)
                },
                onDone = { outcome ->
                    if (isDestroyed || isFinishing) return@speak
                    if (outcome == AdaVoiceOutcome.DONE || audible) {
                        ttsChannel?.invokeMethod("onTtsDone", null)
                    } else {
                        Log.w("AgyshaTts", "Ada neural voice unavailable: $outcome")
                        ttsChannel?.invokeMethod("onTtsError", null)
                    }
                },
            )
            if (accepted) return true
            ttsChannel?.invokeMethod("onTtsError", null)
            return true
        }
        return speakSystemTts(text, language)
    }

    private fun speakSystemTts(text: String, language: String): Boolean {
        ensureTts(language)
        if (ttsFailed) return false
        if (!ttsReady) {
            // Движок ещё инициализируется: запоминаем первый ответ, он
            // прозвучит сразу после готовности.
            pendingTtsText = text
            pendingTtsLanguage = language
            return true
        }
        applyTtsLanguage(language)
        return doTtsSpeak(text)
    }

    private fun finishTts(utteranceId: String?, method: String, payload: Int?) {
        runOnUiThread {
            if (utteranceId == null || activeTtsId != utteranceId) return@runOnUiThread
            val fallback = pendingTtsFallback
            if (fallback == null) {
                completeTts(utteranceId, method, payload)
            } else if (method == "onTtsDone") {
                var audible = false
                val started = adaPlayback.play(
                    softenVoice = ttsSoftVoiceId != null,
                    onStarted = {
                        if (activeTtsId == utteranceId) {
                            audible = true
                            ttsChannel?.invokeMethod("onTtsStarted", null)
                        }
                    },
                    onComplete = { success ->
                        if (activeTtsId == utteranceId) {
                            if (success || audible) completeTts(utteranceId, "onTtsDone", null)
                            else tryDirectTts(fallback)
                        }
                    },
                )
                if (!started) tryDirectTts(fallback)
            } else {
                tryDirectTts(fallback)
            }
        }
    }

    private fun completeTts(id: String, method: String, payload: Int?) {
        if (activeTtsId != id) return
        finishDirectTts()
        activeTtsId = null
        pendingTtsFallback = null
        adaPlayback.clear()
        ttsChannel?.invokeMethod(method, payload)
    }

    private fun tryDirectTts(text: String) {
        pendingTtsFallback = null
        adaPlayback.clear()
        if (!doTtsSpeak(text, useEnvelope = false)) {
            ttsChannel?.invokeMethod("onTtsError", null)
        }
    }

    private fun doTtsSpeak(
        text: String,
        useEnvelope: Boolean = true,
    ): Boolean {
        val engine = tts ?: return false
        val voice = try { engine.voice } catch (_: Exception) { null } ?: return false
        // Verify the actual engine voice, including direct retries. Some
        // engines silently restore the default speaker after setVoice().
        if (!isFeminineVoice(voice)) return false
        if (voice.locale.language != pendingTtsLanguage.lowercase(Locale.ROOT).take(2) ||
            voice.isNetworkConnectionRequired ||
            TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED in voice.features.orEmpty()
        ) return false
        val id = "ada_${++nextTtsId}"
        activeTtsId = id
        pendingTtsFallback = null
        adaPlayback.clear()
        val accepted = try {
            applyAdaProsody(engine, ttsRate, ttsSoftVoiceId == voice.name)
            if (useEnvelope && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val queued = try {
                    val wave = adaPlayback.prepareWave()
                    pendingTtsFallback = text
                    engine.synthesizeToFile(text, Bundle(), wave, id) == TextToSpeech.SUCCESS
                } catch (_: Exception) {
                    false
                }
                if (queued) return true
                pendingTtsFallback = null
                adaPlayback.clear()
                // If synthesizeToFile failed immediately, use a fresh id so a
                // late error from it cannot end the replacement utterance.
                return doTtsSpeak(
                    text,
                    useEnvelope = false,
                )
            }
            noteAdaAudible()
            directTtsMayBeAudible = true
            engine.speak(
                text,
                TextToSpeech.QUEUE_FLUSH,
                null,
                id,
            ) == TextToSpeech.SUCCESS
        } catch (t: Throwable) {
            Log.w("AgyshaTts", "speak failed", t)
            false
        }
        if (!accepted && activeTtsId == id) {
            finishDirectTts()
            activeTtsId = null
        }
        return accepted
    }

    private fun ttsLocale(language: String): Locale = when (language.lowercase(Locale.ROOT).take(2)) {
        "ru" -> Locale.forLanguageTag("ru-RU")
        "fr" -> Locale.FRENCH
        else -> Locale.ENGLISH
    }

    private fun isFeminineVoice(voice: android.speech.tts.Voice): Boolean {
        val tokens = (listOf(voice.name) + voice.features.orEmpty())
            .flatMap { it.lowercase(Locale.ROOT).split('-', '_', ' ', ':', '=') }
            .filter { it.isNotEmpty() }
        if (tokens.any { it in setOf("male", "man", "child", "kid", "мужской", "мужчина") }) {
            return false
        }
        if (tokens.any { it == "female" || it == "woman" }) return true
        // Provider-specific voice IDs are not reliable gender metadata.
        if (tokens.any { it == "женский" || it == "женщина" }) return true
        return tokens.any { it in FEMININE_VOICE_NAMES }
    }

    private fun isInstalledLocalVoice(voice: android.speech.tts.Voice, locale: Locale): Boolean =
        voice.locale.language == locale.language &&
            !voice.isNetworkConnectionRequired &&
            TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in voice.features.orEmpty()

    private fun legacyNumberedVoices(
        engine: TextToSpeech,
        locale: Locale,
    ): List<android.speech.tts.Voice> =
        (engine.voices.orEmpty() + listOfNotNull(engine.voice))
            .filter { isInstalledLocalVoice(it, locale) }
            .distinctBy { it.name }
            .sortedWith(compareByDescending<android.speech.tts.Voice> { isFeminineVoice(it) }
                .thenByDescending { it.locale.country == "RU" }
                .thenByDescending { it.quality }
                .thenBy { it.latency }
                .thenBy { it.name })

    private fun preferredRussianVoice(
        engine: TextToSpeech,
        locale: Locale,
        voices: List<android.speech.tts.Voice>,
    ): android.speech.tts.Voice? {
        if (locale.language != "ru") return null
        // Обновление TTS может добавить женский голос лучшего качества.
        // Старый выбор сохраняем только при равных условиях.
        val prefs = getSharedPreferences("agysha_ada_system_voice", Context.MODE_PRIVATE)
        val key = "default_ru_voice_v3:" + engine.defaultEngine.orEmpty()
        val previousId = prefs.getString(key, null)
        val chosen = voices.firstOrNull { isFeminineVoice(it) } ?: return null
        val remembered = voices.firstOrNull { it.name == previousId }
        if (remembered != null && isFeminineVoice(remembered) &&
            remembered.quality >= chosen.quality && remembered.locale == chosen.locale
        ) return remembered
        prefs.edit().putString(key, chosen.name).apply()
        return chosen
    }

    private fun applyAdaProsody(engine: TextToSpeech, rate: Float, selected: Boolean) {
        // Настоящий женский голос не поднимаем цифрой: setPitch выше 1.0
        // даёт ту самую роботизированную хрипоту. Мягкость — только темп.
        engine.setPitch(1.0f)
        engine.setSpeechRate(
            if (selected) (rate * 0.94f).coerceIn(0.88f, 1.0f) else rate,
        )
    }

    private fun applyTtsLanguage(language: String) {
        val locale = ttsLocale(language)
        val engine = tts ?: return
        ttsSoftVoiceId = null
        try {
            val ordered = legacyNumberedVoices(engine, locale).filter(::isFeminineVoice)
            val fixedRussian = preferredRussianVoice(engine, locale, ordered)
            if (fixedRussian != null && (engine.voice == fixedRussian ||
                    engine.setVoice(fixedRussian) == TextToSpeech.SUCCESS) &&
                engine.voice?.name == fixedRussian.name
            ) {
                ttsSoftVoiceId = fixedRussian.name
                return
            }
            for (alternative in ordered) {
                if (alternative == fixedRussian || !isFeminineVoice(alternative)) continue
                if (engine.setVoice(alternative) == TextToSpeech.SUCCESS &&
                    engine.voice?.name == alternative.name
                ) {
                    ttsSoftVoiceId = alternative.name
                    return
                }
            }

            // No confirmed local female speaker. Never change to the
            // OEM default just because its locale matches.
        } catch (_: Throwable) {
            // doTtsSpeak independently verifies the selected speaker.
        }
    }

    /**
     * Сбрасывает кэш цветов `Resources`.
     *
     * Android кэширует `ColorStateList` в `ResourcesImpl`. После смены обоев
     * системная палитра в ресурсах уже новая, но `getColor` может вернуть
     * значение из кэша — `dynamic_color` показывал цвет ПРОШЛЫХ обоев, даже
     * когда приложение перезапускали. `updateConfiguration` с текущей же
     * конфигурацией — документированный способ очистить этот кэш; макет от
     * него не меняется.
     */
    private var lastWallpaperId: Int? = null

    @Suppress("DEPRECATION")
    private fun invalidateResourcesCache(): Boolean {
        // Do not reconfigure both resource trees on every resume. Dart
        // still reads the live palette (including changes of accent).
        val id = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            runCatching {
                android.app.WallpaperManager.getInstance(this)
                    .getWallpaperId(android.app.WallpaperManager.FLAG_SYSTEM)
            }.getOrNull()?.takeIf { it > 0 }
        } else null
        if (id != null && id == lastWallpaperId) return true
        return try {
            val config = resources.configuration
            val metrics = resources.displayMetrics
            resources.updateConfiguration(config, metrics)
            applicationContext.resources.updateConfiguration(
                config,
                applicationContext.resources.displayMetrics,
            )
            lastWallpaperId = id
            true
        } catch (t: Throwable) {
            Log.w("AgyshaDynamicColor", "invalidate resources cache failed", t)
            false
        }
    }

    /**
     * Режим «Не беспокоить» для звука клавиш. Канал вешается и на главный
     * движок, и на мини-окно Ады: у оверлея свой FlutterEngine, и без этого
     * клавиатура в мини-окне играла бы клики при включённом DND.
     */
    private fun registerDndChannel(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.wetcorp.agysha/dnd").setMethodCallHandler { call, result ->
            when (call.method) {
                "isDndEnabled" -> {
                    val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    val dnd = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        nm.currentInterruptionFilter !=
                            NotificationManager.INTERRUPTION_FILTER_ALL
                    } else {
                        false
                    }
                    result.success(dnd)
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Канал «Ада видит экран». Вешается и на ГЛАВНЫЙ движок, и на движок
     * мини-окна: каналы, созданные в configureFlutterEngine, оверлею не
     * видны — там вызов падал с MissingPluginException, снимок всегда был
     * пустым, и функция не работала именно там, где нужна.
     */
    private fun registerScreenReaderChannel(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.wetcorp.agysha/screen_reader")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(isScreenReaderEnabled())
                    "serviceAlive" -> result.success(ScreenReaderService.isAlive)
                    "getScreenText" -> {
                        // Снимок просят в момент отправки сообщения: если он
                        // старше двух секунд, обходим активное окно заново.
                        // Без этого Ада отвечала по устаревшему тексту (или
                        // по пустому, если событий от системы не было) —
                        // «не видит экран».
                        val stale = System.currentTimeMillis() -
                            ScreenReaderService.latestAt > 2000L
                        if (stale) ScreenReaderService.captureNow()
                        result.success(
                            mapOf(
                                "text" to ScreenReaderService.latestText,
                                "package" to ScreenReaderService.latestPackage,
                                "at" to ScreenReaderService.latestAt,
                            ),
                        )
                    }
                    "openAccessibilitySettings" -> {
                        try {
                            // FLAG_ACTIVITY_NEW_TASK: окно может открыть настройки
                            // и тогда, когда Activity уже не на переднем плане.
                            applicationContext.startActivity(
                                Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            Log.e("MainActivity", "openAccessibilitySettings failed: $e")
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Включён ли ScreenReaderService в системных Спец. возможностях. */
    private fun isScreenReaderEnabled(): Boolean {
        return try {
            val cn = ComponentName(this, ScreenReaderService::class.java)
            // Полная форма: com.pkg/com.pkg.ScreenReaderService
            val full = cn.flattenToString()
            // Короткая форма: com.pkg/.ScreenReaderService
            val short = "$packageName/.${ScreenReaderService::class.java.simpleName}"
            val enabled = Settings.Secure.getString(
                contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
            ) ?: return false
            enabled.split(':').any { it.equals(short, true) || it.equals(full, true) }
        } catch (e: Exception) {
            Log.e("MainActivity", "isScreenReaderEnabled failed: $e")
            false
        }
    }

    /**
     * Форма тактильного импульса.
     *
     * Два уровня отдачи, и оба — короткие, чтобы ощущаться как щелчок, а не
     * как «гул» длинного one-shot на полной амплитуде:
     *
     * 1. Системные примитивы (Android 12+), НО только если мотор задаёт им
     *    НЕНУЛЕВУЮ длительность. `areAllPrimitivesSupported()` на это прошивке
     *    врёт: замер `dumpsys vibrator_manager` на Redmi Note 12 показывает
     *    `supportedPrimitives = [CLICK(0ms), TICK(0ms), ...]` — примитивы
     *    «поддерживаются», но длятся 0 мс, поэтому композиция из них даёт
     *    молчание (так хаптика и пропала целиком).
     * 2. Иначе — короткий one-shot, а для `heavy` двойной щелчок через
     *    `createWaveform(timings, -1)`: без амплитудных данных (мотор этого
     *    не умеет — `capabilities = [ON_CALLBACK, PERFORM_CALLBACK]`) паузы
     *    в таком массиве честные, и 26+46+18 мс читаются как «тук-тук».
     *
     * Заранее определённые эффекты (`EFFECT_TICK`/`EFFECT_CLICK`) убраны
     * вовсе: `supportedEffects` тут пустой список, а `createPredefined()` на
     * неподдерживаемом эффекте не бросает исключение, а молча ничего не
     * делает — то есть была бы ветка, которая гарантированно молчит.
     */
    private fun buildHapticEffect(
        vib: Vibrator,
        kind: String,
        fallbackMs: Int,
        fallbackAmp: Int,
    ): VibrationEffect? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val comp = realPrimitiveComposition(vib, kind)
            if (comp != null) return comp
        }
        if (kind == "heavy") {
            return VibrationEffect.createWaveform(
                longArrayOf(0, fallbackMs.toLong(), 46, (fallbackMs * 0.7).toLong()),
                -1,
            )
        }
        return VibrationEffect.createOneShot(
            fallbackMs.toLong(),
            amplitudeOf(vib, fallbackAmp),
        )
    }

    /**
     * Композиция примитивов, если мотор РЕАЛЬНО её воспроизводит: все
     * запрошенные примитивы поддержаны и имеют ненулевую длительность.
     * `null` — значит полагаться на короткий one-shot.
     */
    private fun realPrimitiveComposition(
        vib: Vibrator,
        kind: String,
    ): VibrationEffect? {
        val ids = intArrayOf(
            VibrationEffect.Composition.PRIMITIVE_TICK,
            VibrationEffect.Composition.PRIMITIVE_CLICK,
        )
        val durations = try {
            vib.getPrimitiveDurations(*ids)
        } catch (e: Exception) {
            Log.e("MainActivity", "getPrimitiveDurations failed: $e")
            return null
        }
        if (durations.size != ids.size || !durations.all { it > 0 }) return null
        if (!vib.areAllPrimitivesSupported(*ids)) return null

        val tick = VibrationEffect.Composition.PRIMITIVE_TICK
        val click = VibrationEffect.Composition.PRIMITIVE_CLICK
        return when (kind) {
            // «Тик» при выборе/скролле — минимальный и очень короткий.
            "select" -> VibrationEffect.startComposition()
                .addPrimitive(tick, 0.55f)
                .compose()
            "light" -> VibrationEffect.startComposition()
                .addPrimitive(tick, 0.9f)
                .compose()
            "medium" -> VibrationEffect.startComposition()
                .addPrimitive(click, 0.85f)
                .compose()
            // Тяжёлый отклик — двойной щелчок: ощущается как «стук»,
            // а не как гул той же длительности.
            "heavy" -> VibrationEffect.startComposition()
                .addPrimitive(click, 1f)
                .addPrimitive(click, 0.7f, 36)
                .compose()
            else -> null
        }
    }

    /** Часть моторов не умеет амплитуду — с ней createOneShot бросает исключение. */
    @Suppress("DEPRECATION")
    private fun amplitudeOf(vib: Vibrator, amp: Int): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !vib.hasAmplitudeControl()) {
            VibrationEffect.DEFAULT_AMPLITUDE
        } else {
            amp
        }

    /** Разрешено ли приложению показывать полноэкранные уведомления (поверх блокировки). */
    private fun canUseFullScreenIntent(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            try {
                nm.canUseFullScreenIntent()
            } catch (e: Exception) {
                Log.e("MainActivity", "canUseFullScreenIntent failed: $e")
                @Suppress("DEPRECATION")
                Settings.canDrawOverlays(this)
            }
        } else {
            @Suppress("DEPRECATION")
            Settings.canDrawOverlays(this)
        }
    }

    /**
     * Открывает ТОТ экран, где реально лежит тумблер «Полноэкранные
     * уведомления».
     *
     * С Android 14 (API 34) доступ к full-screen intent больше не является
     * обычным runtime-разрешением: это app-op `USE_FULL_SCREEN_INTENT`,
     * который по умолчанию стоит в `ignore` у всех, кроме звонилок и
     * будильников-приложений. Замер на телефоне автора (Android 15/HyperOS,
     * `cmd appops get com.wetcorp.agysha`) показал ровно это:
     * `USE_FULL_SCREEN_INTENT: ignore`, а `rejectTime` совпал с моментом
     * срабатывания будильника — система отказывала ровно тогда, когда
     * AlarmReceiver вызывал setFullScreenIntent. Поэтому будильник
     * «приходит только уведомлением».
     *
     * Раньше цепочка вела пользователя в MIUI-редактор разрешений и в
     * обычные настройки уведомлений — там этого тумблера на Android 14+
     * уже нет (он переехал в отдельный список «Специальный доступ →
     * Уведомления с полноэкранным показом»). Теперь первым шагом идёт
     * прямой системный экран выдачи именно этого права.
     */
    private fun openFullScreenGrantSettings(): Boolean {
        // 1. Android 14+: персональный экран права USE_FULL_SCREEN_INTENT.
        //    Фильтр этого экрана в Settings (проверено на телефоне автора:
        //    com.android.settings/.AppManageFullScreenIntent) объявляет
        //    Scheme: "package", то есть интент БЕЗ data не резолвится вообще
        //    (`cmd package query-activities -a …` → "No activities found").
        //    Поэтому пакет кладём И в data-URI, и в extra.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            tryStart(
                Intent(
                    "android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT",
                    Uri.fromParts("package", packageName, null),
                ).putExtra("android.provider.extra.APP_PACKAGE", packageName),
            )
        ) {
            return true
        }
        // 2. MIUI/HyperOS: редактор разрешений приложения.
        if (tryStart(
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .setClassName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.permissions.PermissionsEditorActivity",
                    )
                    .putExtra("extra_pkgname", packageName),
            )
        ) {
            return true
        }
        // 3. Настройки уведомлений приложения.
        if (tryStart(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra("android.provider.extra.APP_PACKAGE", packageName),
            )
        ) {
            return true
        }
        // 4. Карточка приложения в системных настройках.
        return tryStart(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", packageName, null)),
        )
    }

    /** Уже исключено из оптимизации батареи (Android сам это знает). */
    private fun isIgnoringBatteryOptimizations(): Boolean {
        return try {
            val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
            pm.isIgnoringBatteryOptimizations(packageName)
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Открывает экран «оптимизация батареи» для нашего приложения.
     *
     * Порядок важен: на realme/ColorOS общий системный intent
     * `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` либо ничего не делает (если
     * приложение уже в белом списке), либо перехватывается прошивкой и
     * уводит в настройки уведомлений. Поэтому сначала системный диалог
     * «разрешить работу в фоне», затем родные страницы прошивки, затем
     * ОБЩИЙ список «Оптимизация батареи» (он есть на любом Android и
     * работает без спецразрешений), и только потом карточка приложения.
     */
    private fun openBatterySettings(): String {
        if (!isIgnoringBatteryOptimizations()) {
            val request = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.fromParts("package", packageName, null),
            )
            if (tryStart(request)) return "request"
        }

        // Родные страницы realme UI / ColorOS. Неверный component просто не
        // запустится (tryStart вернёт false) — идём дальше по цепочке.
        val oemComponents = listOf(
            ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity"),
            ComponentName("com.oplus.battery", "com.oplus.powermanager.fuelgaue.HighPowerConsumptionActivity"),
            ComponentName("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity"),
            ComponentName("com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.HighPowerConsumptionActivity"),
        )
        for (cn in oemComponents) {
            val i = Intent().apply {
                component = cn
                putExtra("package_name", packageName)
                putExtra("pkg_name", packageName)
            }
            if (tryStart(i)) return "oem"
        }

        // Общий список «Оптимизация батареи» — без разрешений, на всех Android.
        if (tryStart(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))) {
            return "list"
        }

        return if (tryStart(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.fromParts("package", packageName, null)),
            )
        ) {
            "info"
        } else {
            "failed"
        }
    }

    /** Запускает экран настроек с FLAG_ACTIVITY_NEW_TASK; true если открылся. */
    private fun tryStart(i: Intent): Boolean {
        return try {
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            // Никакого resolveActivity(): с Android 11+ пакетная видимость
            // делает такие запросы бесполезными (Settings виден для запуска,
            // но не для резолва). Проверяем самим запуском.
            startActivity(i)
            true
        } catch (e: Exception) {
            Log.e("MainActivity", "open settings failed: $e")
            false
        }
    }

    private fun maybeNotifyBootReschedule() {
        if (intent?.getBooleanExtra("boot_completed", false) != true) return
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                methodChannel?.invokeMethod("onBootCompleted", null)
            } catch (e: Exception) {
                Log.e("MainActivity", "onBootCompleted invoke failed: $e")
            }
        }, 1500)
    }

    /**
     * Writes [bytes] into public Download/[subDir]/[fileName].
     * Uses MediaStore on API 29+ so no storage permission is required.
     * Returns a human-readable path string for the snackbar.
     */
    private fun saveBytesToDownloads(fileName: String, bytes: ByteArray, subDir: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/$subDir"

            // Удаляем предыдущие файлы с тем же именем, ВКЛЮЧАЯ «зависшие»
            // PENDING-строки от оборванных бэкапов: MediaStore по умолчанию
            // прячет их в запросах, и они копились — файл-менеджер показывал
            // «PENDING agysha-auto-backup.json» вместо нормального имени.
            // Ищем и точное имя, и временные имена «.pending-<id>-<имя>».
            val exactSel =
                "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND ${MediaStore.MediaColumns.RELATIVE_PATH}=?"
            val orphanSel =
                "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ? AND ${MediaStore.MediaColumns.RELATIVE_PATH}=?"
            // Удаление старой копии — best-effort, но НЕ должно ронять экспорт.
            //
            // Грабли: после переустановки приложения (автообновление/новая
            // подпись) строка файла в MediaStore остаётся «чужой» — запись
            // принадлежала прошлому владельцу. Тогда `resolver.delete` бросает
            // `RecoverableSecurityException` (Android 10+), и раньше это
            // исключение всплывало из `saveBytesToDownloads`, установка
            // бэкапа срывалась целиком. Теперь ошибка удаления только
            // логируется: новая копия всё равно запишется и заменит старую по
            // имени, а «зависшая» строка будет подчищена следующим экспортом.
            for (id in downloadIds(
                resolver,
                exactSel,
                arrayOf(fileName, "$relativePath/"),
                null,
                pendingMode = 1,
            ) + downloadIds(
                resolver,
                orphanSel,
                arrayOf(".pending-%$fileName", "$relativePath/"),
                null,
                pendingMode = 2,
            )) {
                try {
                    resolver.delete(
                        MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                        "${MediaStore.MediaColumns._ID}=?",
                        arrayOf(id.toString()),
                    )
                } catch (e: Exception) {
                    Log.w("MainActivity", "could not delete old backup row $id: $e")
                }
            }
            // Best-effort: физические «сироты» .pending-… (строки в MediaStore
            // уже потеряны, на MIUI удаление строки не всегда стирает файл).
            // Если доступа нет — просто пропускаем, на следующем экспорте
            // попробуем снова.
            try {
                val downloadDir =
                    File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), subDir)
                val orphans = downloadDir.listFiles { f ->
                    f.name.startsWith(".pending-") && f.name.endsWith(fileName)
                } ?: emptyArray()
                for (o in orphans) {
                    try {
                        if (o.delete()) {
                            Log.i("MainActivity", "deleted orphan ${o.name}")
                        }
                    } catch (ignored: Exception) {}
                }
            } catch (ignored: Exception) {}

            // Прямая запись БЕЗ PENDING-фазы. Раньше: insert(IS_PENDING=1) →
            // байты → снять флаг. На MIUI/HyperOS снятие флага ненадёжно
            // (update возвращает 0), и файл навсегда оставался в шторке
            // файлового менеджера как «.pending-<ts>-agysha-auto-backup.json»
            // — бэкап выглядел сломанным. Небольшой JSON пишется целиком
            // за один вызов: риск «полузаписанного» файла минимален, зато
            // бэкап ВСЕГДА появляется под нормальным именем.
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert returned null")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IllegalStateException("Could not open output stream")
            Log.i("MainActivity", "saveToDownloads OK: $relativePath/$fileName (${bytes.size} bytes)")
            // Ограничение: в папке остаётся НЕ БОЛЬШЕ 2 копий бэкапа
            // (авто + ручной) — старые лишние удаляются, папка не засоряется.
            trimBackupCopies(resolver, relativePath)
            return "Download/$subDir/$fileName"
        }

        @Suppress("DEPRECATION")
        val base = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val dir = File(base, subDir)
        if (!dir.exists() && !dir.mkdirs()) {
            throw IllegalStateException("Cannot create ${dir.absolutePath}")
        }
        val file = File(dir, fileName)
        FileOutputStream(file).use { out ->
            out.write(bytes)
            out.flush()
        }
        return file.absolutePath
    }

    /**
     * Оставляет в Download/[relativePath] не более 2 файлов бэкапа
     * (имена начинаются с "agysha"), удаляя более старые копии.
     */
    private fun trimBackupCopies(resolver: android.content.ContentResolver, relativePath: String) {
        try {
            val selection =
                "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?"
            val args = arrayOf("$relativePath/", "agysha%")
            // Сначала обычные (новые сверху), затем «зависшие» PENDING-хвосты
            // (по определению старые) — они чистятся первыми и не забивают
            // лимит 2 копий.
            val ids = (
                downloadIds(
                    resolver,
                    selection,
                    args,
                    "${MediaStore.MediaColumns.DATE_ADDED} DESC",
                    pendingMode = 0,
                ) + downloadIds(resolver, selection, args, null, pendingMode = 2)
            ).toMutableList()
            if (ids.size > 2) {
                for (i in 2 until ids.size) {
                    resolver.delete(
                        MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                        "${MediaStore.MediaColumns._ID}=?",
                        arrayOf(ids[i].toString()),
                    )
                }
            }
        } catch (e: Exception) {
            Log.e("MainActivity", "trimBackupCopies failed: $e")
        }
    }

    /// Собирает _ID файлов Download, подходящих под [selection].
    /// [pendingMode]: 0 — только обычные, 1 — обычные + PENDING,
    /// 2 — только PENDING. MediaStore прячет pending-строки в обычных
    /// запросах — их видно только через QUERY_ARG_MATCH_PENDING (API 30+).
    private fun downloadIds(
        resolver: android.content.ContentResolver,
        selection: String,
        args: Array<String>,
        sortOrder: String?,
        pendingMode: Int,
    ): List<Long> {
        val ids = LinkedHashSet<Long>()
        if (pendingMode != 2) {
            resolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.MediaColumns._ID),
                selection,
                args,
                sortOrder,
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                while (cursor.moveToNext()) {
                    ids.add(cursor.getLong(idCol))
                }
            }
        }
        if (pendingMode != 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bundle = Bundle().apply {
                putInt(MediaStore.QUERY_ARG_MATCH_PENDING, 1)
                putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args)
            }
            resolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.MediaColumns._ID),
                bundle,
                null,
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                while (cursor.moveToNext()) {
                    ids.add(cursor.getLong(idCol))
                }
            }
        }
        return ids.toList()
    }

    /**
     * Канал автообновления `com.wetcorp.agysha/updater`.
     *
     * Отдаёт версию установленного APK и ABI, разрешает ли установку из этого
     * источника, открывает системные настройки и ЗАПУСКАЕТ установку
     * скачанного APK. Перед установкой при заданном [sha256] сверяет SHA-256
     * файла с хешем из GitHub-релиза — при расхождении установку не даём.
     */
    private fun registerUpdaterChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.wetcorp.agysha/updater",
        )
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                // Установку ставит обычный системный установщик
                // (installWithSystemInstaller): система сама сообщает об
                // итоге, придержанного результата сессии больше не бывает.
                // Метод оставлен ради формы канала и всегда отдаёт null.
                "consumeInstallResult" -> {
                    result.success(null)
                }
                "showShadeProgress" -> result.success(runCatching {
                    ShadeUpdate(applicationContext).progress()
                }.getOrDefault(false))
                "showShadeUpdate" -> result.success(runCatching {
                    ShadeUpdate(applicationContext).offer(
                        org.json.JSONObject(call.argument<String>("release")!!),
                        call.argument<String>("title")!!, call.argument<String>("body")!!,
                        call.argument<String>("update")!!, call.argument<String>("later")!!
                    )
                }.getOrDefault(false))
                "scheduleReleaseCheck" -> {
                    runCatching { ReleaseCheckWorker.schedule(applicationContext) }
                        .onSuccess { result.success(true) }
                        .onFailure { result.error("schedule", it.message, null) }
                }
                "appInfo" -> {
                    try {
                        @Suppress("DEPRECATION")
                        val pi = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pi.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pi.versionCode.toLong()
                        }
                        result.success(
                            mapOf(
                                "versionCode" to code,
                                "versionName" to (pi.versionName ?: "0"),
                            ),
                        )
                    } catch (e: Exception) {
                        result.error("APP_INFO", e.message, null)
                    }
                }
                "supportedAbi" -> {
                    result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a")
                }
                "canInstall" -> {
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(ok)
                }
                "openInstallSettings" -> {
                    try {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            ),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // Открывает экран Play Protect / «Безопасность». Нужен, когда
                // система отклонила самообновление (STATUS_FAILURE_BLOCKED):
                // там пользователь видит вердикт и может его переопределить.
                // Прямого действия «открыть Play Protect» в API нет, поэтому
                // сперва пробуем известный экран Google Play Services
                // (Android 13+), затем общий экран настроек безопасности.
                "openPlayProtectSettings" -> {
                    var opened = false
                    val targets = listOf<Intent>(
                        Intent().setClassName(
                            "com.google.android.gms",
                            "com.google.android.gms.security.settings.VerifyAppsSettingsActivity",
                        ),
                        Intent(Settings.ACTION_SECURITY_SETTINGS),
                    )
                    for (intent in targets) {
                        try {
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            opened = true
                            break
                        } catch (e: Exception) {
                            Log.w("MainActivity", "openPlayProtectSettings: $e")
                        }
                    }
                    result.success(opened)
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    val expected = call.argument<String>("sha256")
                    if (path.isNullOrEmpty()) {
                        result.error("BAD_ARGS", "path is required", null)
                        return@setMethodCallHandler
                    }
                    if (expected.isNullOrEmpty() || !expected.matches(Regex("^[0-9a-fA-F]{64}$"))) {
                        result.error("BAD_HASH", "A valid SHA-256 digest is required", null)
                        return@setMethodCallHandler
                    }
                    val file = File(path)
                    Thread {
                        val actual = fileSha256(file)
                        runOnUiThread {
                            when {
                                actual == null -> result.error("NO_FILE", path, null)
                                !actual.equals(expected, ignoreCase = true) ->
                                    result.error("HASH_MISMATCH", actual, null)
                                else -> try {
                                    installWithSystemInstaller(file)
                                    result.success(true)
                                } catch (e: Exception) {
                                    Log.e("MainActivity", "installApk failed: $e")
                                    result.error("INSTALL", e.message, null)
                                }
                            }
                        }
                    }.start()
                }
                // Скачивание через системный DownloadManager: он живёт в
                // службе загрузок Android, поэтому сворачивание приложения,
                // уход на другой экран и даже выгрузка процесса не рвут
                // загрузку. Раньше качал Dart-изолят: в фоне его
                // приостанавливали, поток таймаутил и обновление «стопало».
                "startDownload" -> {
                    val url = call.argument<String>("url")
                    val fileName = call.argument<String>("fileName")
                    val title = call.argument<String>("title") ?: "Agysha"
                    val sha = call.argument<String>("sha256")
                    if (url.isNullOrEmpty() || fileName.isNullOrEmpty()) {
                        result.error("BAD_ARGS", "url and fileName are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(startNativeDownload(url, fileName, title, sha))
                    } catch (e: Exception) {
                        Log.e("MainActivity", "startDownload failed: $e")
                        result.error("DOWNLOAD", e.message, null)
                    }
                }
                "downloadStatus" -> result.success(nativeDownloadStatus())
                "cancelDownload" -> {
                    cancelNativeDownload()
                    result.success(true)
                }
                // Установка уже запущена: забываем id загрузки, чтобы при
                // следующем старте не открывать установщик повторно. Сам
                // файл не удаляем — система ещё читает его.
                "ackDownload" -> {
                    updatePrefs.edit().putLong("id", -1L).apply()
                    result.success(true)
                }
                // APK скачан, но не встал (битый файл, чужой хеш): убираем и
                // файл, и запись загрузки. Иначе менеджер снова отдаёт его
                // как готовый и «Обновить» больше никогда не качает.
                "discardDownload" -> {
                    val path = updatePrefs.getString("file", null)
                    cancelNativeDownload()
                    try {
                        val f = path?.let { File(it) }
                        if (f != null && f.exists()) f.delete()
                    } catch (e: Exception) {
                        Log.e("MainActivity", "discardDownload failed: $e")
                    }
                    result.success(true)
                }
                // Запуск по кнопке «Обновить» из шторки. На части прошивок
                // система отдаёт его не как ответ на действие, а как обычный
                // запуск: actionId теряется, и Dart запускал приложение в
                // никуда — «кнопка не работает». Флаг ставим в onCreate/
                // onNewIntent и забираем здесь ровно один раз.
                "consumeUpdateAction" -> {
                    val pending = updatePrefs.getString(PENDING_UPDATE_ACTION, null)
                    if (pending != null) {
                        updatePrefs.edit().remove(PENDING_UPDATE_ACTION).apply()
                    }
                    result.success(pending)
                }
                // После успешной установки APK больше не нужен: удаляем его
                // при первом запуске НОВОЙ версии. Имя файла содержит версию,
                // поэтому удаляем только файлы текущей версии — загрузку
                // следующего обновления это не задевает.
                "cleanupUpdates" -> {
                    try {
                        val removed = cleanupInstalledApks()
                        result.success(removed)
                    } catch (e: Exception) {
                        Log.e("MainActivity", "cleanupUpdates failed: $e")
                        result.success(0)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Настройки нативного загрузчика обновлений: id загрузки и её файл. */
    private val updatePrefs by lazy {
        getSharedPreferences("agysha_updater", Context.MODE_PRIVATE)
    }

    /**
     * Чистит папку обновлений и кэш от APK прошлых релизов.
     *
     * Раньше удалялся только APK текущей версии, и после каждого обновления
     * в папке оставался APK предыдущего релиза (arm64 ~50 МБ), копились
     * десятки мегабайт. Теперь удаляем ВСЁ, кроме файла идущей прямо сейчас
     * загрузки: установленный APK приложению больше не нужен.
     * Возвращает число удалённых файлов.
     */
    private fun cleanupInstalledApks(): Int {
        val activePath = updatePrefs.getString("file", null)
        val activeId = updatePrefs.getLong("id", -1L)
        // Докачка в процессе — её файл не трогаем.
        val keep = if (activeId != -1L) activePath else null
        var removed = 0

        fun sweep(dir: File?) {
            dir?.listFiles()?.forEach { f ->
                if (!f.isFile) return@forEach
                if (keep != null && f.absolutePath == keep) return@forEach
                val isPart = f.name.endsWith(".part")
                val fresh = System.currentTimeMillis() - f.lastModified() < 10 * 60_000L
                // Свежий .part — незавершённая докачка; её не сносим.
                if (isPart && fresh) return@forEach
                if (!f.name.endsWith(".apk") && !isPart) return@forEach
                try {
                    if (f.delete()) removed++
                } catch (_: Exception) {}
            }
        }

        sweep(File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "updates"))
        // Flutter качал APK в getTemporaryDirectory() — там остаются файлы
        // прежних версий, если обновление шло через фоновый загрузчик.
        sweep(File(cacheDir, "agysha-downloads"))
        sweep(cacheDir)

        // Установленный файл больше не нужен и менеджеру загрузок.
        val saved = updatePrefs.getString("file", null)
        if (saved != null && !File(saved).exists()) {
            updatePrefs.edit().putLong("id", -1L).apply()
        }
        return removed
    }

    /** SHA-256 файла в hex; null — файл не читается. */
    private fun fileSha256(file: File): String? = try {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            var n = input.read(buf)
            while (n > 0) {
                md.update(buf, 0, n)
                n = input.read(buf)
            }
        }
        md.digest().joinToString("") { "%02x".format(it.toInt() and 0xFF) }
    } catch (e: Exception) {
        Log.e("MainActivity", "sha256 failed: $e")
        null
    }

    /** Куда DownloadManager кладёт APK: своя папка приложения, не общая. */
    private fun updaterFile(fileName: String): File {
        val dir = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "updates")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, fileName)
    }

    /**
     * Ставит загрузку в системный DownloadManager и запоминает её id.
     *
     * Файл, скачанный в прошлый раз и оставшийся на месте, повторно не
     * качается: возвращаем готовый путь, чтобы установка началась сразу.
     */
    private fun startNativeDownload(
        url: String,
        fileName: String,
        title: String,
        sha: String?,
    ): Map<String, Any?> {
        val file = updaterFile(fileName)
        val savedFile = updatePrefs.getString("file", null)
        if (file.exists() && file.length() > 0 && savedFile == file.absolutePath) {
            // Файл мог остаться от сорванной прошлой попытки (или от другой
            // сборки). Установщик сверяет хеш и отказывает, а менеджер
            // загрузок продолжал отдавать этот же файл как «готовый» —
            // каждое следующее «Обновить» упиралось в него и не качало
            // ничего. Годный файл отдаём сразу, битый убираем и качаем заново.
            val expected = if (!sha.isNullOrEmpty()) {
                sha
            } else {
                updatePrefs.getString("sha256", null)
            }
            val expectedValid =
                expected != null && Regex("^[0-9a-fA-F]{64}$").matches(expected)
            if (expectedValid && fileSha256(file)?.equals(expected, true) == true) {
                return mapOf(
                    "status" to "done",
                    "path" to file.absolutePath,
                    "sha256" to expected,
                )
            }
            Log.w("MainActivity", "startDownload: stale APK hash mismatch, re-downloading")
            file.delete()
            updatePrefs.edit().putLong("id", -1L).apply()
        }
        val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        // Прошлую (устаревшую или битую) загрузку убираем из менеджера.
        val previous = updatePrefs.getLong("id", -1L)
        if (previous > 0) {
            try {
                dm.remove(previous)
            } catch (_: Exception) {}
        }
        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle(title)
            .setDescription("Скачивание обновления")
            // Своей строки у менеджера загрузок нет вовсе: ход загрузки
            // показывает приложение (плашка и своя строка прогресса), и она
            // же себя убирает. VISIBILITY_VISIBLE на MIUI/HyperOS оставляла
            // в шторке «загрузка завершена» уже после установки — человек
            // читал это как «APK скачан, а обновления всё нет».
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_HIDDEN)
            .setMimeType("application/vnd.android.package-archive")
            .setDestinationInExternalFilesDir(
                this,
                Environment.DIRECTORY_DOWNLOADS,
                "updates/$fileName",
            )
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(false)
        request.addRequestHeader("User-Agent", "Agysha")
        val id = dm.enqueue(request)
        updatePrefs.edit()
            .putLong("id", id)
            .putString("file", file.absolutePath)
            .putString("sha256", sha ?: "")
            .apply()
        return mapOf("status" to "started", "path" to file.absolutePath)
    }

    /**
     * Состояние текущей загрузки: `none`, `running` (с прогрессом), `done`
     * (с путём и хешем) или `failed`. По нему Dart-сторона понимает, что
     * загрузка пережила сворачивание и её пора ставить.
     */
    private fun nativeDownloadStatus(): Map<String, Any?> {
        val id = updatePrefs.getLong("id", -1L)
        if (id <= 0) return mapOf("status" to "none")
        val path = updatePrefs.getString("file", null)
        val sha = updatePrefs.getString("sha256", "") ?: ""
        val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val cursor = try {
            dm.query(DownloadManager.Query().setFilterById(id))
        } catch (e: Exception) {
            null
        } ?: return mapOf("status" to "none")
        cursor.use { c ->
            if (!c.moveToFirst()) return mapOf("status" to "none")
            val state = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val total = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
            val soFar =
                c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            return when (state) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    val f = path?.let { File(it) }
                    if (f != null && f.exists() && f.length() > 0) {
                        mapOf(
                            "status" to "done",
                            "path" to f.absolutePath,
                            "sha256" to sha,
                        )
                    } else {
                        updatePrefs.edit().putLong("id", -1L).apply()
                        mapOf("status" to "failed", "reason" to "file missing")
                    }
                }
                DownloadManager.STATUS_FAILED -> {
                    updatePrefs.edit().putLong("id", -1L).apply()
                    mapOf("status" to "failed", "reason" to "dm failed")
                }
                else -> mapOf(
                    "status" to "running",
                    "bytes" to soFar,
                    "progress" to if (total > 0) soFar.toDouble() / total else 0.0,
                    "sha256" to sha,
                )
            }
        }
    }

    private fun cancelNativeDownload() {
        val id = updatePrefs.getLong("id", -1L)
        if (id > 0) {
            try {
                val dm = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                dm.remove(id)
            } catch (_: Exception) {}
        }
        updatePrefs.edit().putLong("id", -1L).apply()
    }

    /**
     * Запускает установку скачанного APK ОБЫЧНЫМ системным установщиком
     * (Intent.ACTION_VIEW через FileProvider).
     *
     * Почему не сессией PackageInstaller. Раньше здесь была сессия
     * (`installViaSession`): она объявляет приложение ВЛАДЕЛЬЦЕМ своих
     * обновлений и на части прошивок убирает лишнее подтверждение. Но вместе
     * с ней система начинала трактовать установку как «самообновление в
     * обход пользователя», и на незнакомом сайдлоаде Play Protect показывал
     * «вредоносное приложение заблокировано» вместо обычной проверки. То есть
     * цена ускорения — сама возможность обновиться.
     *
     * Обычный путь честнее: система показывает СВОЙ экран «Установить
     * обновление?» с проверкой Play Protect, а пользователь нажимает «Всё
     * равно установить». Никаких разрешений на установку без подтверждения
     * (`UPDATE_PACKAGES_WITHOUT_USER_ACTION`) приложение не просит и не
     * использует. Подтверждение может потребоваться один раз на версию —
     * это ожидаемое поведение сайдлоада, а не «лишний диалог».
     *
     * Разрешение REQUEST_INSTALL_PACKAGES нужно и здесь: без него система не
     * покажет даже экран установки для APK, пришедшего из приложения.
     */
    private fun installWithSystemInstaller(file: File) {
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file,
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_ACTIVITY_NEW_TASK,
            )
        }
        startActivity(intent)
    }

    /**
     * Задачу убрали из недавних или приложение закрыли кнопкой «назад».
     *
     * Сохраняем метку закрытия и освобождаем музыкальный движок после
     * отвязки Activity. Будильники остаются под управлением AlarmManager.
     */
    override fun onDestroy() {
        alarmPreview?.close()
        alarmPreview = null
        val closingTask = isFinishing && !isChangingConfigurations
        if (closingTask) {
            taskClosedAfterDestroy = true
            getSharedPreferences(LIFECYCLE_PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(TASK_CLOSED_KEY, true).apply()
        }
        adaCallActivityVisible = false
        setAdaCallAudioRoute(false)
        AdaCallForegroundService.end(applicationContext, adaCallForegroundOwner)
        pendingSpeechStart = null
        pendingSpeechDenied = null
        destroySpeech()
        ttsReady = false
        try {
            activeTtsId = null
            pendingTtsFallback = null
            if (adaVoiceADelegate.isInitialized()) adaVoiceA.close()
            adaPlayback.clear()
            tts?.stop()
            tts?.shutdown()
        } catch (_: Throwable) {}
        tts = null
        ttsReady = false
        ttsFailed = false
        pendingTtsText = null
        super.onDestroy()
        if (closingTask) {
            stopService(Intent(applicationContext, OverlayService::class.java))
            if (AdaReplyService.deferShutdown()) return
            stopService(Intent(applicationContext, AudioService::class.java))
            // Плагин проверяет, не привязалась ли к движку новая Activity.
            AudioServicePlugin.disposeFlutterEngine()
        }
    }

    /**
     * Движок после «убрать из недавних» — тот же самый.
     *
     * `AudioServiceActivity` берёт движок из кэша `AudioServicePlugin`
     * (ради музыки в фоне), а `launchMode=singleTask` переиспользует задачу.
     * Задачу снесли — активность уничтожилась, но Flutter-движок и всё
     * состояние Dart остались жить. При следующем открытии активность
     * цепляется к ТОМУ ЖЕ движку, и его lifecycle-канал может остаться на
     * `paused`/`hidden`: в Dart тогда не приходит `resumed`, планировщик
     * кадров стоит (`framesEnabled == false`), и приложение выглядит «как
     * будто оно в фоне» — застывший кадр без анимаций и реакции.
     *
     * Поэтому при каждом выходе активности на передний план явно повторяем
     * `appIsResumed()`. Событие идемпотентно (повторный `resumed` безопасен,
     * перепланировка уведомлений в Dart троттлится), а будильники и служба
     * звонка живут в своих сервисах и этой правкой не затрагиваются.
     */
    override fun onPostResume() {
        super.onPostResume()
        try {
            flutterEngine?.lifecycleChannel?.appIsResumed()
        } catch (e: Exception) {
            Log.e("MainActivity", "appIsResumed failed: $e")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Активность уже жива (приложение было на экране) — флаги
        // «поверх блокировки / не гасить экран» нужно ставить заново,
        // в onCreate они уже не попадут. Сначала флаги (им нужна ещё
        // не тронутая метка Ады), потом разбор extra.
        applyAlarmWindowFlags()
        applyAdaWindowFlags()
        // Приложение было в памяти: пузырь просит открыть чат Ады.
        captureOpenAdaChat(intent)
        captureUpdateAction(intent)

        // Уведомления НЕ отменяем здесь — fullScreenIntent только что
        // открыл приложение и убийство нотификации закроет WakeTaskScreen.
        // Отмена происходит только когда пользователь решил задачу
        // (через stopAlarmSound в Dart-канале).

        val payload = intent.getStringExtra("payload")
        val actionId = intent.getStringExtra("actionId")
        if (!actionId.isNullOrEmpty() && actionId != "dismiss") {
            // Кнопка уведомления («Обновить» и т.п.) открыла активность:
            // actionId обязан доехать до Dart даже если payload пуст —
            // для «Обновить» версия берётся из кэша выпуска. Плагин
            // уведомлений тоже получит этот intent, но payload здесь
            // НЕ удаляем — иначе его onDidReceiveNotificationResponse
            // придёт с пустым payload, и нажатие молча ничего не сделает.
            methodChannel?.invokeMethod(
                "onNewNotificationAction",
                mapOf("payload" to payload, "actionId" to actionId),
            )
        } else if (!payload.isNullOrEmpty()) {
            methodChannel?.invokeMethod("onNewAlarmPayload", payload)
            intent.removeExtra("payload")
        }
        // Свайп-удаление основного уведомления (см. handleCancelAlarm):
        // в hot-режиме приходит сюда, глушим звонок/вибрацию немедленно.
        handleCancelAlarm()
        // Приложение уже было запущено, а телефон перезагрузился —
        // сигнализируем Dart, чтобы перепланировал будильники.
        if (intent.getBooleanExtra("boot_completed", false)) {
            maybeNotifyBootReschedule()
        }
    }

    private fun cancelAlarmNotifications() {
        try {
            val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            // Отменяем все уведомления с категорией ALARM.
            nm.activeNotifications
                .filter { it.notification.category == "alarm" }
                .forEach { NotificationManagerCompat.from(this).cancel(it.id) }
        } catch (e: Exception) {
            Log.e("MainActivity", "Cancel notifications failed: $e")
        }
    }
}
