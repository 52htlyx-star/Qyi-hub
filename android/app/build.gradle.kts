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
        versionCode = 12
        versionName = "1.1.5-alpha-マリサ"

        // 永久独立官网地址（Cloudflare HTTPS 全程加密）
        buildConfigField("String", "HUB_BASE_URL", "\"https://untitledcompany.studio\"")
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("QYI_STORE_FILE")?.trim().orEmpty()
            if (ksPath.isNotEmpty()) {
                storeFile = file(ksPath)
            }
            storePassword = System.getenv("QYI_STORE_PASS") ?: ""
            keyAlias = System.getenv("QYI_KEY_ALIAS") ?: ""
            keyPassword = System.getenv("QYI_KEY_PASS") ?: ""
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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
