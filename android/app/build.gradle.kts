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
        // Release builds take the version from the tag (-PmaatuVersion=0.7.0). versionCode must only grow: 0.7.0 is 700.
        val version = (findProperty("maatuVersion") as String?) ?: "0.7.0"
        versionName = version
        versionCode = version.substringBefore("-").split(".").map { it.toInt() }.let { (major, minor, patch) -> major * 10000 + minor * 100 + patch }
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
