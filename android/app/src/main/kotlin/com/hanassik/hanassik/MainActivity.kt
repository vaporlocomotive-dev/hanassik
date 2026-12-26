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
    private val pendingRequests = mutableSetOf<PendingRequest>()
    @Volatile
    private var engineAttached = false

    private class PendingRequest(
        val generation: Long,
        val result: MethodChannel.Result,
    ) {
        var completed = false

        fun succeed(value: Any?) {
            if (completed) return
            completed = true
            result.success(value)
        }

        fun fail(code: String, message: String) {
            if (completed) return
            completed = true
            result.error(code, message, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pickerCacheChannel?.setMethodCallHandler(null)
        cancelPendingRequests()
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
        detachEngine()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        detachEngine()
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun detachEngine() {
        engineAttached = false
        engineGeneration.incrementAndGet()
        cancelPendingRequests()
        mainHandler.removeCallbacksAndMessages(null)
        pickerCacheChannel?.setMethodCallHandler(null)
        pickerCacheChannel = null
    }

    private fun cancelPendingRequests() {
        if (pendingRequests.isEmpty()) return
        val requests = pendingRequests.toList()
        pendingRequests.clear()
        for (request in requests) {
            request.fail("cancelled", "Flutter engine detached")
        }
    }

    private fun <T> runOffMainThread(
        generation: Long,
        fallback: T,
        result: MethodChannel.Result,
        task: () -> T,
    ) {
        val request = PendingRequest(generation, result)
        pendingRequests.add(request)
        try {
            ioExecutor.execute {
                val value = try {
                    task()
                } catch (_: Exception) {
                    fallback
                }
                mainHandler.post {
                    completeRequest(request, value)
                }
            }
        } catch (_: RejectedExecutionException) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                completeRequest(request, fallback)
            } else {
                mainHandler.post {
                    completeRequest(request, fallback)
                }
            }
        }
    }

    private fun completeRequest(request: PendingRequest, value: Any?) {
        if (!pendingRequests.remove(request)) {
            return
        }
        if (engineAttached && engineGeneration.get() == request.generation) {
            request.succeed(value)
        } else {
            request.fail("cancelled", "Flutter engine detached")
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
        } catch (_: Exception) {
            false
        }
    }

    private fun deleteChildrenWithinRoot(
        root: File,
        current: File,
        depth: Int,
    ): Boolean {
        if (depth >= MAX_CLEANUP_DEPTH) {
            return false
        }
        val currentCanonical = try {
            current.canonicalFile
        } catch (_: Exception) {
            return false
        }
        if (currentCanonical.path != current.path) {
            return false
        }
        val children = current.listFiles() ?: return false
        var allDeleted = true
        for (child in children) {
            try {
                val expectedPath = File(currentCanonical, child.name).path
                val canonicalChild = child.canonicalFile
                if (canonicalChild.path != expectedPath ||
                    !isWithinDirectory(root, canonicalChild)
                ) {
                    allDeleted = false
                    continue
                }
                if (canonicalChild.isDirectory) {
                    if (!deleteChildrenWithinRoot(root, canonicalChild, depth + 1)) {
                        allDeleted = false
                    }
                }
                if (!canonicalChild.delete()) {
                    allDeleted = false
                }
            } catch (_: Exception) {
                allDeleted = false
                continue
            }
        }
        return allDeleted
    }

    companion object {
        private const val PICKER_CACHE_CHANNEL = "com.hanassik.hanassik/picker_cache"
        private const val MAX_CLEANUP_DEPTH = 64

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
