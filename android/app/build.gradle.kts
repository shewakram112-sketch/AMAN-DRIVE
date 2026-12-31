
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.aman_drive"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = providers.environmentVariable("AMAN_APPLICATION_ID").orElse("com.example.aman_drive").get()
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseSigningVariables = listOf(
        "AMAN_ANDROID_KEYSTORE",
        "AMAN_ANDROID_STORE_PASSWORD",
        "AMAN_ANDROID_KEY_ALIAS",
        "AMAN_ANDROID_KEY_PASSWORD"
    )

    val releaseSigningValues =
        releaseSigningVariables.associateWith { name ->
            providers.environmentVariable(name)
                .orNull
                ?.takeIf { it.isNotBlank() }
        }

    val releaseSigning =
        if (releaseSigningValues.values.any { it != null }) {

            val missing = releaseSigningVariables.filter {
                releaseSigningValues[it] == null
            }

            require(missing.isEmpty()) {
                "Set all Android release signing variables. Missing: ${missing.joinToString()}"
            }

            signingConfigs.create("release") {
                storeFile = file(
                    requireNotNull(
                        releaseSigningValues["AMAN_ANDROID_KEYSTORE"]
                    )
                )

                storePassword = requireNotNull(
                    releaseSigningValues["AMAN_ANDROID_STORE_PASSWORD"]
                )

                keyAlias = requireNotNull(
                    releaseSigningValues["AMAN_ANDROID_KEY_ALIAS"]
                )

                keyPassword = requireNotNull(
                    releaseSigningValues["AMAN_ANDROID_KEY_PASSWORD"]
                )
            }
        } else {
            null
        }

    buildTypes {
        debug {
            if (providers.environmentVariable("AMAN_USB").orNull == "true") {
                applicationIdSuffix = ".usb"
            } else if (providers.environmentVariable("AMAN_SIDE_BY_SIDE").orNull == "true") {
                applicationIdSuffix = ".trial"
            }
        }
        release {
            signingConfig = releaseSigning
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget =
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
