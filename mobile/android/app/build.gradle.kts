import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.moebiosenergy.moebios_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.moebiosenergy.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        manifestPlaceholders["appAuthRedirectScheme"] = "com.moebiosenergy.mobile"
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // The Android download is ARM64 only (arm64-v8a). The Flutter Gradle
        // plugin fills these filters with armeabi-v7a, arm64-v8a and x86_64, and
        // a filter set on a build type only adds to this list, so plugin
        // libraries of the other ABIs stayed in the package. When the build is
        // asked for ARM64 alone (`--target-platform android-arm64`, as both
        // workflows do), keep only that ABI. Any other build (an emulator, a
        // plain `flutter run`) keeps the plugin's default list.
        if (project.findProperty("target-platform")?.toString() == "android-arm64") {
            ndk {
                abiFilters.clear()
                abiFilters.add("arm64-v8a")
            }
        }
    }

    val releaseKeyPropertiesFile = rootProject.file("key.properties")
    val releaseKeyProperties = Properties()
    if (releaseKeyPropertiesFile.exists()) {
        releaseKeyProperties.load(releaseKeyPropertiesFile.inputStream())
    }

    signingConfigs {
        create("release") {
            if (releaseKeyPropertiesFile.exists()) {
                storeFile = rootProject.file(releaseKeyProperties.getProperty("storeFile"))
                storePassword = releaseKeyProperties.getProperty("storePassword")
                keyAlias = releaseKeyProperties.getProperty("keyAlias")
                keyPassword = releaseKeyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (releaseKeyPropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                null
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
