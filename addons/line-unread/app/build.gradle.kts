import java.util.Properties

plugins {
    id("com.android.application")
}

// The main app's upload key: the two apps must share a signature to talk to
// each other (signature-level permission), in release as in debug.
val keystorePropertiesFile = rootProject.file("../../android/key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
val keystoreProperties = Properties()
if (hasReleaseKeystore) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun requiredKeystoreProperty(key: String): String =
    keystoreProperties.getProperty(key)
        ?: error("$key is missing in ${keystorePropertiesFile.path}")

android {
    namespace = "com.iq3run.session_timer.addon.line"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.iq3run.session_timer.addon.line"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
    }

    signingConfigs {
        // The public debug key shared with the main app (keystore/README.md), so
        // the signature-level permission between the two is satisfied in debug
        // builds. Debug build type only.
        create("shareddebug") {
            storeFile = rootProject.file("../../keystore/shared-debug.keystore")
            storePassword = "android"
            keyAlias = "shareddebug"
            keyPassword = "android"
        }
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = requiredKeystoreProperty("keyAlias")
                keyPassword = requiredKeystoreProperty("keyPassword")
                // A relative storeFile is relative to the main app's module.
                storeFile = rootProject.file("../../android/app")
                    .resolve(requiredKeystoreProperty("storeFile"))
                storePassword = requiredKeystoreProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("shareddebug")
        }
        release {
            // Left unsigned without the key: an APK signed with any other key
            // could not connect to the released main app.
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}
