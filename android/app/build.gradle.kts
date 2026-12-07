import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Kunci release permanen (2026-12-07): build release ditandatangani
// dengan SATU keystore yang sama di semua build GitHub Actions, supaya
// update bisa install di atas versi lama tanpa uninstall. Sebelum ini,
// build memakai kunci debug yang dibuat ulang tiap runner baru —
// tanda tangan beda tiap build, Android menolak install di atasnya
// ("nabrak") dan Fiz harus uninstall dulu (data ikut hilang).
// keystore.properties dibuat oleh workflow dari GitHub Secret
// KEYSTORE_BASE64 (file keystore TIDAK pernah masuk repo — repo ini
// publik). Tanpa keystore.properties, fallback ke debug seperti dulu.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("keystore.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

android {
    namespace = "com.fiz.asmrplayer.asmr_player"
    // v0.8.1: compileSdk 37 — dependensi mariannmt_wrapper (Bergamot,
    // model manual) mengharuskan compileSdk 37+ (checkReleaseAarMetadata
    // gagal di android-36 pada build v0.8.0 run #9). targetSdk tetap
    // ikut Flutter (36); hanya compileSdk yang dinaikkan.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.fiz.asmrplayer.asmr_player"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // v0.8.2: minSdk 28 — mariannmt_wrapper (Bergamot, model manual)
        // mendeklarasikan minSdk 28; manifest merger gagal kalau app
        // masih minSdk 24 (build v0.8.1 run #10). HP Fiz (Infinix GT 30
        // Pro, Android 15) jauh di atas 28, jadi aman.
        minSdk = 28
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Pakai kunci release permanen kalau keystore.properties ada
            // (build GitHub Actions setelah secrets disiapkan); kalau
            // tidak ada (build lokal / sebelum secrets ada), tetap
            // pakai kunci debug seperti dulu.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // v0.8.0: ML Kit Translate dipakai LANGSUNG (bukan lewat plugin
    // pihak ketiga google_mlkit_translation — registrasi plugin itu
    // gagal diam-diam di build release, lihat
    // SuaraAsmrTranslatorPlugin.kt). Dipakai oleh plugin MethodChannel
    // milik aplikasi sendiri di paket yang sama.
    implementation("com.google.mlkit:translate:17.0.3")
}
