package com.onclick.lastwish

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Nakon paljenja mobitela ili nadogradnje aplikacije ponovno pokreni detekciju pada ako je uključena. */
class FallBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!FallDetectionService.enabled(context)) return
        try {
            FallDetectionService.start(context)
        } catch (_: Exception) {
            // neki proizvođači ne daju pokretanje iz pozadine; pokrenut će se kod sljedećeg otvaranja aplikacije
        }
    }
}
