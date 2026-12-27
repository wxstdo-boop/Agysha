import java.util.Properties
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// F-Droid keeps the established system TTS and does not depend on a prebuilt ORT binary.
val includeAdaNeuralVoice = providers.gradleProperty("agyshaNeuralVoice").orNull != "false"

val selfUpdate = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",").none { String(Base64.getDecoder().decode(it)) == "AGYSHA_NO_SELF_UPDATE=true" }

android {
    buildFeatures { buildConfig = true }
    namespace = "com.wetcorp.agysha"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    sourceSets.named("main") {
        val flavor = if (includeAdaNeuralVoice) "neuralVoice" else "systemVoiceOnly"
        kotlin.directories += "src/$flavor/kotlin"
        if (includeAdaNeuralVoice) {
            java.srcDir("src/neuralVoice/java")
            assets.srcDir(System.getenv("AGYSHA_VOICE_ASSETS") ?: "src/neuralVoice/assets")
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        buildConfigField("boolean", "SELF_UPDATE", selfUpdate.toString())
        applicationId = "com.wetcorp.agysha"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // A/B движка отрисовки без правки исходников:
        //   AGYSHA_IMPELLER=false flutter build apk --release
        // По умолчанию включён Impeller.
        //
        // Skia пробовали как обход: на Mali-G57 она оказалась ХУЖЕ (владелец
        // сравнил два APK на одном коде). Значит 11 мс растровки — не цена
        // мультисэмплинга, а стоимость самой сцены, и лечится она не сменой
        // движка. Флаг оставлен для проверки на другой карте.
        manifestPlaceholders["enableImpeller"] =
            (findProperty("enableImpeller") as String?)
                ?: System.getenv("AGYSHA_IMPELLER")
                ?: "true"
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias", "")
            keyPassword = keystoreProperties.getProperty("keyPassword", "")
            storeFile = keystoreProperties.getProperty("storeFile")
                ?.takeIf { it.isNotBlank() }
                ?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword", "")
        }
    }

    buildTypes {
        release {
            // Обновление установленного APK требует той же подписи.
            signingConfig = signingConfigs.getByName("release")
            // R8 минификация: включаем сами (свойство shrink=false в
            // gradle.properties отключает сломанную автоматику Flutter-
            // плагина с getDefaultProguardFile в AGP 9). Правила — в
            // android/app/proguard-rules.pro.
            //
            // Быстрые сборки для установки на телефон (БЕЗ R8, в разы
            // быстрее):  AGYSHA_NO_R8=1 flutter build apk --release
            // Финальный релиз собирается как обычно (с R8).
            isMinifyEnabled = System.getenv("AGYSHA_NO_R8") != "1"
            // ВАЖНО: сжатие ресурсов ОТКЛЮЧЕНО. R8 с isShrinkResources
            // вырезал res/raw/*.wav (звуки будильника ссылаются строкой
            // "android.resource://pkg/raw/alarm_default", шинкер их не видит)
            // и переименовывал drawable — уведомления и звуки будильников
            // молча умирали. Код-минификация (R8) остаётся.
            isShrinkResources = false
            proguardFiles("proguard-rules.pro")
            // Картинки пережимаем без потерь: уменьшается вес, вид тот же.
            isCrunchPngs = true
        }
    }

    packaging {
        // Нативные библиотеки (libapp.so + libflutter.so — 23,8 из 31,9 МБ
        // APK) по умолчанию кладутся в APK БЕЗ сжатия: так система грузит их
        // mmap'ом. Deflate сжимает их почти вдвое (31,9 → ~17,5 МБ), плата —
        // распаковка при установке и чуть более долгий первый запуск.
        // Для раздачи APK с GitHub это верный обмен; для Play нужна
        // «магазинная» сборка без сжатия: AGYSHA_UNCOMPRESSED_LIBS=1.
        jniLibs {
            useLegacyPackaging = System.getenv("AGYSHA_UNCOMPRESSED_LIBS") != "1"
        }
    }

    lint {
        // Lint's release analysis (lintVital) runs out of metaspace on this
        // machine and aborts the build. Lint is static analysis only — it
        // doesn't affect the APK output, so skip it for release builds.
        checkReleaseBuilds = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.work:work-runtime:2.11.2")
    if (includeAdaNeuralVoice) {
        implementation("org.tukaani:xz:1.10")
        implementation("com.microsoft.onnxruntime:onnxruntime-android:1.23.2")
    }
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
