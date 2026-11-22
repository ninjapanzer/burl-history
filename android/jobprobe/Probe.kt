package co.burl.jobprobe

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.NetworkRequest
import android.os.Bundle
import android.os.PersistableBundle
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.widget.TextView
import java.net.HttpURLConnection
import java.net.URL

// Plan 1507, SLEEP: what Android 17 on the S24 does to a long download when
// the screen goes off. Started from adb:
//   adb shell am start -n co.burl.jobprobe/.Probe --es mode thread|expedited|uidt \
//     --es url http://192.168.1.42:7380/big.bin --ei kbps 1200
// and read back with `adb logcat -s jobprobe`. Every 2 s it logs the bytes so
// far, whether the screen is on, and the time since it started; a job also
// logs why it was stopped (`onStopJob`, `JobParameters.stopReason`).
const val TAG = "jobprobe"

object Transfer {
    // Reads `url` at about `kbps` KB/s (so a 100 MB file takes ~90 s at
    // 1200), logging every 2 s. Returns normally at the end, or when `stop`
    // says so; any failure is logged with its time.
    fun run(ctx: Context, label: String, url: String, kbps: Int, stop: () -> Boolean) {
        val power = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val start = SystemClock.elapsedRealtime()
        var got = 0L
        var logged = 0L
        try {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.connectTimeout = 5000
            conn.readTimeout = 30000
            conn.inputStream.use { input ->
                val buf = ByteArray(64 * 1024)
                val perChunkMs = (64L * 1000L) / kbps.coerceAtLeast(1)
                while (!stop()) {
                    val n = input.read(buf)
                    if (n < 0) break
                    got += n
                    val now = SystemClock.elapsedRealtime()
                    if (now - logged >= 2000) {
                        logged = now
                        Log.i(TAG, "$label: ${got / 1024} KB at ${(now - start) / 1000} s, screen ${if (power.isInteractive) "on" else "off"}")
                    }
                    Thread.sleep(perChunkMs)
                }
            }
            Log.i(TAG, "$label: done, ${got / 1024} KB in ${(SystemClock.elapsedRealtime() - start) / 1000} s, stopped=${stop()}")
        } catch (e: Throwable) {
            Log.w(TAG, "$label: FAILED after ${(SystemClock.elapsedRealtime() - start) / 1000} s at ${got / 1024} KB: $e")
        }
    }
}

class Probe : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val mode = intent.getStringExtra("mode") ?: "thread"
        val url = intent.getStringExtra("url") ?: return
        val kbps = intent.getIntExtra("kbps", 1200)
        setContentView(TextView(this).apply { text = "burl job probe: $mode" })
        Log.i(TAG, "start: mode=$mode url=$url kbps=$kbps")
        when (mode) {
            "thread" -> Thread { Transfer.run(applicationContext, "thread", url, kbps) { false } }.start()
            else -> schedule(mode, url, kbps)
        }
    }

    private fun schedule(mode: String, url: String, kbps: Int) {
        val extras = PersistableBundle().apply { putString("url", url); putInt("kbps", kbps); putString("mode", mode) }
        val b = JobInfo.Builder(1, ComponentName(this, ProbeJob::class.java))
            .setExtras(extras)
            .setRequiredNetwork(NetworkRequest.Builder().build())
        if (mode == "expedited") b.setExpedited(true)
        if (mode == "uidt") {
            b.setUserInitiated(true).setEstimatedNetworkBytes(100L * 1024 * 1024, 0)
        }
        val result = (getSystemService(JOB_SCHEDULER_SERVICE) as JobScheduler).schedule(b.build())
        Log.i(TAG, "schedule $mode: ${if (result == JobScheduler.RESULT_SUCCESS) "ok" else "FAILED ($result)"}")
    }
}

class ProbeJob : JobService() {
    @Volatile private var stopped = false

    override fun onStartJob(params: JobParameters): Boolean {
        val mode = params.extras.getString("mode") ?: "?"
        val url = params.extras.getString("url") ?: return false
        val kbps = params.extras.getInt("kbps", 1200)
        Log.i(TAG, "job $mode: started (expedited=${params.isExpeditedJob}, userInitiated=${params.isUserInitiatedJob})")
        if (params.isUserInitiatedJob) {
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel("sync", "Sync", NotificationManager.IMPORTANCE_LOW))
            val n = Notification.Builder(this, "sync").setContentTitle("burl probe: syncing")
                .setSmallIcon(android.R.drawable.stat_sys_download).build()
            setNotification(params, 1, n, JobService.JOB_END_NOTIFICATION_POLICY_REMOVE)
        }
        Thread {
            Transfer.run(applicationContext, "job $mode", url, kbps) { stopped }
            jobFinished(params, false)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        stopped = true
        Log.w(TAG, "job: STOPPED by the system, reason=${params.stopReason} (${params.stopReason.let { stopName(it) }})")
        return false
    }

    private fun stopName(r: Int): String = when (r) {
        JobParameters.STOP_REASON_TIMEOUT -> "timeout"
        JobParameters.STOP_REASON_QUOTA -> "quota"
        JobParameters.STOP_REASON_DEVICE_STATE -> "device state"
        JobParameters.STOP_REASON_CONSTRAINT_CONNECTIVITY -> "connectivity"
        JobParameters.STOP_REASON_BACKGROUND_RESTRICTION -> "background restriction"
        JobParameters.STOP_REASON_APP_STANDBY -> "app standby"
        JobParameters.STOP_REASON_SYSTEM_PROCESSING -> "system processing"
        JobParameters.STOP_REASON_USER -> "user"
        else -> "other"
    }
}
