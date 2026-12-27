package com.chessanalyzer.chess_analyzer

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.chessanalyzer/analysis_service"
        private const val REQ_POST_NOTIFICATIONS = 9001
    }

    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        methodChannel = channel

        AnalysisForegroundService.onCancelRequested = {
            channel.invokeMethod("onCancelRequested", null)
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    requestNotificationPermissionIfNeeded()
                    val intent = Intent(this, AnalysisForegroundService::class.java).apply {
                        action = AnalysisForegroundService.ACTION_START
                        putExtra(
                            AnalysisForegroundService.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Chess Analyzer"
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_BODY,
                            call.argument<String>("body") ?: "Analyzing game..."
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_CURRENT,
                            call.argument<Int>("current") ?: 0
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_MAX,
                            call.argument<Int>("max") ?: 0
                        )
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("START_FAILED", e.message, null)
                    }
                }
                "updateProgress" -> {
                    val intent = Intent(this, AnalysisForegroundService::class.java).apply {
                        action = AnalysisForegroundService.ACTION_UPDATE
                        putExtra(
                            AnalysisForegroundService.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Chess Analyzer"
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_BODY,
                            call.argument<String>("body") ?: "Analyzing game..."
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_CURRENT,
                            call.argument<Int>("current") ?: 0
                        )
                        putExtra(
                            AnalysisForegroundService.EXTRA_MAX,
                            call.argument<Int>("max") ?: 0
                        )
                    }
                    try {
                        startService(intent)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                }
                "stop" -> {
                    val intent = Intent(this, AnalysisForegroundService::class.java).apply {
                        action = AnalysisForegroundService.ACTION_STOP
                    }
                    try {
                        startService(intent)
                    } catch (_: Throwable) {
                        stopService(Intent(this, AnalysisForegroundService::class.java))
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        AnalysisForegroundService.onCancelRequested = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        super.onDestroy()
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_POST_NOTIFICATIONS
                )
            }
        }
    }
}
