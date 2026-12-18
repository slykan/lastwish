package com.onclick.lastwish

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.math.sqrt

/**
 * Detekcija pada (Android): foreground servis sluša akcelerometar.
 * Što je pad odlučuje FallAlgo (v2): slobodni pad, udarac, mirovanje i promjena položaja.
 * Ne smatra se padom ako korisnik u međuvremenu upali ekran ili otključa mobitel
 * (npr. podigne ga sa stola), ni ako se mobitel puni.
 * Testni način (ACTION_MEASURE) 20 s snima akcelerometar, procijeni ga istim algoritmom,
 * rezultat spremi za aplikaciju i pošalje na /api/fall-tests (za podešavanje pragova).
 * Tada 30 s odbrojava: prvih 10 s samo vibracija i obavijest, zatim i zvuk alarma.
 * "I'M OK" prekida, inače se šalje SOS (reason = fall) svim skrbnicima, s lokacijom.
 */
class FallDetectionService : Service(), SensorEventListener {

    companion object {
        const val ACTION_START = "com.onclick.lastwish.fall.START"
        const val ACTION_STOP = "com.onclick.lastwish.fall.STOP"
        const val ACTION_OK = "com.onclick.lastwish.fall.OK"
        const val ACTION_HELP = "com.onclick.lastwish.fall.HELP"
        const val ACTION_TEST = "com.onclick.lastwish.fall.TEST"
        const val ACTION_MEASURE = "com.onclick.lastwish.fall.MEASURE"
        const val EXTRA_SCENARIO = "scenario"
        private const val MEASURE_MS = 20_000L

        private const val CH_MONITOR = "fall_monitor"
        private const val CH_ALARM = "fall_alarm_v1"
        private const val ID_MONITOR = 7101
        private const val ID_ALARM = 7102
        private const val COUNTDOWN_S = 30

        private const val QUIET_S = 10                        // prvih 10 s odbrojavanja bez zvuka
        private const val API = "https://alivecheck.app/api"

        @Volatile var running = false
        /** Kraj odbrojavanja (System.currentTimeMillis), 0 = nema odbrojavanja. */
        @Volatile var countdownEnd = 0L
        /** Kraj testnog mjerenja (ms), 0 = ne mjeri se. */
        @Volatile var measureEnd = 0L

        fun enabled(ctx: Context): Boolean =
            ctx.getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getBoolean("flutter.fall_detection", false)

        fun start(ctx: Context, action: String = ACTION_START) {
            val i = Intent(ctx, FallDetectionService::class.java).setAction(action)
            ContextCompat.startForegroundService(ctx, i)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var sensorManager: SensorManager? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var ringtone: Ringtone? = null

    private val algo = FallAlgo()
    private var screenOnAtImpact = false
    private var soundStarted = false
    private var cooldownUntil = 0L

    // testno mjerenje
    private var measureScenario = ""
    private var measureStartNs = 0L
    private val measureSamples = ArrayList<FloatArray>(1200)   // [t ms, x, y, z]

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        createChannels()
        // uvijek prvo startForeground (Android traži unutar 5 s)
        goForeground()

        when (intent?.action) {
            ACTION_STOP -> {
                cancelCountdown()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_OK -> cancelCountdown()
            ACTION_HELP -> if (countdownEnd > 0) sendAlert()
            ACTION_TEST -> startCountdown()
            ACTION_MEASURE -> {
                if (!running) startListening()
                startMeasure(intent.getStringExtra(EXTRA_SCENARIO) ?: "nepoznato")
            }
        }
        if (!running) startListening()
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        sensorManager?.unregisterListener(this)
        handler.removeCallbacksAndMessages(null)
        stopAlarm()
        countdownEnd = 0
        wakeLock?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }

    // ───────────── senzor ─────────────

    private fun startListening() {
        val sm = getSystemService(SENSOR_SERVICE) as SensorManager
        sensorManager = sm
        // "wake-up" akcelerometar budi CPU sam; ako ga mobitel nema, drži se djelomični wake lock
        val wakeUp = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, true)
        val sensor = wakeUp ?: sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
        if (wakeUp == null) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LastWish:fall").apply { setReferenceCounted(false); acquire() }
        }
        // ~50 Hz, isporuka u paketima do 2 s (štedi bateriju; analiza ide po vremenu uzorka)
        sm.registerListener(this, sensor, 20_000, 2_000_000)
        running = true
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(e: SensorEvent) {
        val x = e.values[0]; val y = e.values[1]; val z = e.values[2]
        val t = e.timestamp

        if (measureEnd > 0) {
            if (t >= measureStartNs && measureSamples.size < 3000) {
                measureSamples.add(floatArrayOf(((t - measureStartNs) / 1_000_000).toFloat(), x, y, z))
            }
            return          // za vrijeme mjerenja nema alarma
        }
        if (countdownEnd > 0 || System.currentTimeMillis() < cooldownUntil) { algo.reset(); return }

        val prije = algo.impactNs
        val ev = algo.feed(t, x, y, z)
        if (prije == 0L && algo.impactNs != 0L) screenOnAtImpact = screenOn()
        if (ev != null && ev.trigger && !userIsUsingPhone()) handler.post { startCountdown() }
    }

    // ───────────── testno mjerenje ─────────────

    private fun startMeasure(scenario: String) {
        if (measureEnd > 0 || countdownEnd > 0) return
        measureScenario = scenario
        measureSamples.clear()
        measureStartNs = android.os.SystemClock.elapsedRealtimeNanos()
        measureEnd = System.currentTimeMillis() + MEASURE_MS
        // neki mobiteli (Honor) uspavaju senzor kad se ugasi ekran: za vrijeme mjerenja drži CPU budnim
        try {
            (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LastWish:measure")
                .acquire(MEASURE_MS + 5_000)
        } catch (_: Exception) {}
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).edit().remove("flutter.fall_measure_result").apply()
        try { vibrator().vibrate(VibrationEffect.createOneShot(250, VibrationEffect.DEFAULT_AMPLITUDE)) } catch (_: Exception) {}
        handler.postDelayed({
            try { sensorManager?.flush(this) } catch (_: Exception) {}
        }, MEASURE_MS)
        // senzor isporučuje u paketima do 2 s: procjena malo kasnije, kad stignu svi uzorci
        handler.postDelayed({ finishMeasure() }, MEASURE_MS + 2500)
    }

    private fun finishMeasure() {
        measureEnd = 0
        algo.reset()
        try { vibrator().vibrate(VibrationEffect.createWaveform(longArrayOf(0, 150, 120, 150), -1)) } catch (_: Exception) {}
        val uzorci = measureSamples.filter { it[0] <= MEASURE_MS }
        val a = FallAlgo()
        val events = org.json.JSONArray()
        var trigger = false
        var minG = 99.0; var peakG = 0.0; var ffLongest = 0; var ffStart = -1f
        for (u in uzorci) {
            val m = sqrt(u[1] * u[1] + u[2] * u[2] + u[3] * u[3]) / FallAlgo.G
            minG = minOf(minG, m.toDouble()); peakG = maxOf(peakG, m.toDouble())
            if (m < 0.6f) { if (ffStart < 0) ffStart = u[0] } else { if (ffStart >= 0) ffLongest = maxOf(ffLongest, (u[0] - ffStart).toInt()); ffStart = -1f }
            val ev = a.feed((u[0] * 1_000_000).toLong(), u[1], u[2], u[3])
            if (ev != null) { events.put(ev.json()); if (ev.trigger) trigger = true }
        }
        val dur = if (uzorci.size > 1) uzorci.last()[0] - uzorci.first()[0] else 0f
        val summary = JSONObject()
            .put("samples", uzorci.size).put("hz", if (dur > 0) Math.round(uzorci.size / (dur / 1000f)) else 0)
            .put("min_g", Math.round(minG * 100) / 100.0).put("peak_g", Math.round(peakG * 100) / 100.0)
            .put("ff_longest_ms", ffLongest).put("events", events.length())
        val result = JSONObject()
            .put("scenario", measureScenario).put("would_trigger", trigger)
            .put("summary", summary).put("events", events)
        Thread {
            val poslano = postMeasure(result, uzorci)
            result.put("uploaded", poslano)
            getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).edit()
                .putString("flutter.fall_measure_result", result.toString()).apply()
            // ako detekcija nije uključena, servis je radio samo zbog mjerenja
            if (!enabled(this)) handler.post { stopSelf() }
        }.start()
    }

