plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin") // Flutter Gradle Plugin must be applied after Android and Kotlin plugins.
}

android {
    namespace = "com.example.ultralytics_yolo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.example.ultralytics_yolo" // Specify your own unique Application ID
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Add this aaptOptions block to prevent TFLite models from being compressed
    aaptOptions {
        noCompress += "tflite"
        noCompress += "lite"
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug") // Add your own signing config for release build
        }
    }
}

flutter {
    source = "../.."
}
