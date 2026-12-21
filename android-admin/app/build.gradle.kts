plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.qyi.admin"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.qyi.admin"
        minSdk = 24
        targetSdk = 34
        versionCode = 2
        versionName = "1.0.0_こいし"
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("QYI_ADMIN_STORE_FILE")?.trim().orEmpty()
            if (ksPath.isNotEmpty()) {
                storeFile = file(ksPath)
            }
            storePassword = System.getenv("QYI_ADMIN_STORE_PASS") ?: ""
            keyAlias = System.getenv("QYI_ADMIN_KEY_ALIAS") ?: ""
            keyPassword = System.getenv("QYI_ADMIN_KEY_PASS") ?: ""
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
}
