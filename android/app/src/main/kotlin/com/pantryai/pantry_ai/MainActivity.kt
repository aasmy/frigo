package com.pantryai.pantry_ai

import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.frigo.app/kitchen")
            .setMethodCallHandler { call, result ->
                if (call.method == "updateWidget" && call.arguments is String) {
                    UseSoonWidget.save(applicationContext, call.arguments as String)
                    result.success(null)
                } else if (call.method == "receiptDirectory") {
                    result.success(java.io.File(noBackupFilesDir, "receipts").absolutePath)
                } else if (call.method == "hasCamera") {
                    // Feature flags can outlive a disconnected camera. Never
                    // open the device or request camera access for this check.
                    val available = try {
                        getSystemService(CameraManager::class.java)?.cameraIdList?.isNotEmpty() == true
                    } catch (_: CameraAccessException) {
                        false
                    } catch (_: SecurityException) {
                        false
                    }
                    result.success(available)
                } else {
                    result.notImplemented()
                }
            }
    }
}
