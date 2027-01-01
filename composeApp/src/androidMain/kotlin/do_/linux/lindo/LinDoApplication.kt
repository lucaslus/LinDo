package do_.linux.lindo

import android.app.ActivityManager
import android.app.Application
import android.app.ApplicationExitInfo
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import coil3.disk.directory
import do_.linux.lindo.core.diagnostics.DiagnosticCategory
import do_.linux.lindo.core.diagnostics.LinDoDiagnosticLogger
import java.time.Instant

/**
 * Stateful lifecycle coordinator bridging `Application.onCreate`, Coil's
 * `SingletonImageLoader.Factory.newImageLoader`, and `Application.onTrimMemory`.
 *
 * Guarantees that early/re-entrant `onTrimMemory` callbacks (such as `TRIM_MEMORY_BACKGROUND = 40`
 * firing before `MainActivity.onCreate` or while the `ImageLoader` builder is running) clear AST
 * caches without ever calling `SingletonImageLoader.get()` prematurely.
 */
internal class AndroidCoilLifecycleGate {
    @Volatile
    var imageLoaderCreated: Boolean = false
        private set

    fun markFactoryInstalled() {
        do_.linux.lindo.ui.components.lindoSingletonImageLoaderConfigured.set(true)
    }

    fun <T> createImageLoader(build: () -> T): T {
        markFactoryInstalled()
        return build().also {
            imageLoaderCreated = true
        }
    }

    fun onTrimMemory(
        level: Int,
        clearCoilMemoryCache: () -> Unit,
        clearAstCache: () -> Unit
    ): Boolean {
        @Suppress("DEPRECATION")
        val shouldTrimCaches = level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW &&
            level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN
        if (!shouldTrimCaches) return false
        if (imageLoaderCreated) {
            runCatching { clearCoilMemoryCache() }
        }
        runCatching { clearAstCache() }
        return true
    }
}

class LinDoApplication : Application(), coil3.SingletonImageLoader.Factory {
    @Volatile
    private var lastProcessExitSummary: String? = null

    private val coilLifecycleGate = AndroidCoilLifecycleGate()

