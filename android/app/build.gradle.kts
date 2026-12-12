plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.cinevora.cinevora"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.cinevora.cinevora"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing comes from environment variables set by CI from repo
    // secrets (see .github/workflows/release.yml). Without them, release
    // builds use the shared TESTING key committed at app/testing-signing.jks,
    // so every build has the same signature and auto-updates can install
    // over each other. That key is public: switch to secrets for production.
    val releaseKeystore = System.getenv("CINEVORA_KEYSTORE_PATH")
    signingConfigs {
        if (releaseKeystore != null && file(releaseKeystore).exists()) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("CINEVORA_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("CINEVORA_KEY_ALIAS")
                keyPassword = System.getenv("CINEVORA_KEY_PASSWORD")
            }
        } else if (file("testing-signing.jks").exists()) {
            create("release") {
                storeFile = file("testing-signing.jks")
                storePassword = "cinevora-testing"
                keyAlias = "cinevora"
                keyPassword = "cinevora-testing"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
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
