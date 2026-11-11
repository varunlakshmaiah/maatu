plugins {
    id("com.android.application")
}

android {
    namespace = "app.maatu"
    compileSdk = 36

    defaultConfig {
        applicationId = "app.maatu"
        minSdk = 29
        targetSdk = 36
        versionCode = 2
        versionName = "0.4.0"
    }
}

dependencies {
    // Material 3 components and theming: the only dependency. Brings AndroidX core and AppCompat with it.
    implementation("com.google.android.material:material:1.12.0")
}
