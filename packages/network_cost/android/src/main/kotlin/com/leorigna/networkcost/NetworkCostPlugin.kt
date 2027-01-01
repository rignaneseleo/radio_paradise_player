package com.leorigna.networkcost

import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Reports whether the connection is metered, roaming or limited by Data Saver.
 *
 * It is a plugin, not part of the activity, so it also works when a headset or
 * the car starts playback without a screen.
 */
class NetworkCostPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var context: Context
    private lateinit var connectivity: ConnectivityManager
    private lateinit var channel: MethodChannel
    private val main = Handler(Looper.getMainLooper())

    /** Kept while there is no connection, so a short gap changes nothing. */
    private var metered = false
    private var roaming = false
    private var reported: Map<String, Any>? = null

    private val networks = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            read(capabilities)
            report()
        }
    }

    private val dataSaver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = report()
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        channel = MethodChannel(binding.binaryMessenger, "network_cost")
        channel.setMethodCallHandler(this)
        connectivity.getNetworkCapabilities(connectivity.activeNetwork)?.let(::read)
        connectivity.registerDefaultNetworkCallback(networks, main)
        // A system broadcast, which needs no export flag.
        context.registerReceiver(
            dataSaver,
            IntentFilter(ConnectivityManager.ACTION_RESTRICT_BACKGROUND_CHANGED),
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        connectivity.unregisterNetworkCallback(networks)
        context.unregisterReceiver(dataSaver)
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status().also { reported = it })
            "openDataSettings" -> {
                openDataSettings()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun read(capabilities: NetworkCapabilities) {
        metered = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        roaming = if (Build.VERSION.SDK_INT >= 28) {
            !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)
        } else {
            @Suppress("DEPRECATION")
            connectivity.activeNetworkInfo?.isRoaming == true
        }
    }

    private fun status(): Map<String, Any> = mapOf(
        "metered" to metered,
        "roaming" to roaming,
        // "Whitelisted" means the listener gave this app unrestricted data.
        "dataSaver" to (connectivity.restrictBackgroundStatus ==
            ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED),
    )

    /** Android calls back for every change in signal strength, so only pass on what matters. */
    private fun report() {
        val now = status()
        if (now == reported) return
        reported = now
        channel.invokeMethod("changed", now)
    }

    private fun openDataSettings() {
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS,
                    Uri.fromParts("package", context.packageName, null),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: ActivityNotFoundException) {
            // Some phones leave this page out.
        }
    }
}
