package com.leorigna.bitperfect

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Asks Android to pass the player's 44.1 kHz, 16-bit stereo straight to a USB DAC,
 * without mixing, resampling or volume changes.
 *
 * It is a plugin, not part of the activity, so it also works when a headset or
 * the car starts playback without a screen.
 */
class BitPerfectPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var audio: AudioManager
    private lateinit var channel: MethodChannel
    private val main = Handler(Looper.getMainLooper())
    private var wanted = false

    /** Must match what the player uses: Android compares these. */
    private val media = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = onDevicesChanged()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = onDevicesChanged()
    }

    private val report = Runnable {
        channel.invokeMethod("changed", status())
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        audio = binding.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        channel = MethodChannel(binding.binaryMessenger, "bit_perfect")
        channel.setMethodCallHandler(this)
        audio.registerAudioDeviceCallback(devices, main)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        audio.unregisterAudioDeviceCallback(devices)
        main.removeCallbacks(report)
        channel.setMethodCallHandler(null)
        wanted = false
        apply()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "request" -> {
                wanted = call.arguments == true
                apply()
                result.success(status())
            }
            "output" -> result.success(status())
            else -> result.notImplemented()
        }
    }

    private fun onDevicesChanged() {
        apply()
        // Routing settles a moment after the device shows up.
        main.removeCallbacks(report)
        main.postDelayed(report, 500)
    }

    private fun apply() {
        if (Build.VERSION.SDK_INT < 34) return
        for (usb in outputs().filter { kind(it) == "usb" }) {
            try {
                val current = audio.getPreferredMixerAttributes(media, usb)
                val target = if (wanted) untouched(usb) else null
                if (target == current) continue
                val ok = if (target != null) {
                    audio.setPreferredMixerAttributes(media, usb, target)
                } else {
                    audio.clearPreferredMixerAttributes(media, usb)
                }
                Log.i(TAG, "${usb.productName}: bit-perfect ${target != null}, accepted $ok")
            } catch (e: RuntimeException) {
                // Some vendor builds throw here. Normal playback still works.
                Log.w(TAG, "Bit-perfect request failed", e)
            }
        }
    }

    private fun status(): Map<String, Any> {
        val device = current()
        val usb = device?.takeIf { kind(it) == "usb" }
        var offered = false
        var active = false
        if (Build.VERSION.SDK_INT >= 34 && usb != null) {
            try {
                offered = untouched(usb) != null
                active = audio.getPreferredMixerAttributes(media, usb)?.mixerBehavior ==
                    AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
            } catch (e: RuntimeException) {
                Log.w(TAG, "Could not read the USB output", e)
            }
        }
        return mapOf(
            "kind" to (device?.let(::kind) ?: "other"),
            "name" to (device?.productName?.toString()?.trim() ?: ""),
            "supported" to (Build.VERSION.SDK_INT >= 34),
            "offered" to offered,
            "active" to active,
        )
    }

    /** The bit-perfect mode that equals the station's FLAC, if this DAC has it. */
    @RequiresApi(34)
    private fun untouched(usb: AudioDeviceInfo): AudioMixerAttributes? =
        audio.getSupportedMixerAttributes(usb).firstOrNull {
            it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT &&
                it.format.encoding == AudioFormat.ENCODING_PCM_16BIT &&
                it.format.sampleRate == 44100 &&
                it.format.channelMask == AudioFormat.CHANNEL_OUT_STEREO
        }

    private fun outputs() = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)

    /** The device that music plays on now. */
    private fun current(): AudioDeviceInfo? {
        if (Build.VERSION.SDK_INT >= 33) {
            audio.getAudioDevicesForAttributes(media).firstOrNull()?.let { return it }
        }
        val all = outputs()
        return listOf("bluetooth", "usb", "wired", "speaker").firstNotNullOfOrNull { k ->
            all.firstOrNull { kind(it) == k }
        }
    }

    private fun kind(device: AudioDeviceInfo) = when (device.type) {
        AudioDeviceInfo.TYPE_USB_DEVICE,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        AudioDeviceInfo.TYPE_BLE_HEADSET,
        AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_HEARING_AID -> "bluetooth"
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_LINE_ANALOG -> "wired"
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
        else -> "other"
    }

    private companion object {
        const val TAG = "BitPerfect"
    }
}
