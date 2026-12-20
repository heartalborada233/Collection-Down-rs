package com.heartalborada.collection_down

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var picker: MethodChannel.Result? = null
    private var permissionReply: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private val io = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "collection/platform")
        channel!!.setMethodCallHandler { call, reply ->
            try {
                when (call.method) {
                    "data" -> reply.success(Native.data(this))
                    "initialTab" -> reply.success(intent.getBooleanExtra("queue", false))
                    "start" -> {
                        Transfers.start(this)
                        val permission = Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                        if (!permission && !getPreferences(0).getBoolean("asked", false)) {
                            getPreferences(0).edit().putBoolean("asked", true).apply()
                            permissionReply = reply
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 14)
                        } else reply.success(permission)
                    }
                    "pick" -> {
                        check(picker == null)
                        picker = reply
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                        }, 15)
                    }
                    "open" -> {
                        val uri = Uri.parse(call.argument<String>("uri")!!)
                        require(uri.scheme == "content")
                        val view = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, contentResolver.getType(uri) ?: "*/*")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(view, "打开文件"))
                        reply.success(null)
                    }
                    "find" -> {
                        val relative = call.argument<String>("relative")!!
                        val tree = call.argument<String>("tree")!!
                        io.execute {
                            val uri = runCatching { PublicFiles(this).find(relative, tree) }.getOrNull()
                            runOnUiThread { reply.success(uri?.toString()) }
                        }
                    }
                    "local" -> {
                        val uri = Uri.parse(call.argument<String>("uri")!!)
                        require(uri.scheme == "content")
                        val ext = call.argument<String>("extension")!!.filter { it.isLetterOrDigit() }.take(10)
                        io.execute {
                            var temp: File? = null
                            try {
                                val file = File.createTempFile("view-", ".$ext", cacheDir)
                                temp = file
                                contentResolver.openInputStream(uri)!!.use { input ->
                                    file.outputStream().use { input.copyTo(it) }
                                }
                                runOnUiThread { reply.success(file.absolutePath) }
                            } catch (e: Exception) {
                                temp?.delete()
                                runOnUiThread { reply.error("local", "本地文件已移动或无法读取", null) }
                            }
                        }
                    }
                    else -> reply.notImplemented()
                }
            } catch (e: Exception) {
                if (call.method == "pick") picker = null
                reply.error("android", e.message ?: "系统操作失败", null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 14) {
            permissionReply?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionReply = null
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("queue", false)) channel?.invokeMethod("queue", null)
        if (intent.action == Transfers.RESUME) Transfers.resume(this)
    }

    override fun onCreate(state: android.os.Bundle?) {
        super.onCreate(state)
        io.execute {
            val expiry = System.currentTimeMillis() - 60 * 60 * 1000L
            cacheDir.listFiles()?.filter { it.name.startsWith("view-") && it.lastModified() < expiry }
                ?.forEach { it.delete() }
        }
        if (intent.action == Transfers.RESUME) Transfers.resume(this)
    }

    @Deprecated("FlutterActivity activity result")
    override fun onActivityResult(request: Int, code: Int, data: Intent?) {
        super.onActivityResult(request, code, data)
        if (request != 15) return
        val result = picker ?: return
        picker = null
        val uri = data?.data
        if (code != RESULT_OK || uri == null) return result.success(null)
        try {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            result.success(uri.toString())
        } catch (e: Exception) { result.error("permission", "无法保存此目录的授权", null) }
    }

    override fun onDestroy() {
        channel?.setMethodCallHandler(null)
        io.shutdown()
        super.onDestroy()
    }
}
