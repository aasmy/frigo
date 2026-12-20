import java.util.Properties
import java.io.FileInputStream
import java.util.Base64

// Release signing comes from android/key.properties, which is git-ignored.
// Without it the build still works and falls back to the debug key, so a fresh
// clone runs - but `flutter build appbundle` then produces something the Play
// Store will reject. See STORE_RELEASE.md.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Match the app's placement check before Android merges library manifests.
// No advertising initializer or ad permissions are needed in a local build.
val releaseOptions = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .mapNotNull { encoded ->
        val entry = runCatching { Base64.getDecoder().decode(encoded).decodeToString() }
            .getOrNull() ?: return@mapNotNull null
        val name = entry.substringBefore('=')
        if (name !in setOf("ADMOB_ANDROID_BANNER", "ADMOB_ANDROID_REWARDED", "FRIGO_BILLING_ENABLED")) {
            return@mapNotNull null
        }
        name to entry.substringAfter('=', "").trim()
    }.toMap()
val unitPattern = Regex("ca-app-pub-([0-9]{16})/[0-9]{10}")
val bannerUnit = releaseOptions["ADMOB_ANDROID_BANNER"].orEmpty()
val rewardedUnit = releaseOptions["ADMOB_ANDROID_REWARDED"].orEmpty()
val releaseBilling = releaseOptions["FRIGO_BILLING_ENABLED"] == "true"
val publisher = unitPattern.matchEntire(bannerUnit)?.groupValues?.get(1)
val releaseAds = publisher != null && publisher != "3940256099942544" &&
    bannerUnit != rewardedUnit &&
    publisher == unitPattern.matchEntire(rewardedUnit)?.groupValues?.get(1)

android {
    namespace = "com.pantryai.pantry_ai"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs java.time on older API levels.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.frigo.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (!releaseAds) {
        val overlay = if (releaseBilling) "noAds" else "localOnly"
        sourceSets.getByName("release").manifest.srcFile("src/$overlay/AndroidManifest.xml")
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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

// Fetch the barcode decoder through Play services. Receipt OCR stays bundled.
configurations.configureEach {
    exclude(group = "com.google.mlkit", module = "barcode-scanning")
}

dependencies {
    implementation("com.google.android.gms:play-services-mlkit-barcode-scanning:18.3.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
