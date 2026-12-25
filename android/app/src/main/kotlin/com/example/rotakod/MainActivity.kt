package com.example.rotakod

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var bildirim: BildirimKanali? = null

    override fun onResume() {
        super.onResume()
        bildirim?.onPlanda(true)
    }

    override fun onPause() {
        bildirim?.onPlanda(false)
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bildirim = BildirimKanali(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "filerp/barcode_device")
            .setMethodCallHandler { call, result ->
                if (call.method == "getIdentity") {
                    result.success(listOf(Build.MANUFACTURER, Build.BRAND, Build.MODEL))
                } else {
                    result.notImplemented()
                }
            }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            TerminalBarcodeInputFactory.viewType,
            TerminalBarcodeInputFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
    }
}
