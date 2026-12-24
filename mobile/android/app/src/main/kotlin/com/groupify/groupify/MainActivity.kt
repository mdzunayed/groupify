package com.groupify.groupify

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingNotificationAnswer: MethodChannel.Result? = null
    private var pendingMicrophoneAnswer: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannels()
        // Android 13 and later ask before an app shows notifications, including the one that says the location is being
        // shared while Groupify is in the background (ADR-080). Sharing works without it; the notification is then hidden.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "groupify/notifications").setMethodCallHandler { call, result ->
            if (call.method != "request") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                result.success(true)
                return@setMethodCallHandler
            }
            if (pendingNotificationAnswer != null) {
                result.success(false)
                return@setMethodCallHandler
            }
            pendingNotificationAnswer = result
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST)
        }
        // Push-to-talk asks for the microphone when the rider first taps to talk (ADR-084), never before.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "groupify/microphone").setMethodCallHandler { call, result ->
            if (call.method != "request") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                result.success(true)
                return@setMethodCallHandler
            }
            if (pendingMicrophoneAnswer != null) {
                result.success(false)
                return@setMethodCallHandler
            }
            pendingMicrophoneAnswer = result
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE_REQUEST)
        }
    }

    /**
     * The channels the backend names in its notifications (ADR-083), so riders can silence chat without silencing SOS.
     * Creating a channel that exists changes nothing.
     */
    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannels(listOf(
            NotificationChannel("sos", "SOS alerts", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "A rider on your ride needs help."
            },
            NotificationChannel("rides", "Rides", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "A ride in your community has started."
            },
            NotificationChannel("chat", "Ride chat", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "New messages on a ride you are on."
            },
        ))
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_REQUEST) {
            pendingNotificationAnswer?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingNotificationAnswer = null
        }
        if (requestCode == MICROPHONE_REQUEST) {
            pendingMicrophoneAnswer?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingMicrophoneAnswer = null
        }
    }

    companion object {
        private const val NOTIFICATION_REQUEST = 4801
        private const val MICROPHONE_REQUEST = 4802
    }
}
