package com.localvault.localvault

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.localvault/multicast"
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquireMulticastLock" -> {
                        try {
                            val wifiManager = applicationContext.getSystemService(
                                Context.WIFI_SERVICE
                            ) as? WifiManager
                            if (multicastLock == null) {
                                multicastLock = wifiManager?.createMulticastLock("localvault_mdns")
                                multicastLock?.setReferenceCounted(false)
                            }
                            if (multicastLock?.isHeld == false) {
                                multicastLock?.acquire()
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("MULTICAST_ERROR", e.message, null)
                        }
                    }

                    "releaseMulticastLock" -> {
                        try {
                            if (multicastLock?.isHeld == true) {
                                multicastLock?.release()
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("MULTICAST_ERROR", e.message, null)
                        }
                    }

                    "getDeviceName" -> {
                        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
                        val model = Build.MODEL?.trim().orEmpty()
                        val name = when {
                            model.isEmpty() -> manufacturer.ifEmpty { "Android Phone" }
                            manufacturer.isEmpty() || model.lowercase().startsWith(manufacturer.lowercase()) -> model
                            else -> "${manufacturer.replaceFirstChar { it.uppercase() }} $model"
                        }
                        result.success(name)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
