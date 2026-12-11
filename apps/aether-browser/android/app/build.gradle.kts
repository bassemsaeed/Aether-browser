plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.aether.aether_browser"
    compileSdk = 37
    compileSdkMinor = 2
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.aether.aether_browser"
        // GeckoView 145+ requires Android 8.0 (API 26) or higher.
        minSdk = 26
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Keep only English Android resource strings (strips ~80 unused AndroidX/library locales).
        resourceConfigurations += listOf("en")
    }

    buildFeatures {
        buildConfig = true
    }

    packaging {
        jniLibs {
            // Compress libxul.so & libflutter.so inside sideload APKs to keep split APKs ~70–85 MB
            // (cuts APK size by >60%). Pass -Paether.uncompressedJniLibs=true for Play Store AABs.
            useLegacyPackaging = (project.findProperty("aether.uncompressedJniLibs") as? String)?.toBoolean() != true
        }
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
                "META-INF/*.kotlin_module",
                "META-INF/*.version",
                "META-INF/androidx/**/LICENSE.txt",
                "kotlin/**/*.kotlin_builtins",
                "kotlin/*.kotlin_builtins",
                "DebugProbesKt.bin"
            )
        }
    }

    buildTypes {
        release {
            // Signing with debug keys so release split APKs can be sideloaded directly.
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("org.mozilla.geckoview:geckoview:162.0.20261204170453")
    implementation("androidx.lifecycle:lifecycle-process:2.11.0")
}

flutter {
    source = "../.."
}