    private fun postMeasure(result: JSONObject, uzorci: List<FloatArray>): Boolean {
        val token = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getString("flutter.token", null)
        if (token.isNullOrEmpty()) return false
        return try {
            val samples = org.json.JSONArray()
            for (u in uzorci) samples.put(org.json.JSONArray().put(u[0].toInt()).put(r2(u[1])).put(r2(u[2])).put(r2(u[3])))
            val ver = try { packageManager.getPackageInfo(packageName, 0).versionName } catch (_: Exception) { null }
            val body = JSONObject()
                .put("scenario", result.getString("scenario"))
                .put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
                .put("android", Build.VERSION.RELEASE)
                .put("app_version", ver)
                .put("would_trigger", result.getBoolean("would_trigger"))
                .put("summary", result.getJSONObject("summary"))
                .put("events", result.getJSONArray("events"))
                .put("samples", samples)
            val c = URL("$API/fall-tests").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.connectTimeout = 15000
            c.readTimeout = 20000
            c.doOutput = true
            c.setRequestProperty("Authorization", "Bearer $token")
            c.setRequestProperty("Accept", "application/json")
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = c.responseCode
            c.disconnect()
            code in 200..299
        } catch (e: Exception) {
            false
        }
    }

    private fun r2(f: Float) = Math.round(f * 100) / 100.0

