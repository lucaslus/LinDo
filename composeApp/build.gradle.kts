import org.jetbrains.kotlin.gradle.ExperimentalKotlinGradlePluginApi
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlinMultiplatform)
    alias(libs.plugins.androidApplication)
    alias(libs.plugins.kotlinSerialization)
    alias(libs.plugins.composeMultiplatform)
    alias(libs.plugins.composeCompiler)
}

kotlin {
    androidTarget {
        @OptIn(ExperimentalKotlinGradlePluginApi::class)
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_17)
        }
    }

    jvm("desktop") {
        @OptIn(ExperimentalKotlinGradlePluginApi::class)
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_17)
        }
    }

    sourceSets {
        val desktopMain by getting
        val desktopTest by getting

        commonMain.dependencies {
            implementation(compose.runtime)
            implementation(compose.foundation)
            implementation(compose.material3)
            implementation(compose.ui)
            implementation(compose.components.resources)

            implementation(libs.kotlinx.coroutines.core)
            implementation(libs.kotlinx.serialization.json)

            implementation(libs.ktor.client.core)
            implementation(libs.ktor.client.okhttp)
            implementation(libs.ktor.client.content.negotiation)
            implementation(libs.ktor.serialization.kotlinx.json)

            implementation(libs.coil.compose)
            implementation(libs.coil.network.ktor3)
            implementation(libs.coil.svg)
            implementation(libs.jsoup)
            implementation(libs.commonmark)
            implementation(libs.commonmark.tables)
            implementation(libs.commonmark.strikethrough)
            implementation(libs.zxing.core)
        }

        commonTest.dependencies {
            implementation(libs.ktor.client.mock)
            implementation(kotlin("test"))
            implementation(libs.kotlinx.coroutines.test)
        }

        androidMain.dependencies {
            implementation(libs.androidx.activity.compose)
            implementation(libs.androidx.browser)
            implementation(libs.androidx.webkit)
            implementation(libs.kotlinx.coroutines.android)
            implementation(libs.coil.gif)
        }

        // Headless JVM UI test harness for shared Android Compose UI (`:composeApp:desktopTest`).
        // The production Desktop product is 100% `desktop-tauri` (legacy Compose Desktop app retired).
        desktopMain.dependencies {
            implementation(compose.desktop.currentOs)
            implementation(libs.kotlinx.coroutines.swing)
        }

        desktopTest.dependencies {
            @OptIn(org.jetbrains.compose.ExperimentalComposeLibrary::class)
            implementation(compose.uiTest)
        }

        val androidInstrumentedTest by getting {
            dependencies {
                @OptIn(org.jetbrains.compose.ExperimentalComposeLibrary::class)
                implementation(compose.uiTest)
                implementation("androidx.compose.ui:ui-test-junit4-android:1.9.4")
                implementation("androidx.test:runner:1.6.2")
                implementation("androidx.test:core-ktx:1.6.1")
                implementation("androidx.test.ext:junit:1.2.1")
                implementation(kotlin("test"))
            }
        }
    }
}

