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

    // Release signing comes from the environment (the release workflow's secrets), never from a file in the repo.
    // Without MAATU_KEYSTORE the release workflow publishes the debug build instead.
    signingConfigs {
        System.getenv("MAATU_KEYSTORE")?.let { path ->
            create("release") {
                storeFile = file(path)
                storePassword = System.getenv("MAATU_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("MAATU_KEY_ALIAS")
                keyPassword = System.getenv("MAATU_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

dependencies {
    // Material 3 components and theming: the only dependency. Brings AndroidX core and AppCompat with it.
    implementation("com.google.android.material:material:1.12.0")
}
