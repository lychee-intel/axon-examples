plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val axonAndroid = rootProject.file("../.dart_tool/axon-android")
val axonAbis = setOf("arm64-v8a", "x86_64")

android {
    namespace = "com.lychee.flutter_demo"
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
        applicationId = "com.lychee.flutter_demo"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets.getByName("main") {
        assets.srcDir(axonAndroid.resolve("assets"))
        java.srcDir(axonAndroid.resolve("java"))
        jniLibs.srcDir(axonAndroid.resolve("jniLibs"))
    }

    packaging.jniLibs.excludes.add("**/libaxon_dsp_ffi.so")

    buildTypes {
        configureEach {
            ndk.abiFilters.clear()
            ndk.abiFilters.addAll(axonAbis)
        }
        release {
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles("proguard-rules.pro")
        }
    }
}

tasks.named("preBuild") {
    doFirst {
        check(axonAbis.all { axonAndroid.resolve("jniLibs/$it/libaxon.so").isFile }
            && axonAndroid.resolve("java/com/nonpolynomial/btleplug/android/impl/Adapter.java").isFile) {
            "Prepare the Axon Android native libraries with pwsh ./build-android-native.ps1 in the Flutter example directory."
        }
    }
}

flutter {
    source = "../.."
}
