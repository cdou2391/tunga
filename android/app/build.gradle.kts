import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signing key is kept outside the repository. Without it, a release
// build fails rather than falling back to the debug key, because users can't
// upgrade from a debug-signed build to a properly signed one.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasReleaseKey = keyProperties.getProperty("storeFile") != null

gradle.taskGraph.whenReady {
    val buildsRelease = allTasks.any {
        it.project == project && (it.name == "assembleRelease" || it.name == "bundleRelease")
    }
    if (buildsRelease && !hasReleaseKey) {
        throw GradleException("Release signing key not found. See 'Signing key' in README.md.")
    }
}

// A test build of a branch installs as its own app beside tunga, with its own
// data: -PtestApp=budget makes tech.corecrest.tunga.budget, named
// "tunga-budget". It isn't a Shorebird release, so it gets no patches.
val testApp = (findProperty("testApp") as String?)
    ?.also {
        if (!it.matches(Regex("[a-z][a-z0-9]*"))) {
            throw GradleException("testApp must be lowercase letters and digits.")
        }
    }

android {
    namespace = "tech.corecrest.tunga"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "tech.corecrest.tunga"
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
        manifestPlaceholders["appLabel"] = "tunga"
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            // Lets a development build sit beside an installed release.
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "tunga-debug"
        }
        release {
            if (hasReleaseKey) {
                signingConfig = signingConfigs.getByName("release")
            }
            if (testApp != null) {
                applicationIdSuffix = ".$testApp"
                manifestPlaceholders["appLabel"] = "tunga-$testApp"
            }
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
    // QR scanning on the phone, with no network or Play services.
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    testImplementation("junit:junit:4.13.2")
}
