package org.ihere.ihere_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream

object TmapNative {
    init { System.loadLibrary("miohere_tmap") }
    external fun open(path: String): Long
    external fun metadata(handle: Long): DoubleArray
    external fun tile(handle: Long, z: Int, x: Int, y: Int): ByteArray?
    external fun pois(handle: Long, west: Double, south: Double, east: Double, north: Double, query: ByteArray?): Array<ByteArray>
    external fun close(handle: Long)
}

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (android.os.Build.VERSION.SDK_INT >= 29) window.decorView.isForceDarkAllowed = false
    }
    private val storage = Executors.newSingleThreadExecutor()
    private val maps = mutableMapOf<Long, Long>()
    private var nextId = 1L
    private var recoveryVault: RecoveryVaultNative? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        recoveryVault = RecoveryVaultNative(applicationContext).also {
            it.install(MethodChannel(engine.dartExecutor.binaryMessenger, "miohere/recovery-vault"))
        }
        val radioSession = MethodChannel(engine.dartExecutor.binaryMessenger, "miohere/radio-session")
        RadioSessionService.taskRemoved = { radioSession.invokeMethod("taskRemoved", null) }
        radioSession.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "notificationSettings" -> {
                        val intent = if (android.os.Build.VERSION.SDK_INT >= 26) {
                            android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                android.net.Uri.parse("package:$packageName"))
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "start" -> {
                        val intent = android.content.Intent(this, RadioSessionService::class.java)
                            .putExtra("text", call.argument<String>("text"))
                        if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        result.success(true)
                    }
                    "stop" -> { stopService(android.content.Intent(this, RadioSessionService::class.java)); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) { result.error("RADIO_SESSION", error.message, null) }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "miohere/tmap").setMethodCallHandler { call, result ->
            storage.execute {
                try {
                    val value: Any? = if (call.method == "open") {
                        var path = call.argument<String>("path")!!
                        if (path == "@bundled") {
                            val target = java.io.File(filesDir, "helsinki-tmap-v1.tmap")
                            if (!target.exists()) {
                                val stage = java.io.File(filesDir, "helsinki-tmap-v1.part")
                                assets.open("flutter_assets/assets/maps/helsinki.tmap").use { input -> stage.outputStream().use { output -> input.copyTo(output) } }
                                if (!stage.renameTo(target)) throw java.io.IOException("Cannot install bundled map")
                            }
                            path = target.absolutePath
                        }
                        val handle = TmapNative.open(path)
                        try {
                            val metadata = TmapNative.metadata(handle).toList()
                            val id = nextId++
                            maps[id] = handle
                            mapOf("id" to id, "metadata" to metadata)
                        } catch (error: Throwable) { TmapNative.close(handle); throw error }
                    } else {
                        val id = call.argument<Number>("id")!!.toLong()
                        val handle = maps[id] ?: throw IllegalStateException("Map has been closed")
                        when (call.method) {
                            "close" -> { maps.remove(id); TmapNative.close(handle); null }
                            "tile" -> {
                                val rgba = TmapNative.tile(handle, call.argument<Int>("z")!!, call.argument<Int>("x")!!, call.argument<Int>("y")!!)
                                if (rgba == null) null else {
                                    val bitmap = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888)
                                    try {
                                        bitmap.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(rgba))
                                        ByteArrayOutputStream().use { output -> bitmap.compress(Bitmap.CompressFormat.PNG, 100, output); output.toByteArray() }
                                    } finally { bitmap.recycle() }
                                }
                            }
                            "pois" -> {
                                val b = call.argument<List<Double>>("bounds")!!
                                require(b.size == 4 && b.all { it.isFinite() } &&
                                    b[0] >= -180 && b[2] <= 180 && b[1] >= -90 && b[3] <= 90 &&
                                    b[0] <= b[2] && b[1] <= b[3]) { "Invalid POI bounds" }
                                TmapNative.pois(handle, b[0], b[1], b[2], b[3], call.argument<String>("query")?.toByteArray(Charsets.UTF_8)).map { it.toString(Charsets.UTF_8) }
                            }
                            else -> throw IllegalArgumentException("Unknown TMAP operation")
                        }
                    }
                    runOnUiThread { result.success(value) }
                } catch (error: Throwable) {
                    runOnUiThread { result.error("TMAP", error.message ?: "Map operation failed", null) }
                }
            }
        }
    }
    override fun onDestroy() {
        // This activity owns the Flutter/BLE engine. Do not leave an orphan
        // receiver wake lock if Android destroys that engine.
        stopService(android.content.Intent(this, RadioSessionService::class.java))
        storage.execute { maps.values.forEach { TmapNative.close(it) }; maps.clear() }
        storage.shutdown()
        RadioSessionService.taskRemoved = null
        recoveryVault?.close()
        super.onDestroy()
    }
}
