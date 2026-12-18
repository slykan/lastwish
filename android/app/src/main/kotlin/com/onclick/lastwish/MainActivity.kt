package com.onclick.lastwish

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.hardware.Sensor
import android.hardware.SensorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // detekcija pada (FallDetectionService)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lastwish/fall").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "available" -> result.success((getSystemService(SENSOR_SERVICE) as SensorManager).getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null)
                    "start" -> { FallDetectionService.start(this); result.success(true) }
                    "stop" -> { FallDetectionService.start(this, FallDetectionService.ACTION_STOP); result.success(true) }
                    "running" -> result.success(FallDetectionService.running)
                    "test" -> { FallDetectionService.start(this, FallDetectionService.ACTION_TEST); result.success(true) }
                    "measure" -> {
                        val i = android.content.Intent(this, FallDetectionService::class.java)
                            .setAction(FallDetectionService.ACTION_MEASURE)
                            .putExtra(FallDetectionService.EXTRA_SCENARIO, call.argument<String>("scenario") ?: "nepoznato")
                        androidx.core.content.ContextCompat.startForegroundService(this, i)
                        result.success(true)
                    }
                    "ok" -> { if (FallDetectionService.running) FallDetectionService.start(this, FallDetectionService.ACTION_OK); result.success(true) }
                    "secondsLeft" -> {
                        val end = FallDetectionService.countdownEnd
                        result.success(if (end == 0L) -1 else ((end - System.currentTimeMillis()) / 1000).toInt().coerceAtLeast(0))
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("fall", e.message, null)
            }
        }
    }


    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createRingChannel()
    }

    private fun createRingChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel("lastwish_ring") != null) return

            val channel = NotificationChannel(
                "lastwish_ring",
                "Ring / Alarm",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Guardian ring alerts"
                val alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                setSound(alarmUri, attrs)
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 500, 200, 500)
            }
            manager.createNotificationChannel(channel)
        }
    }
}