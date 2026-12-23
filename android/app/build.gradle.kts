import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The Play Store upload key. Its passwords live in android/key.properties,
// which is NEVER committed (see .gitignore). A RELEASE build without a
// filled-in key.properties stops with a clear message: it never quietly
// uses the debug key. Debug and profile builds don't need it.
val keyProperties = Properties()
val keyPropertiesFile = rootProject.file("key.properties")
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}
val signingProblem: String? = when {
    !keyPropertiesFile.exists() ->
        "android/key.properties is missing. Create it (see key.properties.example) to build a release."
    keyProperties.getProperty("storePassword").isNullOrBlank() ||
        keyProperties.getProperty("storePassword") == "PUT_PASSWORD_HERE" ||
        keyProperties.getProperty("keyPassword").isNullOrBlank() ||
        keyProperties.getProperty("keyPassword") == "PUT_PASSWORD_HERE" ->
        "Type your key password into android/key.properties (storePassword and keyPassword) to build a release."
    !file(keyProperties.getProperty("storeFile") ?: "").exists() ->
        "The upload key file in android/key.properties (storeFile) was not found."
    else -> null
}
gradle.taskGraph.whenReady {
    val wantsRelease = allTasks.any { it.name.contains("Release") }
    if (wantsRelease && signingProblem != null) {
        throw GradleException("Release signing: $signingProblem")
    }
}

// End-to-end tests (UDHAAR_E2E=1) build a SEPARATE app with its own
// storage. The test app is removed after a test, and that must never
// touch the real app or its khata on the same phone.
val e2e = System.getenv("UDHAAR_E2E") == "1"
if (e2e) {
    // google-services.json only knows the real app. The tests don't need
    // it: they talk to the local Firebase emulators.
    tasks.configureEach {
        if (name.startsWith("process") && name.endsWith("GoogleServices")) enabled = false
    }
}

android {
    namespace = "com.hashim.udhaar_khata"
    // 37: needed by flutter_local_notifications and androidx.core 1.19.
    // (This is only what the code is built against; it does not change
    // which phones can install the app.)
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Needed by flutter_local_notifications (planned reminders on
        // older Android versions).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.hashim.udhaar_khata"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (e2e) applicationIdSuffix = ".e2e"
    }

    signingConfigs {
        create("release") {
            if (signingProblem == null) {
                keyAlias = keyProperties.getProperty("keyAlias")
                // A PKCS12 key file has ONE password, for the file and the key.
                keyPassword = keyProperties.getProperty("storePassword")
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            // (The id for end-to-end tests is set in defaultConfig.)
        }
        release {
            // Only ever the upload key (never the debug key).
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Goes with isCoreLibraryDesugaringEnabled above.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
