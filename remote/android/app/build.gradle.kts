plugins {
    id("com.android.application")
}

// The web app (remote/web) is bundled into the APK, so the code that holds the pairing token always comes from
// the app itself — never from whatever answers on the network at the paired address.
abstract class CopyWebApp : DefaultTask() {
    @get:InputDirectory
    abstract val webDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun copy() {
        val out = outputDir.get().asFile.resolve("app")
        out.deleteRecursively()
        out.mkdirs()
        for (name in listOf("index.html", "app.js", "sign.js", "style.css", "icon.svg", "icon-192.png")) {
            webDir.get().asFile.resolve(name).copyTo(out.resolve(name), overwrite = true)
        }
    }
}

val copyWebApp = tasks.register<CopyWebApp>("copyWebApp") {
    webDir.set(layout.projectDirectory.dir("../../web"))
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(copyWebApp, CopyWebApp::outputDir)
    }
}

// Release signing comes from the environment (GitHub Actions secrets); without it the release build
// falls back to the debug key so that a fork can still produce an installable APK.
val keystorePath: String? = System.getenv("ANDROID_KEYSTORE_PATH")

android {
    namespace = "com.vobank.autopilotremote"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.vobank.autopilotremote"
        minSdk = 24
        targetSdk = 35
        versionCode = (System.getenv("APP_VERSION_CODE") ?: "1").toInt()
        versionName = System.getenv("APP_VERSION_NAME") ?: "0.1.0"
    }

    signingConfigs {
        if (keystorePath != null) {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = if (keystorePath != null) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint {
        abortOnError = true
        warningsAsErrors = false
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}
