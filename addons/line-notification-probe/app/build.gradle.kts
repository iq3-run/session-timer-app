plugins {
    id("com.android.application")
}

android {
    namespace = "com.iq3run.session_timer.addon.probe"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.iq3run.session_timer.addon.probe"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