    override fun newImageLoader(context: coil3.PlatformContext): coil3.ImageLoader =
        coilLifecycleGate.createImageLoader {
            coil3.ImageLoader.Builder(context)
                .memoryCache {
                    coil3.memory.MemoryCache.Builder()
                        .maxSizePercent(context, 0.22)
                        .build()
                }
                .diskCache {
                    coil3.disk.DiskCache.Builder()
                        .directory(java.io.File(cacheDir, "lindo_image_cache"))
                        .maxSizeBytes(128L * 1024L * 1024L)
                        .build()
                }
                .components {
                    add(coil3.network.ktor3.KtorNetworkFetcherFactory(httpClient = { do_.linux.lindo.core.network.LinuxDoRepository.imageHttpClient }))
                    add(coil3.svg.SvgDecoder.Factory())
                    if (Build.VERSION.SDK_INT >= 28) add(coil3.gif.AnimatedImageDecoder.Factory())
                    else add(coil3.gif.GifDecoder.Factory())
                }
                .build()
        }

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        LinDoDiagnosticLogger.configurePersistence(
            directory = java.io.File(filesDir, "logs"),
            platformInfo = "Android SDK ${Build.VERSION.SDK_INT} (${Build.MANUFACTURER} ${Build.MODEL})",
            loadAsync = true
        )
        LinDoDiagnosticLogger.installUncaughtExceptionHandler()
        LinDoDiagnosticLogger.info(
            DiagnosticCategory.SYSTEM,
            "Startup",
            "Android process started (pid=${android.os.Process.myPid()})"
        )
        LinDoDiagnosticLogger.recordBreadcrumb("Lifecycle", "process_start")
    }

    override fun onCreate() {
        super.onCreate()
        coilLifecycleGate.markFactoryInstalled()
        // MUST run before any Activity / WebView / CookieManager / WebSettings call initializes Chromium.
        BrowserEnvironmentReset.applyDataDirectorySuffixOnAppStart(this)
        runCatching {
            val pkgInfo = packageManager.getPackageInfo(packageName, 0)
            val installedCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode
            }
            LinDoDiagnosticLogger.bindInstalledVersion(pkgInfo.versionName, installedCode)
            LinDoDiagnosticLogger.info(DiagnosticCategory.SYSTEM, "Startup", "${LinDoDiagnosticLogger.APP_VERSION_DISPLAY} process=${LinDoDiagnosticLogger.processTag}")
        }
        recordPreviousProcessExitInfo()
        LinDoDiagnosticLogger.runtimeEnvironmentProvider = ::buildAndroidRuntimeEnvironmentLines
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        LinDoDiagnosticLogger.recordBreadcrumb("Memory", "trimLevel=$level")
        val trimmed = coilLifecycleGate.onTrimMemory(
            level = level,
            clearCoilMemoryCache = { coil3.SingletonImageLoader.get(this).memoryCache?.clear() },
            clearAstCache = { do_.linux.lindo.core.render.DiscourseAstParser.clearCache() }
        )
        if (trimmed) {
            LinDoDiagnosticLogger.warn(
                DiagnosticCategory.SYSTEM,
                "Memory",
                "Android onTrimMemory(level=$level) cleared memory caches · ${formatMemorySnapshot()}"
            )
        }
    }

    private fun recordPreviousProcessExitInfo() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        runCatching {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return
            val exits = am.getHistoricalProcessExitReasons(packageName, 0, 3)
            val latest = exits.firstOrNull() ?: return
            val reasonLabel = mapExitReasonName(latest.reason)
            val pssMb = latest.pss / 1024L
            val rssMb = latest.rss / 1024L
            val tsIso = runCatching { Instant.ofEpochMilli(latest.timestamp).toString() }
                .getOrDefault(latest.timestamp.toString())
            val desc = latest.description
                ?.replace('\n', ' ')
                ?.replace('\r', ' ')
                ?.trim()
                ?.take(220)
                .orEmpty()
            val summary = buildString {
                append("reason=").append(reasonLabel)
                append(" status=").append(latest.status)
                append(" imp=").append(latest.importance)
                append(" pss=").append(pssMb).append("MB")
                append(" rss=").append(rssMb).append("MB")
                append(" at=").append(tsIso)
                if (desc.isNotEmpty()) {
                    append(" desc=").append(desc)
                }
            }
            lastProcessExitSummary = summary
            val isAbnormal = latest.reason in setOf(
                ApplicationExitInfo.REASON_CRASH,
                ApplicationExitInfo.REASON_CRASH_NATIVE,
                ApplicationExitInfo.REASON_ANR,
                ApplicationExitInfo.REASON_LOW_MEMORY,
                ApplicationExitInfo.REASON_SIGNALED,
                ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE
            )
            if (isAbnormal) {
                LinDoDiagnosticLogger.warn(
                    DiagnosticCategory.CRASH,
                    "PrevExit",
                    "Previous process terminated abnormally ($summary)"
                )
            } else {
                LinDoDiagnosticLogger.recordBreadcrumb("PrevExit", "reason=$reasonLabel pss=${pssMb}MB")
            }
        }
    }

    private fun buildAndroidRuntimeEnvironmentLines(): List<String> = buildList {
        val webViewPkg = runCatching { androidx.webkit.WebViewCompat.getCurrentWebViewPackage(this@LinDoApplication) }.getOrNull()
        val cfg = resources.configuration
        val dm = resources.displayMetrics
        val nightMode = (cfg.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val abis = Build.SUPPORTED_ABIS.take(2).joinToString(",")
        val density = String.format(java.util.Locale.US, "%.2f", dm.density)
        val fontScale = String.format(java.util.Locale.US, "%.2f", cfg.fontScale)
        add(
            "AndroidEnv   : webView=${webViewPkg?.packageName ?: "unknown"}@${webViewPkg?.versionName ?: "?"}, " +
                "abi=$abis, screen=${cfg.screenWidthDp}x${cfg.screenHeightDp}dp(d=$density,fontScale=$fontScale), night=$nightMode"
        )
        MainActivity.activeInstance?.let { add("SessionCheck : ${it.browserSessionDiagnostic()}") }
        add("MemorySnap   : ${formatMemorySnapshot()}")
        lastProcessExitSummary?.let { add("PrevExit     : $it") }
    }

    private fun formatMemorySnapshot(): String {
        val rt = Runtime.getRuntime()
        val usedMb = (rt.totalMemory() - rt.freeMemory()) / (1024L * 1024L)
        val maxMb = rt.maxMemory() / (1024L * 1024L)
        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val mi = ActivityManager.MemoryInfo()
        val sysPart = if (am != null) {
            am.getMemoryInfo(mi)
            val availMb = mi.availMem / (1024L * 1024L)
            val totalMb = mi.totalMem / (1024L * 1024L)
            ", sysAvail=${availMb}/${totalMb}MB(lowMem=${mi.lowMemory})"
        } else {
            ""
        }
        return "jvmHeap=${usedMb}/${maxMb}MB$sysPart"
    }

    private fun mapExitReasonName(reason: Int): String = when (reason) {
        ApplicationExitInfo.REASON_ANR -> "ANR"
        ApplicationExitInfo.REASON_CRASH -> "CRASH"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "DEPENDENCY_DIED"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE_USAGE"
        ApplicationExitInfo.REASON_EXIT_SELF -> "EXIT_SELF"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INITIALIZATION_FAILURE"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW_MEMORY"
        ApplicationExitInfo.REASON_OTHER -> "OTHER"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "PERMISSION_CHANGE"
        ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "USER_REQUESTED"
        ApplicationExitInfo.REASON_USER_STOPPED -> "USER_STOPPED"
        else -> "CODE_$reason"
    }
}
