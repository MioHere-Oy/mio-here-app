package org.ihere.ihere_app

import android.app.Application
import android.app.UiModeManager
import android.os.Build

class MioHereApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // MioHere's current design has one light palette. This setting applies
        // only to this app, never the user's device-wide dark-mode preference.
        if (Build.VERSION.SDK_INT >= 31) {
            runCatching { getSystemService(UiModeManager::class.java)?.setApplicationNightMode(UiModeManager.MODE_NIGHT_NO) }
        }
    }
}
