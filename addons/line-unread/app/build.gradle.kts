plugins {
    id("com.android.application")
}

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
    }

    buildTypes {
        debug {
            signingConfig = signingConfigs.getByName("shareddebug")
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
