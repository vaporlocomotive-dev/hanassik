package com.hanassik.hanassik

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicLong

class MainActivity : FlutterActivity() {
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pickerCacheChannel: MethodChannel? = null
    private val engineGeneration = AtomicLong(0L)
    @Volatile
    private var engineAttached = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pickerCacheChannel?.setMethodCallHandler(null)
        val generation = engineGeneration.incrementAndGet()
        engineAttached = true
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PICKER_CACHE_CHANNEL,
        )
        pickerCacheChannel = channel
        channel.setMethodCallHandler { call, result ->
            val appContext = applicationContext
            when (call.method) {
                "getAppCacheDir" -> {
                    runOffMainThread(
                        generation = generation,
                        fallback = null,
                        result = result,
                    ) {
                        runCatching { appContext.cacheDir.canonicalPath }.getOrNull()
                    }
                }
                "getPickerCacheDir" -> {
                    runOffMainThread(
                        generation = generation,
                        fallback = null,
                        result = result,
                    ) {
                        resolvePickerCacheDir(appContext.cacheDir)?.path
                    }
                }
                "clearPickerCache" -> {
                    runOffMainThread(
                        generation = generation,
                        fallback = false,
                        result = result,
                    ) {
                        clearPickerCache(appContext.cacheDir)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        engineAttached = false
        engineGeneration.incrementAndGet()
        mainHandler.removeCallbacksAndMessages(null)
        pickerCacheChannel?.setMethodCallHandler(null)
        pickerCacheChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        engineAttached = false
        engineGeneration.incrementAndGet()
        mainHandler.removeCallbacksAndMessages(null)
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun <T> runOffMainThread(
        generation: Long,
        fallback: T,
        result: MethodChannel.Result,
        task: () -> T,
    ) {
        try {
            ioExecutor.execute {
                val value = try {
                    task()
                } catch (_: Exception) {
                    fallback
                }
                mainHandler.post {
                    if (engineAttached && engineGeneration.get() == generation) {
                        result.success(value)
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            mainHandler.post {
                if (engineAttached && engineGeneration.get() == generation) {
                    result.success(fallback)
                }
            }
        }
    }

    private fun resolvePickerCacheDir(appCacheDir: File): File? {
        return try {
            val canonicalCacheDir = appCacheDir.canonicalFile
            val expectedPickerDir = File(canonicalCacheDir, "file_picker")
            val canonicalPickerDir = expectedPickerDir.canonicalFile
            if (canonicalPickerDir.path != expectedPickerDir.path) {
                return null
            }
            if (!isWithinDirectory(canonicalCacheDir, canonicalPickerDir)) {
                return null
            }
            canonicalPickerDir
        } catch (_: Exception) {
            null
        }
    }

    private fun clearPickerCache(appCacheDir: File): Boolean {
        return try {
            val pickerRoot = resolvePickerCacheDir(appCacheDir) ?: return false
            if (!pickerRoot.exists()) {
                return true
            }
            if (!pickerRoot.isDirectory) {
                return false
            }
            deleteChildrenWithinRoot(pickerRoot, pickerRoot, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun deleteChildrenWithinRoot(root: File, current: File, depth: Int) {
        if (depth >= MAX_CLEANUP_DEPTH) {
            return
        }
        val currentCanonical = try {
            current.canonicalFile
        } catch (_: Exception) {
            return
        }
        if (currentCanonical.path != current.path) {
            return
        }
        val children = current.listFiles() ?: return
        for (child in children) {
            try {
                val expectedPath = File(currentCanonical, child.name).path
                val canonicalChild = child.canonicalFile
                if (canonicalChild.path != expectedPath) {
                    continue
                }
                if (!isWithinDirectory(root, canonicalChild)) {
                    continue
                }
                if (canonicalChild.isDirectory) {
                    deleteChildrenWithinRoot(root, canonicalChild, depth + 1)
                }
                canonicalChild.delete()
            } catch (_: Exception) {
                continue
            }
        }
    }

    companion object {
        private const val PICKER_CACHE_CHANNEL = "com.hanassik.hanassik/picker_cache"
        private const val MAX_CLEANUP_DEPTH = 16

        internal fun isWithinDirectory(root: File, target: File): Boolean {
            val rootPath = root.canonicalPath
            val targetPath = target.canonicalPath
            val prefix = if (rootPath.endsWith(File.separator)) {
                rootPath
            } else {
                rootPath + File.separator
            }
            return targetPath.startsWith(prefix)
        }
    }
}
