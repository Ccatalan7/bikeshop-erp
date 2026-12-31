import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val androidSigningProperties = Properties()
val androidSigningPropertiesFile = rootProject.file("key.properties")
if (androidSigningPropertiesFile.exists()) {
    androidSigningPropertiesFile.inputStream().use(androidSigningProperties::load)
}

fun signingValue(environmentName: String, propertyName: String): String? =
    System.getenv(environmentName)?.takeIf { it.isNotBlank() }
        ?: androidSigningProperties.getProperty(propertyName)?.takeIf { it.isNotBlank() }

val androidReleaseKeystorePath =
    signingValue("VINABIKE_ANDROID_KEYSTORE_PATH", "storeFile")
val androidReleaseStorePassword =
    signingValue("VINABIKE_ANDROID_STORE_PASSWORD", "storePassword")
val androidReleaseKeyAlias =
    signingValue("VINABIKE_ANDROID_KEY_ALIAS", "keyAlias")
val androidReleaseKeyPassword =
    signingValue("VINABIKE_ANDROID_KEY_PASSWORD", "keyPassword")
val isAndroidReleaseBuild = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}
val useReleaseSigningForLocalDebug =
    System.getenv("VINABIKE_ANDROID_DEBUG_USE_RELEASE_SIGNING") == "1"

if (isAndroidReleaseBuild) {
    require(!androidReleaseKeystorePath.isNullOrBlank()) {
        "VINABIKE_ANDROID_KEYSTORE_PATH (or android/key.properties storeFile) is required for release builds."
    }
    require(!androidReleaseStorePassword.isNullOrBlank()) {
        "VINABIKE_ANDROID_STORE_PASSWORD (or android/key.properties storePassword) is required for release builds."
    }
    require(!androidReleaseKeyAlias.isNullOrBlank()) {
        "VINABIKE_ANDROID_KEY_ALIAS (or android/key.properties keyAlias) is required for release builds."
    }
    require(!androidReleaseKeyPassword.isNullOrBlank()) {
        "VINABIKE_ANDROID_KEY_PASSWORD (or android/key.properties keyPassword) is required for release builds."
    }
}

android {
    namespace = "com.vinabike.erp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.vinabike.erp"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (!androidReleaseKeystorePath.isNullOrBlank()) {
            create("release") {
                storeFile = file(androidReleaseKeystorePath)
                storePassword = androidReleaseStorePassword
                keyAlias = androidReleaseKeyAlias
                keyPassword = androidReleaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            // Opt-in only: lets a local Flutter debug session replace the
            // installed production APK without clearing its on-device data.
            // No credential is embedded; the existing guarded signing source
            // is used only when the developer explicitly enables the flag.
            if (useReleaseSigningForLocalDebug) {
                signingConfigs.findByName("release")?.let {
                    signingConfig = it
                }
            }
        }
        release {
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
}

flutter {
    source = "../.."
}

/**
 * Los sonidos de los avisos en `res/raw`, que es de donde los toca Android con la app cerrada
 * (NoticeChannels.kt). Son los mismos archivos que toca la app: aquí se copian al compilar.
 */
abstract class NoticeSounds : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val sounds: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val res: DirectoryProperty

    @TaskAction
    fun put() {
        val raw = res.get().dir("raw").asFile
        raw.deleteRecursively()
        sounds.forEach { it.copyTo(raw.resolve(it.name)) }
    }
}

androidComponents.onVariants { variant ->
    val noticeSounds = tasks.register<NoticeSounds>("${variant.name}NoticeSounds") {
        sounds.from(fileTree("../../assets/sounds") { exclude(".*") })
    }
    variant.sources.res?.addGeneratedSourceDirectory(noticeSounds, NoticeSounds::res)
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Comprimir videos de más de 16 MB antes de mandarlos por WhatsApp
    // (VideoCompressor.kt). Misma versión de Media3 que ya traen los plugins de
    // reproducción, para no subir dos copias de la librería.
    implementation("androidx.media3:media3-transformer:1.5.1")
    implementation("androidx.media3:media3-effect:1.5.1")
    implementation("androidx.media3:media3-common:1.5.1")
}
