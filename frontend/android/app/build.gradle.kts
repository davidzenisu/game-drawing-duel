import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The key the test APKs are signed with, set by the "Android test APK" workflow: always the same,
// so a new APK installs over an older one. Without it, this machine's debug key signs them.
val testKeystore: String? = System.getenv("ANDROID_TEST_KEYSTORE")?.takeIf { it.isNotEmpty() }

// The key the bundles for Google Play are signed with, set by the "Android release" workflow. Google
// signs what players install with its own key.
val uploadKeystore: String? = System.getenv("ANDROID_UPLOAD_KEYSTORE")?.takeIf { it.isNotEmpty() }

// The Auth0 domain the app is built with (--dart-define=AUTH0_DOMAIN=...): the login returns to a
// link on it. The mockup has no sign-in, but auth0_flutter doesn't build without a domain.
val auth0Domain: String = (findProperty("dart-defines") as String?).orEmpty()
    .split(",")
    .map { String(Base64.getDecoder().decode(it)) }
    .firstOrNull { it.startsWith("AUTH0_DOMAIN=") }
    ?.substringAfter("=")
    ?.takeIf { it.isNotEmpty() }
    ?: "auth0.invalid"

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
        manifestPlaceholders["auth0Domain"] = auth0Domain
        // The app's own scheme, as in Auth0AndroidAuthClient: phones don't have to verify it first,
        // as they do for https links, which can fail.
        manifestPlaceholders["auth0Scheme"] = "com.luvdav.drawing"
    }

    signingConfigs {
        for ((alias, keystore) in mapOf("test" to testKeystore, "upload" to uploadKeystore)) {
            if (keystore != null) {
                create(alias) {
                    storeFile = file(keystore)
                    // Not a secret: the Key Vault the keystore is kept in is what protects it.
                    storePassword = "android"
                    keyAlias = alias
                    keyPassword = "android"
                }
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                signingConfigs.getByName(
                    when {
                        uploadKeystore != null -> "upload"
                        testKeystore != null -> "test"
                        else -> "debug"
                    },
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
