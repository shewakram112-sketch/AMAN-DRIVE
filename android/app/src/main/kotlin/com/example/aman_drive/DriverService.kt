package com.example.aman_drive

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.*
import android.os.*
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

// Started only from the visible driver screen. No boot receiver or stored credentials.
class DriverService : Service(), LocationListener {
    companion object {
        @Volatile var active: DriverService? = null
        const val STATUS = 901
        const val RIDES = "aman_rides_v1"
        const val TRACKING = "aman_tracking"
    }
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val locations by lazy { getSystemService(LocationManager::class.java) }
    private var shown = emptySet<Long>()
    private var alerts = false
    private var cursor = ""
    private var url = ""
    var session = ""
        private set
    @Volatile private var point: Location? = null
    @Volatile private var closed = false
    private var retry = 3
    private var sent = 0L
    private var status = ""

    override fun onBind(intent: Intent?) = null
    override fun onLocationChanged(location: Location) {
        val old = point
        if (old == null || location.elapsedRealtimeNanos > old.elapsedRealtimeNanos) {
            point = location
        }
    }
    override fun onProviderDisabled(provider: String) {}
    override fun onProviderEnabled(provider: String) {}
    @Deprecated("Legacy Android callback")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    @Suppress("DEPRECATION")
    private fun builder(channel: String): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel)
                else Notification.Builder(this)
        return b.setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
    }

    private fun tap(id: Long): PendingIntent {
        val intent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .setAction("aman.open.$id")
        if (id > 0) intent.putExtra("ride", id)
        return PendingIntent.getActivity(this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun tracking(text: String) = builder(TRACKING)
        .setContentTitle("AMAN DRIVE").setContentText(text)
        .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(tap(0)).build()

    private fun report(text: String) {
        main.post {
            if (!closed && status != text) {
                status = text
                notifications.notify(STATUS, tracking(text))
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || active === this) return START_NOT_STICKY
        session = intent.getStringExtra("token").orEmpty()
        url = intent.getStringExtra("url").orEmpty().trimEnd('/')
        alerts = intent.getBooleanExtra("alerts", false)
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(NotificationChannel(
                TRACKING, "Driver location", NotificationManager.IMPORTANCE_LOW))
            notifications.createNotificationChannel(NotificationChannel(
                RIDES, "New rides", NotificationManager.IMPORTANCE_HIGH).apply {
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 300, 120, 300)
                setSound(android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                    android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION).build())
            })
        }
        try {
            val note = tracking("Updating location and checking rides")
            if (Build.VERSION.SDK_INT >= 29)
                startForeground(STATUS, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            else startForeground(STATUS, note)
            val usb = packageName.endsWith(".usb") &&
                (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0 &&
                url == "http://127.0.0.1:18765"
            require((url.startsWith("https://") || usb) && session.isNotBlank())
            require(checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED)
            active = this
            for (provider in listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)) {
                if (provider in locations.allProviders) {
                    locations.getLastKnownLocation(provider)?.let { onLocationChanged(it) }
                    locations.requestLocationUpdates(provider, 20000L, 0f, this)
                }
            }
            worker.execute { sync() }
        } catch (_: Exception) { stopSelf() }
        return START_NOT_STICKY
    }

    fun updateAlerts(enabled: Boolean) {
        alerts = enabled
        if (!enabled) shown.forEach { notifications.cancel("ride-$it", 1) }
    }

    @Suppress("DEPRECATION")
    private fun render(ids: Set<Long>) {
        if (closed) return
        (shown - ids).forEach { notifications.cancel("ride-$it", 1) }
        if (alerts) for (id in ids - shown) {
            val note = builder(RIDES).setContentTitle("New AMAN DRIVE ride")
                .setContentText("Tap to view request #$id").setContentIntent(tap(id))
                .setAutoCancel(true).setOnlyAlertOnce(true)
            if (Build.VERSION.SDK_INT < 26) note.setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_VIBRATE)
            notifications.notify("ride-$id", 1, note.build())
        }
        shown = ids
    }

    private fun request(path: String, body: JSONObject? = null): JSONObject {
        val conn = URL(url + path).openConnection() as HttpURLConnection
        try {
            conn.instanceFollowRedirects = false
            conn.connectTimeout = 6000
            conn.readTimeout = if (body == null) 32000 else 8000
            conn.setRequestProperty("Authorization", "Bearer $session")
            if (body != null) {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json")
                conn.outputStream.use { it.write(body.toString().toByteArray()) }
            }
            val code = conn.responseCode
            if (code == 401 || code == 403) main.post { if (!closed) stopSelf() }
            check(code == 200)
            return JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
        } finally { conn.disconnect() }
    }

    private fun sync() {
        if (closed) return
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            main.post { if (!closed) stopSelf() }
            return
        }
        var delay = 1L
        try {
            val now = SystemClock.elapsedRealtime()
            val fix = point
            if (fix == null || now - fix.elapsedRealtimeNanos / 1000000 > 35000) {
                report("Waiting for fresh GPS location")
                delay = 4
            } else {
                if (sent == 0L || now - sent >= 16000) {
                    val coords = JSONObject().put("latitude", fix.latitude).put("longitude", fix.longitude)
                    request("/rides/presence", JSONObject().put("point", coords))
                    sent = now
                }
                if (closed) return
                val data = request("/rides/updates?cursor=$cursor")
                cursor = data.getString("cursor")
                val values = data.getJSONArray("ids")
                val ids = (0 until values.length()).map { values.getLong(it) }.toSet()
                main.post { render(ids) }
                report("Online · Location active")
                retry = 3
            }
        } catch (_: Exception) {
            sent = 0
            cursor = ""
            report("Reconnecting to AMAN DRIVE")
            delay = retry.toLong()
            retry = (retry * 2).coerceAtMost(30)
        }
        if (!closed) {
            try {
                worker.schedule(Runnable { sync() }, delay, TimeUnit.SECONDS)
            } catch (_: java.util.concurrent.RejectedExecutionException) {
                // Offline was requested while the network call was finishing.
            }
        }
    }

    override fun onDestroy() {
        closed = true
        if (active === this) active = null
        locations.removeUpdates(this)
        updateAlerts(false)
        worker.shutdownNow()
        super.onDestroy()
    }
}
