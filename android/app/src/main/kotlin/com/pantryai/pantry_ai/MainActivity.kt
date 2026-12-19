package com.pantryai.pantry_ai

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
                } else {
                    result.notImplemented()
                }
            }
    }
}
