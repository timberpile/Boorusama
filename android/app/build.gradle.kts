import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localPropertiesFile.inputStream().use { localProperties.load(it) }
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

val requiredSigningProperties = listOf(
    "storeFile",
    "storePassword",
    "keyAlias",
    "keyPassword",
)
val missingSigningProperties = requiredSigningProperties.filter {
    keystoreProperties.getProperty(it).isNullOrBlank()
}
val configuredKeystoreFile = keystoreProperties.getProperty("storeFile")?.let(::file)
val hasValidKeystore = keystorePropertiesFile.exists() &&
    missingSigningProperties.isEmpty() &&
    configuredKeystoreFile?.isFile == true
fun invalidSigningReason(): String {
    val reason = when {
        !keystorePropertiesFile.exists() -> "android/key.properties is missing"
        missingSigningProperties.isNotEmpty() ->
            "missing properties: ${missingSigningProperties.joinToString()}"
        else -> "configured storeFile does not exist"
    }
    return reason
}
val splitPerAbi = project.findProperty("split-per-abi") == "true"
val appCompileSdk = providers.gradleProperty("boorusama.android.compileSdk").get().toInt()
val appTargetSdk = providers.gradleProperty("boorusama.android.targetSdk").get().toInt()
val appMinSdk = providers.gradleProperty("boorusama.android.minSdk").get().toInt()
val androidBuildToolsVersion = providers.gradleProperty("boorusama.android.buildTools").get()
val ndkVersionName = providers.gradleProperty("boorusama.android.ndk").get()

// Flutter passes base64-encoded dart-defines as a Gradle property. The GitHub
// APK can request user-approved installation, but Play builds must never carry
// REQUEST_INSTALL_PACKAGES in their merged manifest.
val releaseDartDefines = (project.findProperty("dart-defines") as? String)
    ?.split(",")
    ?.mapNotNull { encoded ->
        runCatching {
            String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
        }.getOrNull()
    }
    ?: emptyList()
val canRequestGithubInstall = "RELEASE_CHANNEL=github" in releaseDartDefines

android {
    namespace = "com.timberpile.boorusama"
    compileSdk = appCompileSdk
    buildToolsVersion = androidBuildToolsVersion
    ndkVersion = ndkVersionName

    buildFeatures {
        resValues = true
        buildConfig = true
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.timberpile.boorusama"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        minSdk = appMinSdk
        targetSdk = appTargetSdk
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        // Reuse an already requested permission for Play and development builds.
        manifestPlaceholders["updateInstallPermission"] = "android.permission.INTERNET"
    }

    signingConfigs {
        create("release") {
            if (hasValidKeystore) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = configuredKeystoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }
   
    buildTypes {
        release {
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
                if (!splitPerAbi) {
                    abiFilters.addAll(listOf("armeabi-v7a", "arm64-v8a", "x86_64"))
                }
            }
        }
    }

    flavorDimensions.add("boorusama")

    productFlavors {
        // A build type overrides flavor signing. Keep release signing here so
        // preview always uses the local debug key, even with a release key.
        create("preview") {
            dimension = "boorusama"
            resValue("string", "app_name", "Boorusama Timber Preview")
            applicationIdSuffix = ".preview"
            versionNameSuffix = "-preview"
            signingConfig = signingConfigs.getByName("debug")
        }

        create("dev") {
            signingConfig = signingConfigs.getByName("release")
            dimension = "boorusama"
            resValue("string", "app_name", "Boorusama Timber Dev")
            applicationIdSuffix = ".dev"
            versionNameSuffix = "-dev"
        }

        create("prod") {
            signingConfig = signingConfigs.getByName("release")
            dimension = "boorusama"
            resValue("string", "app_name", "Boorusama Timber")
            if (canRequestGithubInstall) {
                manifestPlaceholders["updateInstallPermission"] =
                    "android.permission.REQUEST_INSTALL_PACKAGES"
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.work:work-runtime-ktx:2.11.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}

gradle.taskGraph.whenReady {
    val protectedReleaseTaskSelected = allTasks.any {
        it.project == project &&
            it.name.contains("release", ignoreCase = true) &&
            !it.name.contains("PreviewRelease")
    }
    if (protectedReleaseTaskSelected && !hasValidKeystore) {
        throw GradleException(
            "Release signing configuration is invalid: ${invalidSigningReason()}",
        )
    }
}
