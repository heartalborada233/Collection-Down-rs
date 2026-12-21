import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val requested = providers.gradleProperty("target-platform").orNull?.split(",").orEmpty()
val abis = mapOf("android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
    .filterKeys { requested.isEmpty() || requested.contains(it) }.values

require(abis.isNotEmpty()) { "Collection Down supports Android arm64 and x64." }
val keyFile = rootProject.file("key.properties")
val signing = Properties().apply {
    if (keyFile.isFile) keyFile.inputStream().use { load(it) }
}

android {
    namespace = "com.heartalborada.collection_down"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.3.13750724"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Do not bundle a partial ABI from a player plugin without its Flutter
    // engine and Rust library. Android must not select that ABI at install time.
    packaging {
        jniLibs.excludes += (listOf("armeabi-v7a","arm64-v8a","x86","x86_64") - abis.toSet())
            .map { "lib/$it/*.so" }
    }
    defaultConfig {
        applicationId = "com.heartalborada.collection_down"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile.isFile) create("distribution") {
            keyAlias = signing.getProperty("keyAlias")
            keyPassword = signing.getProperty("keyPassword")
            storeFile = rootProject.file(requireNotNull(signing.getProperty("storeFile")))
            storePassword = signing.getProperty("storePassword")
        }
    }
    buildTypes {
        release {
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Without a private keystore the local test APK uses the SDK debug key.
            signingConfig = signingConfigs.getByName(if (keyFile.isFile) "distribution" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// Keep generated libraries per build type. Build only the ABIs Flutter requested.
val rustDir = rootProject.file("../rust")
val rustWorkspace = rustDir.parentFile.parentFile
val androidSdk = Properties().apply {
    rootProject.file("local.properties").inputStream().use { load(it) }
}.getProperty("sdk.dir")
listOf("debug", "profile", "release").forEach { variant ->
    val suffix = variant.replaceFirstChar { it.uppercase() }
    val output = layout.buildDirectory.dir("rust/$variant/${abis.joinToString("-")}")
    android.sourceSets.maybeCreate(variant).jniLibs.srcDir(output.get().asFile)
    val rustTask = tasks.register<Exec>("buildRust$suffix") {
        workingDir(rustDir)
        inputs.files(fileTree(rustDir) { include("src/**/*.rs", "build.rs", "Cargo.toml") },
            fileTree(rustWorkspace.resolve("crates/core")) { include("src/**/*.rs", "Cargo.toml") },
            rustWorkspace.resolve("app/pubspec.yaml"), rustWorkspace.resolve("Cargo.toml"), rustWorkspace.resolve("Cargo.lock"))
        outputs.dir(output)
        val ndk = "$androidSdk/ndk/${android.ndkVersion}"
        environment("ANDROID_NDK_HOME", ndk)
        environment("ANDROID_NDK_ROOT", ndk)
        environment("ANDROID_NDK", ndk)
        val cmake = file("$androidSdk/cmake/3.22.1/bin")
        if (cmake.isDirectory) {
            environment("PATH", cmake.absolutePath + File.pathSeparator + System.getenv("PATH"))
        }
        val args = mutableListOf("cargo","ndk","--platform","29","-o",output.get().asFile.absolutePath)
        for (abi in abis) { args.addAll(listOf("-t",abi)) }
        args.addAll(listOf("build","--locked"))
        if (variant != "debug") args.add("--release")
        commandLine(args)
    }
    tasks.matching { it.name == "pre${suffix}Build" }.configureEach { dependsOn(rustTask) }
}

flutter {
    source = "../.."
}