    private fun screenOn(): Boolean =
        try { (getSystemService(POWER_SERVICE) as PowerManager).isInteractive } catch (_: Exception) { false }

    /** Korisnik je upalio ekran nakon udarca, otključao mobitel ili ga puni: to nije pad. */
    private fun userIsUsingPhone(): Boolean {
        val on = screenOn()
        if (on && !screenOnAtImpact) return true
        try {
            val km = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
            if (on && !km.isKeyguardLocked) return true
        } catch (_: Exception) {}
        try {
            if ((getSystemService(BATTERY_SERVICE) as BatteryManager).isCharging) return true
        } catch (_: Exception) {}
        return false
    }

    // ───────────── odbrojavanje ─────────────

    private val tick = object : Runnable {
        override fun run() {
            if (countdownEnd == 0L) return
            val left = ((countdownEnd - System.currentTimeMillis()) / 1000).toInt()
            if (left <= 0) {
                sendAlert()
                return
            }
            // prvih 10 s samo vibracija (lažni alarm u kafiću ne zvoni), zatim i zvuk
            if (!soundStarted && left <= COUNTDOWN_S - QUIET_S) { soundStarted = true; startSound() }
            showAlarm(left)
            handler.postDelayed(this, 1000)
        }
    }

    private fun startCountdown() {
        if (countdownEnd > 0) return
        countdownEnd = System.currentTimeMillis() + COUNTDOWN_S * 1000L
        soundStarted = false
        startVibration()
        handler.post(tick)
    }

    private fun cancelCountdown() {
        countdownEnd = 0
        handler.removeCallbacks(tick)
        stopAlarm()
        nm().cancel(ID_ALARM)
        cooldownUntil = System.currentTimeMillis() + 10_000
    }

    private fun sendAlert() {
        countdownEnd = 0
        handler.removeCallbacks(tick)
        stopAlarm()
        cooldownUntil = System.currentTimeMillis() + 60_000
        showResult("Sending alert to your guardians…", true)
        Thread {
            var ok = false
            for (pokusaj in 1..3) {
                ok = postSos()
                if (ok) break
                Thread.sleep(5000L * pokusaj)
            }
            showResult(
                if (ok) "Your guardians were alerted. Open LastWish and check in when you are safe."
                else "Could not reach the server. Call 112 if you need help!",
                false
            )
        }.start()
    }

