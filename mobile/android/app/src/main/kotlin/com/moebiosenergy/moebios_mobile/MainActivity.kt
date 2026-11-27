package com.moebiosenergy.moebios_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "moebios_alerts",
                "Alertas de energia",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Avisos importantes sobre a sua instalação de energia."
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }

        super.onCreate(savedInstanceState)
    }
}
