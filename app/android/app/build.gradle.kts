plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.drprox.drprox"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.drprox.drprox"
        // The proxmark3 client is built against android-24, and the Bluetooth
        // permission model below is what the plugin already branches on.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Only the ABIs the client is cross-compiled for. Shipping an ABI
        // without a matching libproxmark3.so would install and then fail to
        // launch the terminal.
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }

    packaging {
        jniLibs {
            // The proxmark3 client is executed, not dlopen'd. Android only
            // allows exec() from the extracted native library directory, so the
            // modern in-APK packaging has to be turned off for it.
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // The native client and its resources are not Dart/Kotlin code, so
            // R8 cannot shrink them anyway. Keeping both off avoids the
            // shrink-without-minify config error and keeps the client intact.
            isMinifyEnabled = false
            isShrinkResources = false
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