    private fun postSos(): Boolean {
        val token = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getString("flutter.token", null)
        if (token.isNullOrEmpty()) return false
        return try {
            val body = JSONObject().put("reason", "fall")
            lastLocation()?.let { body.put("latitude", it.latitude).put("longitude", it.longitude) }
            val bm = getSystemService(BATTERY_SERVICE) as BatteryManager
            val level = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            if (level in 0..100) body.put("battery", level).put("charging", bm.isCharging)

            val c = URL("$API/sos").openConnection() as HttpURLConnection
            c.requestMethod = "POST"
            c.connectTimeout = 15000
            c.readTimeout = 20000
            c.doOutput = true
            c.setRequestProperty("Authorization", "Bearer $token")
            c.setRequestProperty("Accept", "application/json")
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = c.responseCode
            c.disconnect()
            code in 200..299
        } catch (e: Exception) {
            false
        }
    }

    private fun lastLocation(): Location? {
        val fine = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) return null
        return try {
            val lm = getSystemService(LOCATION_SERVICE) as LocationManager
            lm.getProviders(true).mapNotNull { p -> try { lm.getLastKnownLocation(p) } catch (_: SecurityException) { null } }
                .maxByOrNull { it.time }
        } catch (_: Exception) { null }
    }

    // ───────────── alarm (zvuk + vibracija) ─────────────

    private fun startVibration() {
        try {
            val pattern = longArrayOf(0, 800, 400)
            vibrator().vibrate(VibrationEffect.createWaveform(pattern, 0))
        } catch (_: Exception) {}
    }

    private fun startSound() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ringtone = RingtoneManager.getRingtone(this, uri)?.apply {
                audioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) isLooping = true
                play()
            }
        } catch (_: Exception) {}
    }

    private fun stopAlarm() {
        try { ringtone?.stop() } catch (_: Exception) {}
        ringtone = null
        try { vibrator().cancel() } catch (_: Exception) {}
    }

    private fun vibrator(): Vibrator =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            (getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        else @Suppress("DEPRECATION") (getSystemService(VIBRATOR_SERVICE) as Vibrator)

    // ───────────── obavijesti ─────────────

    private fun nm() = getSystemService(NOTIFICATION_SERVICE) as NotificationManager

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val m = nm()
        if (m.getNotificationChannel(CH_MONITOR) == null) {
            m.createNotificationChannel(NotificationChannel(CH_MONITOR, "Fall detection (running)", NotificationManager.IMPORTANCE_MIN).apply {
                description = "Shown while fall detection is on"
                setShowBadge(false)
            })
        }
        if (m.getNotificationChannel(CH_ALARM) == null) {
            m.createNotificationChannel(NotificationChannel(CH_ALARM, "Fall detected", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Countdown after a possible fall"
                setSound(null, null)        // zvuk pušta servis (alarm u petlji)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
            })
        }
    }

    private fun openApp(): PendingIntent {
        val i = (packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun action(a: String, req: Int): PendingIntent {
        val i = Intent(this, FallDetectionService::class.java).setAction(a)
        val f = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) PendingIntent.getForegroundService(this, req, i, f)
        else PendingIntent.getService(this, req, i, f)
    }

    private fun goForeground() {
        val n = NotificationCompat.Builder(this, CH_MONITOR)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Fall detection is on")
            .setContentText("If you fall, LastWish alerts your guardians unless you tap I'm OK.")
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setContentIntent(openApp())
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(ID_MONITOR, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH)
        } else {
            startForeground(ID_MONITOR, n)
        }
    }

    private fun showAlarm(left: Int) {
        val n = NotificationCompat.Builder(this, CH_ALARM)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Did you fall? Tap I'M OK")
            .setContentText("Alerting your guardians in $left s")
            .setStyle(NotificationCompat.BigTextStyle().bigText("A possible fall was detected. If you are fine, tap I'M OK. Otherwise your guardians get an alert with your location in $left seconds."))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setAutoCancel(false)
            .setColor(0xFFDC2626.toInt())
            .setContentIntent(openApp())
            .setFullScreenIntent(openApp(), true)
            .addAction(0, "I'M OK", action(ACTION_OK, 1))
            .addAction(0, "Send help now", action(ACTION_HELP, 2))
            .build()
        nm().notify(ID_ALARM, n)
    }

    private fun showResult(text: String, ongoing: Boolean) {
        val n = NotificationCompat.Builder(this, CH_ALARM)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Possible fall")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setOngoing(ongoing)
            .setAutoCancel(!ongoing)
            .setContentIntent(openApp())
            .build()
        nm().notify(ID_ALARM, n)
    }
}
