import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// S8 upload key (docs/PLAY_RELEASE.md). android/key.properties is made on Michael's PC by tool/make_upload_key.sh and is
// never in git. Gradle reads it here; nobody prints it.
val uploadKeyFile = rootProject.file("key.properties")
val hasUploadKey = uploadKeyFile.exists()
val uploadKey = Properties().apply { if (hasUploadKey) uploadKeyFile.inputStream().use { load(it) } }

// D-40: MICBOL Player Plus has its OWN key (never the Play upload key): android/key-plus.properties, made by
// tool/make_plus_key.sh, never in git. Every Plus update must be signed with it, forever.
val plusKeyFile = rootProject.file("key-plus.properties")
val hasPlusKey = plusKeyFile.exists()
val plusKey = Properties().apply { if (hasPlusKey) plusKeyFile.inputStream().use { load(it) } }

android {
    namespace = "com.micbol.player"
    // 37 = build tools only (permission_handler 14.2 needs it). Phones: minSdk 24; behaviour: targetSdk 36.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // PERMANENT once on Google Play (DECISIONS D-02). Never change it.
        applicationId = "com.micbol.player"
        // Android 7.0+ (D-05). Play requires target API 36 (docs/PLAY_RELEASE.md).
        minSdk = 24
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "MICBOL Player"
    }

    signingConfigs {
        create("upload") {
            if (hasUploadKey) {
                storeFile = file(uploadKey.getProperty("storeFile"))
                storePassword = uploadKey.getProperty("storePassword")
                keyAlias = uploadKey.getProperty("keyAlias")
                keyPassword = uploadKey.getProperty("keyPassword")
            }
        }
        create("plus") {
            if (hasPlusKey) {
                storeFile = file(plusKey.getProperty("storeFile"))
                storePassword = plusKey.getProperty("storePassword")
                keyAlias = plusKey.getProperty("keyAlias")
                keyPassword = plusKey.getProperty("keyPassword")
            }
        }
    }

    // D-40: two editions from one code base. "play" = the Google Play app (the default: pubspec default-flavor), exactly
    // as before. "plus" = MICBOL Player Plus with the video downloader, shared OUTSIDE Google Play (Play does not allow
    // downloading from YouTube / Facebook). Build: flutter build apk --flavor plus --release --split-per-abi
    flavorDimensions += "edition"
    productFlavors {
        create("play") {
            dimension = "edition"
            // Release: the Play upload key, or the debug key for testing (the Play bundle is refused below then).
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
        }
        create("plus") {
            dimension = "edition"
            applicationIdSuffix = ".plus" // installs beside the Play app
            versionNameSuffix = "-plus"
            manifestPlaceholders["appLabel"] = "MICBOL Player Plus"
            // youtubedl-android finds classes by reflection: without these rules the release app crashes on the
            // first "Getting the downloader ready" (found on the emulator, 2026-12-24).
            proguardFiles("proguard-plus.pro")
            // Release: the Plus key; without it the APK is a test build (debug key) — never share that one.
            signingConfig = signingConfigs.getByName(if (hasPlusKey) "plus" else "debug")
        }
    }

    // Release signing is chosen per edition (productFlavors above): Play → upload key, Plus → Plus key. Debug builds
    // always use the debug key.
}

// The Play bundle (AAB) must never be signed with the debug key. With the two editions (D-40) the task is
// "bundlePlayRelease" (and "bundlePlusRelease"): every release bundle task is guarded.
tasks.matching { it.name.startsWith("bundle") && it.name.endsWith("Release") }.configureEach {
    val keyThere = hasUploadKey
    doFirst {
        if (!keyThere) {
            throw GradleException(
                "No upload key: android/key.properties is missing. Run tool/make_upload_key.sh first (docs/PLAY_RELEASE.md).",
            )
        }
    }
}
if (!hasUploadKey) {
    logger.lifecycle("MICBOL: no android/key.properties — Play release APKs are signed with the DEBUG key (testing only).")
}
if (!hasPlusKey) {
    logger.lifecycle("MICBOL: no android/key-plus.properties — Plus release APKs are signed with the DEBUG key (testing only).")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// The downloader runs python / ffmpeg from the app's native-library folder, so the plus edition keeps its native
// libraries extracted on the phone (the Play edition keeps the smaller default).
androidComponents {
    onVariants(selector().withFlavor("edition" to "plus")) { variant ->
        variant.packaging.jniLibs.useLegacyPackaging.set(true)
    }
}

dependencies {
    // S1: cut / join / save audio as M4A (Google, Apache 2.0). Keep all media3 modules on the same version.
    val media3 = "1.11.1"
    implementation("androidx.media3:media3-transformer:$media3")
    implementation("androidx.media3:media3-common:$media3")
    // S5: FileProvider, to share a saved clip on Android 7–9. Already in the app through audio_service (same version),
    // so this adds no size; Gradle uses the newest version any part of the app asks for.
    implementation("androidx.core:core:1.13.1")
    // D-40 plus edition only: yt-dlp + Python + ffmpeg (+ QuickJS for YouTube) for Android (GPL-3.0). Never in "play".
    val ytdl = "0.18.1"
    "plusImplementation"("io.github.junkfood02.youtubedl-android:library:$ytdl")
    "plusImplementation"("io.github.junkfood02.youtubedl-android:ffmpeg:$ytdl")
}
