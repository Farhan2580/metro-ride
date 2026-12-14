import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Metro service alert pushes come through Firebase. They need the project's
// google-services.json here (docs/service-alerts-how-to.md); without it the app
// builds and runs as before, with no pushes.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// The app's own signing key, named in android/key.properties. Both stay on
// the build computer, never in git: every update must be signed with the
// same key, or phones refuse it.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    // The code's own package name; riders never see it. The app's ID is below.
    namespace = "com.example.metro_sathi"
    // flutter_local_notifications (ride wake-up alert) needs at least 37.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications relies on Java 8+ library desugaring.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The app's ID on phones and in stores. Never change it once people
        // have installed the app: a new ID is a different app.
        applicationId = "com.dhakametroride.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // Without the key (a fresh copy of the code), the debug key, so it
            // still builds; only builds signed with the app's own key can
            // update the app on people's phones.
            signingConfig =
                if (keystorePropertiesFile.exists()) signingConfigs.getByName("release")
                else signingConfigs.getByName("debug")
        }
    }
}

// One APK for every phone: ARM, 32- and 64-bit. Build it with
// flutter build apk --release --target-platform android-arm,android-arm64
// Flutter's engine is then ARM only, so the release APK leaves out the x86
// parts some plugins bring (a phone that picked them would crash).
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        variant.packaging.jniLibs.excludes.addAll(listOf("lib/x86/**", "lib/x86_64/**"))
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // The same version geolocator brings in; for the "Turn on location?" dialog.
    implementation("com.google.android.gms:play-services-location:21.2.0")
}