android {
    sourceSets.getByName("test").resources.srcDir("src/commonTest/resources")
    namespace = "do_.linux.lindo"
    compileSdk = 36
    compileSdkMinor = 0

    defaultConfig {
        val previewSuffix = providers.gradleProperty("lindoAppIdSuffix").orNull?.trim().orEmpty()
        val previewLabel = providers.gradleProperty("lindoAppLabel").orNull?.trim().takeUnless { it.isNullOrEmpty() } ?: "Lindo"
        val overrideCode = providers.gradleProperty("lindoVersionCode").orNull?.trim()?.toIntOrNull()
        val overrideName = providers.gradleProperty("lindoVersionName").orNull?.trim().takeUnless { it.isNullOrEmpty() }
        applicationId = "do_.linux.lindo"
        if (previewSuffix.isNotEmpty()) {
            applicationIdSuffix = previewSuffix
        }
        manifestPlaceholders["appLabel"] = previewLabel
        minSdk = 24
        targetSdk = 36
        versionCode = 232
        versionName = "1.1.77-beta.1"
        overrideCode?.let { versionCode = it }
        overrideName?.let { versionName = it }
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        getByName("debug") {
            val explicitKeystore = System.getenv("LINDO_KEYSTORE_PATH")
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
                ?.let(::File)
                ?: File(System.getProperty("user.home"), ".android/debug.keystore").takeIf { it.isFile }
            if (explicitKeystore != null && explicitKeystore.isFile) {
                storeFile = explicitKeystore
                storePassword = "android"
                keyAlias = "androiddebugkey"
                keyPassword = "android"
            }
            // Explicitly emit V1 (JAR META-INF/*.SF+.RSA) + V2 + V3 signatures so ColorOS / realme UI
            // installers that reject V2-only APKs install cleanly while preserving in-place upgrade
            // compatibility with existing installations using the same signing certificate.
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }

    buildTypes {
        getByName("debug") {
            // Keep x86_64 strictly on Debug builds for local emulators; AGP unions defaultConfig
            // abiFilters with buildType abiFilters, so placing x86_64 in defaultConfig would leak
            // ~8.7 MiB of unused x86_64 .so files into arm64 Release APKs.
            ndk {
                abiFilters += listOf("arm64-v8a", "x86_64")
            }
        }
        getByName("release") {
            isMinifyEnabled = false
            // 复用 debug 签名以便直接覆盖升级现有安装，同时获得 Release 模式下的 ART AOT 编译与 Compose 高帧率跳过优化（消除 Debug 模式 3~5 倍的列表重组开销）
            signingConfig = signingConfigs.getByName("debug")
            ndk {
                abiFilters += "arm64-v8a"
            }
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    coreLibraryDesugaring(libs.android.desugar)
    debugImplementation("androidx.compose.ui:ui-test-manifest:1.9.4")
}

// Build host crates/lindo-core shared library automatically before JVM unit/desktop tests
// so NativeLindoCoreBridge is ALWAYS loaded with zero Kotlin fallback drift.
val buildHostLindoCore by tasks.registering(Exec::class) {
    val hostOs = org.gradle.internal.os.OperatingSystem.current()
    val isWindows = hostOs.isWindows
    val cargoName = if (isWindows) "cargo.exe" else "cargo"
    val homeCargo = File(System.getProperty("user.home"), ".cargo/bin/$cargoName")
    val cargoBin = listOf(homeCargo, File("/opt/homebrew/bin/$cargoName"), File("/usr/local/bin/$cargoName"))
        .firstOrNull { it.canExecute() }?.absolutePath ?: cargoName
    val hostLibName = when {
        hostOs.isMacOsX -> "liblindo_core.dylib"
        isWindows -> "lindo_core.dll"
        else -> "liblindo_core.so"
    }
    val cargoManifest = rootProject.file("crates/lindo-core/Cargo.toml")
    val hostLibOut = rootProject.file("crates/lindo-core/target/debug/$hostLibName")
    inputs.dir(rootProject.file("crates/lindo-core/src"))
    inputs.file(rootProject.file("crates/lindo-core/build.rs"))
    inputs.dir(rootProject.file("crates/lindo-core/native"))
    inputs.file(rootProject.file("composeApp/src/androidMain/assets/visible-forum-page.js"))
    inputs.file(rootProject.file("composeApp/src/androidMain/assets/visible-login-session.js"))
    inputs.file(rootProject.file("desktop-tauri/src-tauri/native/macos_webkit_bridge.m"))
    inputs.file(cargoManifest)
    inputs.dir(rootProject.file("native-ech/src"))
    inputs.file(rootProject.file("native-ech/Cargo.toml"))
    val cargoLock = rootProject.file("crates/lindo-core/Cargo.lock")
    if (cargoLock.isFile) {
        inputs.file(cargoLock)
    }
    outputs.file(hostLibOut)
    workingDir = rootProject.projectDir
    val currentPath = System.getenv("PATH").orEmpty()
    val extraBin = File(System.getProperty("user.home"), ".cargo/bin").absolutePath
    if (currentPath.isNotEmpty() && !currentPath.contains(extraBin)) {
        environment("PATH", "$extraBin${File.pathSeparator}$currentPath")
    }
    val cargoTargetDir = rootProject.file("crates/lindo-core/target")
    commandLine(
        cargoBin,
        "build",
        "--manifest-path",
        cargoManifest.absolutePath,
        "--target-dir",
        cargoTargetDir.absolutePath,
        "--locked",
        "--lib"
    )
}

tasks.matching { it.name == "testDebugUnitTest" || it.name == "desktopTest" }.configureEach {
    dependsOn(buildHostLindoCore)
}

fun registerAndroidJniLibsPreflight(taskName: String, requiredAbis: List<String>) =
    tasks.register(taskName) {
        val jniRoot = project.file("src/androidMain/jniLibs")
        val requiredSymbols = listOf(
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCallSync",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeStartCore",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeInvokeCore",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCancelCore",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeRegisterWebViewExecutor",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeSetForeground",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyUiActivity",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeNotifyNetworkChanged",
            "Java_do_1_linux_lindo_core_NativeLindoCoreBridge_nativeCompleteWebViewCommand",
            "missing discourse_call op"
        )
        val injectedAbis = project.findProperty("android.injected.build.abi")
            ?.toString()
            ?.split(",")
            ?.map { it.trim() }
            ?.filter { it.isNotEmpty() }
            .orEmpty()
        doLast {
            val abisToCheck = if (taskName == "verifyAndroidDebugJniLibs" && injectedAbis.isNotEmpty()) {
                requiredAbis.filter { it in injectedAbis }.ifEmpty { requiredAbis }
            } else {
                requiredAbis
            }
            for (abi in abisToCheck) {
                val soFile = File(jniRoot, "$abi/liblindo_ech.so")
                if (!soFile.isFile || soFile.length() < 1_000_000L) {
                    throw GradleException(
                        "Missing or truncated Android native library ${soFile.path}. " +
                            "Run `./scripts/build_android_ech.sh` before building Android APK."
                    )
                }
                val bytes = soFile.readBytes()
                for (symName in requiredSymbols) {
                    val needle = symName.encodeToByteArray()
                    var found = false
                    val limit = bytes.size - needle.size
                    var i = 0
                    while (i <= limit) {
                        if (bytes[i] == needle[0]) {
                            var match = true
                            var j = 1
                            while (j < needle.size) {
                                if (bytes[i + j] != needle[j]) {
                                    match = false
                                    break
                                }
                                j++
                            }
                            if (match) {
                                found = true
                                break
                            }
                        }
                        i++
                    }
                    if (!found) {
                        throw GradleException(
                            "Stale Android native library ${soFile.path} is missing required v1.1.77-beta.2 ABI symbol " +
                                "$symName. Rebuild with `./scripts/build_android_ech.sh`."
                        )
                    }
                }
            }
        }
    }

val verifyAndroidDebugJniLibs = registerAndroidJniLibsPreflight(
    "verifyAndroidDebugJniLibs",
    listOf("arm64-v8a", "x86_64")
)
val verifyAndroidReleaseJniLibs = registerAndroidJniLibsPreflight(
    "verifyAndroidReleaseJniLibs",
    listOf("arm64-v8a")
)

tasks.matching { it.name == "mergeDebugJniLibFolders" }.configureEach {
    dependsOn(verifyAndroidDebugJniLibs)
}
tasks.matching { it.name == "mergeReleaseJniLibFolders" }.configureEach {
    dependsOn(verifyAndroidReleaseJniLibs)
}
