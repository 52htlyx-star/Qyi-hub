plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.qyi.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.qyi.app"
        minSdk = 24
        targetSdk = 34
        versionCode = 7
        versionName = "1.1.3"

        // 由主机脚本自动替换为你的 GitHub Pages 永久地址
        buildConfigField("String", "HUB_BASE_URL", "\"https://52htlyx-star.github.io/Qyi-hub\"")
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        create("release") {
            storeFile = file("qyi-release.jks")
            storePassword = System.getenv("QYI_STORE_PASS") ?: "qyi-untitled-2026"
            keyAlias = System.getenv("QYI_KEY_ALIAS") ?: "qyi"
            keyPassword = System.getenv("QYI_KEY_PASS") ?: "qyi-untitled-2026"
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
    implementation("androidx.work:work-runtime-ktx:2.9.0")
}
