package com.onclick.lastwish

import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Algoritam detekcije pada (v2), isti za stvarnu detekciju i za testno mjerenje.
 *
 * 1. Padanje: |a| < 0,65 g bilo kad u zadnjoj 1 s prije udarca. Stvarni pad naprijed (mjerenje
 *    18.12.2026, Honor, mob u džepu) nije čisti slobodni pad: ~1 s 0,7–0,9 g, ispod 0,6 g samo 50 ms.
 * 2. Udarac: |a| > 2,5 g unutar 1 s nakon padanja, ili sam > 5 g (pad na madrac je bio 6,5 g).
 * 3. Prvih 1,5 s nakon udarca se preskače (odbijanje, kotrljanje), pa 1,5–4,5 s mora mirovati.
 * 4. Pad = mirovanje + (promjena položaja mobitela ≥ 35° ILI udarac ≥ 3,5 g).
 *    Mobitel u džepu se pri padu okrene; mobitel podignut i spušten na stol ostane isti.
 */
class FallAlgo {

    companion object {
        const val G = 9.81f
        const val LOW = 0.65f * G
        const val IMPACT = 2.5f * G
        const val IMPACT_WINDOW_NS = 1_000_000_000L
        const val HARD_IMPACT = 5.0f * G
        const val SKIP_NS = 1_500_000_000L
        const val STILL_END_NS = 4_500_000_000L
        const val STILL_SD = 0.8          // osoba na madracu diše i miče se (izmjereno 0,58)
        const val MIN_ANGLE = 35.0
        const val STRONG_IMPACT = 3.5f * G
    }

    class Event(
        val ffMs: Int, val ffMinG: Double, val peakG: Double, val gapMs: Int,
        val stillSd: Double, val stillAvgG: Double, val angle: Double, val stillN: Int,
        val trigger: Boolean, val reason: String, val atMs: Long,
    ) {
        fun json(): JSONObject = JSONObject()
            .put("at_ms", atMs).put("ff_ms", ffMs).put("ff_min_g", r(ffMinG)).put("peak_g", r(peakG))
            .put("gap_ms", gapMs).put("still_sd", r(stillSd)).put("still_avg_g", r(stillAvgG))
            .put("angle", r(angle)).put("still_n", stillN).put("trigger", trigger).put("reason", reason)

        private fun r(d: Double) = Math.round(d * 100) / 100.0
    }

    // položaj mobitela dok miruje (niskopropusni filtar), za usporedbu prije/poslije
    private var stable: FloatArray? = null

    private var lowNs = 0L             // zadnji uzorak ispod LOW
    private var lowFirstNs = 0L        // početak niza "padanja" (za trajanje)
    private var lowMin = 99f
    private var lowVec: FloatArray? = null
    private var ffDur = 0L
    private var ffMinKept = 99f
    private var preVec: FloatArray? = null

    /** Vrijeme udarca (ns), 0 = nema kandidata. */
    var impactNs = 0L
        private set
    private var peak = 0f
    private var gapNs = -1L

    private var sx = 0.0; private var sy = 0.0; private var sz = 0.0
    private var sm = 0.0; private var smm = 0.0; private var n = 0

    fun reset() {
        lowNs = 0; lowFirstNs = 0; impactNs = 0; lowVec = null; preVec = null
    }

    /** Vraća procijenjeni događaj kad završi mjerenje mirovanja nakon udarca, inače null. */
    fun feed(t: Long, x: Float, y: Float, z: Float, t0: Long = 0L): Event? {
        val m = sqrt(x * x + y * y + z * z)

        if (impactNs == 0L) {
            if (abs(m - G) < 0.12f * G) {
                val s = stable
                stable = if (s == null) floatArrayOf(x, y, z)
                else floatArrayOf(s[0] + 0.1f * (x - s[0]), s[1] + 0.1f * (y - s[1]), s[2] + 0.1f * (z - s[2]))
            }
            if (m < LOW) {
                // novi niz padanja: zapamti položaj prije njega
                if (lowNs == 0L || t - lowNs > IMPACT_WINDOW_NS) { lowFirstNs = t; lowMin = m; lowVec = stable?.copyOf() }
                lowNs = t
                lowMin = min(lowMin, m)
            }
            val afterFf = lowNs > 0 && t - lowNs < IMPACT_WINDOW_NS
            if ((m > IMPACT && afterFf) || m > HARD_IMPACT) {
                impactNs = t
                peak = m
                if (afterFf) {
                    gapNs = t - lowNs; ffDur = lowNs - lowFirstNs; ffMinKept = lowMin; preVec = lowVec ?: stable?.copyOf()
                } else {
                    gapNs = -1; ffDur = 0; ffMinKept = m; preVec = stable?.copyOf()
                }
                sx = 0.0; sy = 0.0; sz = 0.0; sm = 0.0; smm = 0.0; n = 0
            }
            return null
        }

        val dt = t - impactNs
        if (dt < SKIP_NS) { peak = max(peak, m); return null }
        if (dt < STILL_END_NS) {
            sx += x; sy += y; sz += z; sm += m; smm += m * m; n++
            return null
        }

        // procjena
        val avg = if (n > 0) sm / n else 0.0
        val sd = if (n > 0) sqrt((smm / n - avg * avg).coerceAtLeast(0.0)) else 99.0
        val angle = angleBetween(preVec, if (n > 0) floatArrayOf((sx / n).toFloat(), (sy / n).toFloat(), (sz / n).toFloat()) else null)
        val still = n >= 20 && sd < STILL_SD && avg > 0.8 * G && avg < 1.2 * G
        val turned = angle >= MIN_ANGLE
        val strong = peak >= STRONG_IMPACT
        val trigger = still && (turned || strong)
        val reason = when {
            n < 20 -> "premalo uzoraka nakon udarca"
            !still -> "nije mirovao nakon udarca (sd ${"%.2f".format(sd)})"
            !turned && !strong -> "položaj se nije promijenio (${angle.toInt()}°) i udarac slab"
            else -> "PAD"
        }
        val ev = Event(
            ffMs = (ffDur / 1_000_000).toInt(), ffMinG = (ffMinKept / G).toDouble(), peakG = (peak / G).toDouble(),
            gapMs = if (gapNs < 0) -1 else (gapNs / 1_000_000).toInt(), stillSd = sd, stillAvgG = avg / G,
            angle = angle, stillN = n, trigger = trigger, reason = reason, atMs = (impactNs - t0) / 1_000_000,
        )
        impactNs = 0; lowNs = 0
        return ev
    }

    private fun angleBetween(a: FloatArray?, b: FloatArray?): Double {
        if (a == null || b == null) return -1.0
        val la = sqrt((a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).toDouble())
        val lb = sqrt((b[0] * b[0] + b[1] * b[1] + b[2] * b[2]).toDouble())
        if (la < 1 || lb < 1) return -1.0
        val c = ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / (la * lb)).coerceIn(-1.0, 1.0)
        return Math.toDegrees(acos(c))
    }
}
