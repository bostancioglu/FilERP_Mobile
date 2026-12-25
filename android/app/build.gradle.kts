import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val filerpReleaseKeystore = Properties().apply {
    val localProperties = rootProject.file("local.properties")
    if (localProperties.isFile) localProperties.inputStream().use { load(it) }
}.getProperty("filerp.releaseKeystore")?.takeIf { it.isNotBlank() }

android {
    namespace = "com.example.rotakod"
    compileSdk = 36                    // ← flutter.compileSdkVersion yerine sabit 34
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

defaultConfig {
    applicationId = "com.example.rotakod"
    minSdk = 26                      
    targetSdk = 34
    versionCode = flutter.versionCode
    versionName = flutter.versionName
}

    val debugSigning = signingConfigs.getByName("debug")
    val releaseSigning = filerpReleaseKeystore?.let { keystore ->
        signingConfigs.create("filerpRelease") {
            storeFile = rootProject.file(keystore)
            storePassword = debugSigning.storePassword
            keyAlias = debugSigning.keyAlias
            keyPassword = debugSigning.keyPassword
        }
    }

    buildTypes {
        release {
            signingConfig = releaseSigning ?: debugSigning
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.google.firebase:firebase-messaging:25.0.1")
    implementation("androidx.core:core-ktx:1.13.1")
}
