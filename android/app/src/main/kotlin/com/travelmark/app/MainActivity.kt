package com.travelmark.app

import android.content.ContentValues
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.travelmark.app/downloads"
        // 地點搜尋：提供 Places API 所需的金鑰與 App 識別
        private const val PLACES_CHANNEL = "com.travelmark.app/places"
        // 網路類型：備份前判斷是否為行動網路
        private const val NETWORK_CHANNEL = "com.travelmark.app/network"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val splashScreen = installSplashScreen()
        splashScreen.setKeepOnScreenCondition { false }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "isCellular") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    result.success(isCellular())
                } catch (e: Exception) {
                    // 偵測失敗：Dart 端視為非行動網路
                    result.error("NETWORK_ERROR", e.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLACES_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "getConfig") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    result.success(placesConfig())
                } catch (e: Exception) {
                    result.error("CONFIG_ERROR", e.message, null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val filename = call.argument<String>("filename")
                        if (bytes == null || filename == null) {
                            result.error("INVALID_ARGS", "bytes 和 filename 不可為空", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val path = saveToDownloads(bytes, filename)
                            result.success(path)
                        } catch (e: Exception) {
                            result.error("SAVE_ERROR", e.message, null)
                        }
                    }
                    "readFileBytes" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("INVALID_ARGS", "path 不可為空", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val bytes = readFileBytes(path)
                            result.success(bytes)
                        } catch (e: Exception) {
                            result.error("READ_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 地點搜尋設定：
     * - apiKey：AndroidManifest 中的 Google Maps 金鑰（由 secrets.properties 注入）
     * - packageName / certSha1：金鑰若限制「Android 應用程式」，
     *   REST 呼叫需附上 X-Android-Package 與 X-Android-Cert（簽章 SHA-1，大寫、無冒號）
     */
    private fun placesConfig(): Map<String, String> {
        val appInfo = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        val apiKey = appInfo.metaData?.getString("com.google.android.geo.API_KEY") ?: ""

        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
        }
        val certSha1 = signatures?.firstOrNull()?.let { sig ->
            MessageDigest.getInstance("SHA-1").digest(sig.toByteArray())
                .joinToString("") { "%02X".format(it) }
        } ?: ""

        return mapOf("apiKey" to apiKey, "packageName" to packageName, "certSha1" to certSha1)
    }

    /**
     * 目前的預設網路是否走行動網路。
     * Wi-Fi、乙太網路回傳 false；沒有網路或取不到資訊也回傳 false。
     */
    private fun isCellular(): Boolean {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        ) return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
    }

    private fun readFileBytes(path: String): ByteArray {
        // 1. 先讀取（content URI 或一般路徑）
        val bytes = readRaw(path)

        // 2. 若結果是 PDF（雲端 Document Provider 回傳預覽版），改從本機 Downloads 讀取
        if (bytes.isPdf()) {
            android.util.Log.d("TravelMark", "Got PDF bytes, trying local Downloads fallback")
            val filename = path.substringAfterLast("/").substringAfterLast("%2F")
            val downloadsPath = "${Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)}/$filename"
            android.util.Log.d("TravelMark", "Trying local path: $downloadsPath")
            val localFile = File(downloadsPath)
            if (localFile.exists()) {
                val localBytes = localFile.readBytes()
                if (!localBytes.isPdf()) return localBytes
            }
        }

        return bytes
    }

    private fun readRaw(path: String): ByteArray {
        if (path.startsWith("content://")) {
            val uri = Uri.parse(path)
            // 先嘗試從 document ID 解析真正的磁碟路徑
            val realPath = resolveRealPath(uri)
            if (realPath != null) {
                val f = File(realPath)
                if (f.exists()) {
                    val b = f.readBytes()
                    if (!b.isPdf()) return b
                }
            }
            return contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: throw Exception("無法開啟 content URI 串流：$path")
        }
        return File(path).readBytes()
    }

    private fun resolveRealPath(uri: Uri): String? {
        return try {
            val docId = android.provider.DocumentsContract.getDocumentId(uri)
            when {
                docId.startsWith("raw:") -> docId.removePrefix("raw:")
                docId.startsWith("primary:") ->
                    "/storage/emulated/0/${docId.removePrefix("primary:")}"
                else -> null
            }
        } catch (_: Exception) { null }
    }

    private fun ByteArray.isPdf() = size >= 4 &&
            this[0] == 0x25.toByte() && this[1] == 0x50.toByte() &&
            this[2] == 0x44.toByte() && this[3] == 0x46.toByte()

    private fun saveToDownloads(bytes: ByteArray, filename: String): String {
        val mimeType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Android 10+：透過 MediaStore 寫入公開 Downloads 資料夾
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, filename)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw Exception("無法建立 Downloads 項目")

            resolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw Exception("無法開啟輸出串流")

            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)

            "${Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)}/$filename"
        } else {
            // Android 9 以下：直接寫入 Downloads 目錄
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            if (!downloadsDir.exists()) downloadsDir.mkdirs()
            val file = File(downloadsDir, filename)
            FileOutputStream(file).use { it.write(bytes) }
            file.absolutePath
        }
    }
}
