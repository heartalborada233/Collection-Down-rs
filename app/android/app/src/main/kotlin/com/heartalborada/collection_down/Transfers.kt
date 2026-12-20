package com.heartalborada.collection_down

import android.app.*
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.*
import android.content.pm.ServiceInfo
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.format.Formatter
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.max

internal object Native {
    init { System.loadLibrary("collection_bridge") }
    @JvmStatic private external fun call(directory: String, command: String): String
    fun data(context: Context) = File(context.filesDir, "collection").absolutePath
    fun run(context: Context, op: String) = run(context, JSONObject().put("op", op))
    fun run(context: Context, command: JSONObject): JSONObject {
        val result = JSONObject(call(data(context), command.toString()))
        check(!result.has("error")) { result.getString("error") }
        return result
    }
}

internal object Transfers {
    const val RESUME = "com.heartalborada.collection_down.RESUME"
    const val ID = 217
    private const val CHANNEL = "downloads"
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var session = 0
    @Volatile private var running = false
    @Volatile private var demand = 0
    private var total = 0

    fun start(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "下载进度", NotificationManager.IMPORTANCE_LOW))
        ++demand
        if (running) return
        if (Build.VERSION.SDK_INT >= 34) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(ID) != null) return
            val job = JobInfo.Builder(ID, ComponentName(context, TransferJob::class.java))
                // System connectivity probes can fail on a working regional network.
                .setRequiredNetwork(NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build())
                .setUserInitiated(true).build()
            check(scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS) { "系统未能安排后台下载" }
        } else {
            context.startForegroundService(Intent(context, TransferService::class.java))
        }
    }

    fun resume(context: Context) {
        worker.execute {
            Native.run(context, "resume")
            main.post { start(context) }
        }
    }

    fun action(context: Context, op: String, done: () -> Unit) {
        worker.execute {
            try { Native.run(context, op) } finally { done() }
        }
    }

    private fun activity(c: Context, resume: Boolean = false) = PendingIntent.getActivity(c,
        if (resume) 2 else 1, Intent(c, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("queue", true)
            if (resume) action = RESUME
        }, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun action(c: Context, op: String) = PendingIntent.getBroadcast(c, 0,
        Intent(c, TransferAction::class.java).setAction(op), PendingIntent.FLAG_IMMUTABLE)

    fun notice(c: Context, info: JSONObject? = null): Notification {
        val active = info?.optInt("active") ?: 1
        val paused = info?.optInt("paused") ?: 0
        val failed = info?.optInt("failed") ?: 0
        val title = when {
            info == null -> "准备下载"
            info.has("error") -> "下载服务异常"
            active > 0 -> "正在下载 · 剩余 $active 项"
            paused > 0 -> "已暂停 $paused 项"
            failed > 0 -> "下载结束 · $failed 项失败"
            else -> "下载任务已结束"
        }
        val builder = Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_download).setContentTitle(title).setContentIntent(activity(c))
            .setOnlyAlertOnce(true).setOngoing(active > 0).setShowWhen(false)
        if (active > 0 && info != null) {
            val speed = Formatter.formatFileSize(c, info.optLong("speed"))
            val done = total - active + info.optDouble("progress", 0.0)
            builder.setContentText("$speed/s  " + info.optString("name"))
                .setProgress(1000, (1000 * done / total.coerceAtLeast(1)).toInt(), false)
                .addAction(Notification.Action.Builder(null, "暂停", action(c, "pause")).build())
                .addAction(Notification.Action.Builder(null, "取消", action(c, "cancel")).build())
        } else if (paused > 0) {
            builder.addAction(Notification.Action.Builder(null, "继续", activity(c, true)).build())
                .addAction(Notification.Action.Builder(null, "取消", action(c, "cancel")).build())
        } else if (info?.has("error") == true) builder.setContentText(info.optString("error"))
        return builder.build()
    }

    fun begin(context: Context, finish: () -> Unit) {
        val token = ++session
        running = true
        val c = context.applicationContext
        val manager = c.getSystemService(NotificationManager::class.java)
        val output = PublicFiles(c)
        worker.execute(object : Runnable {
            var first = true
            var lastNotice = 0L
            override fun run() {
                if (token != session) return
                val requested = demand
                var failure = false
                try {
                    val info = Native.run(c, if (first) "start" else "poll")
                    if (first) total = 0
                    first = false
                    val count = info.getInt("active")
                    total = max(total, count)
                    val now = android.os.SystemClock.uptimeMillis()
                    if (now - lastNotice >= 900 || count == 0) {
                        manager.notify(ID, notice(c, info))
                        lastNotice = now
                    }
                    if (count > 0) {
                        val item = info.optJSONObject("export")
                        val checks = info.optJSONArray("checks")
                        if (item != null) {
                            Native.run(c, output.publish(item))
                        } else if (checks != null && checks.length() > 0) {
                            val results = JSONArray()
                            for (i in 0 until checks.length()) {
                                if (session != token) return
                                results.put(output.inspect(checks.getJSONObject(i)))
                            }
                            Native.run(c, JSONObject().put("op", "checked").put("files", results))
                        }
                        val idle = item == null && (checks == null || checks.length() == 0)
                        worker.schedule(this, if (idle) 350 else 5, TimeUnit.MILLISECONDS)
                        return
                    }
                    Native.run(c, "stop")
                } catch (e: Exception) {
                    failure = true
                    runCatching { Native.run(c, "stop"); Native.run(c, "pause") }
                    manager.notify(ID, notice(c, JSONObject().put("error", e.message ?: "无法启动下载")))
                }
                val loop = this
                main.post {
                    if (token == session) {
                        if (demand != requested && !failure) {
                            // A new user request landed between the empty poll
                            // and delivery of this callback to the main thread.
                            first = true
                            worker.execute(loop)
                        } else {
                            running = false
                            finish()
                        }
                    }
                }
            }
        })
    }

    fun interrupted(c: Context, reschedule: Boolean = false) {
        if (!running) return
        ++session
        running = false
        worker.execute {
            runCatching {
                if (reschedule) Native.run(c, "suspend") else {
                    Native.run(c, "stop")
                    Native.run(c, "pause")
                }
            }
        }
    }
}

class TransferJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        if (Build.VERSION.SDK_INT >= 34) {
            setNotification(params, Transfers.ID, Transfers.notice(this), JOB_END_NOTIFICATION_POLICY_DETACH)
        }
        Transfers.begin(this) { jobFinished(params, false) }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        val retry = Build.VERSION.SDK_INT >= 34 && params.stopReason != JobParameters.STOP_REASON_USER &&
            params.stopReason != JobParameters.STOP_REASON_CANCELLED_BY_APP
        Transfers.interrupted(applicationContext, retry)
        return retry
    }
}

class TransferService : Service() {
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(Transfers.ID, Transfers.notice(this), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        Transfers.begin(this) { stopForeground(STOP_FOREGROUND_DETACH); stopSelf(startId) }
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        Transfers.interrupted(applicationContext)
        super.onDestroy()
    }
}

class TransferAction : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val op = intent.action ?: return
        if (op != "cancel" && op != "pause") return
        val pending = goAsync()
        Transfers.action(context, op) {
            if (op == "cancel") context.getSystemService(NotificationManager::class.java).cancel(Transfers.ID)
            pending.finish()
        }
    }
}
