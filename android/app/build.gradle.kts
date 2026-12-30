import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Codemagic supplies the upload key at build time. Local builds use key.properties.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    val ciStore = System.getenv("CM_KEYSTORE_PATH")
    if (!ciStore.isNullOrBlank()) {
        setProperty("storeFile", ciStore)
        setProperty("storeType", "PKCS12")
        setProperty("storePassword", System.getenv("CM_KEYSTORE_PASSWORD").orEmpty())
        setProperty("keyAlias", System.getenv("CM_KEY_ALIAS").orEmpty())
        setProperty("keyPassword", System.getenv("CM_KEY_PASSWORD").orEmpty())
    } else if (keystorePropertiesFile.isFile) {
        keystorePropertiesFile.inputStream().use { load(it) }
    }
}
val uploadStore = keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { file(it) }
val uploadAlias = keystoreProperties.getProperty("keyAlias")
val signingIssue = when {
    keystoreProperties.isEmpty() -> "Configure Codemagic signing or android/key.properties for release builds."
    uploadStore?.isFile != true -> "Release signing requires an existing upload keystore."
    uploadStore.name.equals("debug.keystore", ignoreCase = true) ||
        uploadAlias.equals("androiddebugkey", ignoreCase = true) -> "Debug keys cannot sign a release."
    uploadAlias.isNullOrBlank() || keystoreProperties.getProperty("storePassword").isNullOrBlank() ||
        keystoreProperties.getProperty("keyPassword").isNullOrBlank() -> "Incomplete release signing credentials."
    else -> null
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    if (signingIssue != null) {
        doFirst { throw GradleException(signingIssue) }
    }
}

android {
    namespace = "com.biltora.biltora_client"
    // flutter_local_notifications needs API 37 to compile against.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.biltora.client"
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
            keyAlias = uploadAlias
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = uploadStore
            keystoreProperties.getProperty("storeType")?.let { storeType = it }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    // Required by flutter_local_notifications.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
