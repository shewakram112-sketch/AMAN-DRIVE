package com.example.aman_drive

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var permission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aman/driver")
        channel!!.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            permission = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7401)
                        } else result.success(true)
                    }
                    "start" -> {
                        require(checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) { "Precise location is required" }
                        val service = Intent(this, DriverService::class.java)
                            .putExtra("url", call.argument<String>("url"))
                            .putExtra("token", call.argument<String>("token"))
                            .putExtra("alerts", call.argument<Boolean>("alerts") == true)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(service)
                        else startService(service)
                        result.success(null)
                    }
                    "stop" -> {
                        stopService(Intent(this, DriverService::class.java))
                        result.success(null)
                    }
                    "running" -> result.success(DriverService.active?.session == call.argument<String>("token"))
                    "alerts" -> {
                        DriverService.active?.updateAlerts(call.arguments == true)
                        result.success(null)
                    }
                    "takeRide" -> {
                        val id = intent.getLongExtra("ride", 0L)
                        intent.removeExtra("ride")
                        result.success(id)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("driver", "Cannot start driver service. Check permissions.", null)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra("ride")) channel?.invokeMethod("ride", null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode == 7401) {
            permission?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permission = null
        }
    }
}
