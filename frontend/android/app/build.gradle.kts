plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The key the test APKs are signed with, set by the "Android test APK" workflow: always the same,
// so a new APK installs over an older one. Without it, this machine's debug key signs them.
val testKeystore: String? = System.getenv("ANDROID_TEST_KEYSTORE")?.takeIf { it.isNotEmpty() }

android {
    namespace = "com.luvdav.drawing"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Part of the Auth0 callback URL; can't change once released on the Play Store.
        applicationId = "com.luvdav.drawing"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // auth0_flutter doesn't build without them. Not a real domain: only the mockup, which
        // has no sign-in, is built for Android so far (#686).
        manifestPlaceholders["auth0Domain"] = "auth0.invalid"
        manifestPlaceholders["auth0Scheme"] = "https"
    }

    signingConfigs {
        if (testKeystore != null) {
            create("test") {
                storeFile = file(testKeystore)
                storePassword = System.getenv("ANDROID_TEST_KEYSTORE_PASSWORD")
                keyAlias = "test"
                // The same as the keystore's: PKCS12 keystores have only one.
                keyPassword = System.getenv("ANDROID_TEST_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (testKeystore != null) "test" else "debug")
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
