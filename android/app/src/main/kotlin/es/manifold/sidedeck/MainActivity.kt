package es.manifold.sidedeck

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var usbHotplug: UsbHotplug? = null
    private var nowPlaying: NowPlaying? = null
    // Ableton Link finds other apps with multicast packets; Android drops those
    // unless a multicast lock is held. Held only while Link is switched on.
    private var linkLock: WifiManager.MulticastLock? = null

    private fun setLinkMulticast(on: Boolean): Boolean {
        return try {
            if (on) {
                if (linkLock == null) {
                    val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                    linkLock = wm.createMulticastLock("beatdeck-link").apply { setReferenceCounted(false) }
                }
                linkLock?.acquire()
            } else {
                linkLock?.let { if (it.isHeld) it.release() }
            }
            true
        } catch (e: Exception) {
            Log.w("BeatDeck", "Link multicast lock failed: $e")
            false
        }
    }

    private var launchRoute: String? = null
    private var preview: android.media.MediaPlayer? = null
    private val previewHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var previewStop: Runnable? = null

    private fun stopPreview() {
        previewStop?.let { previewHandler.removeCallbacks(it) }
        previewStop = null
        preview?.let { runCatching { it.stop() }; runCatching { it.release() } }
        preview = null
    }

    private fun noteRoute(i: Intent?) {
        i?.getStringExtra("open")?.let { launchRoute = it; i.removeExtra("open") }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        noteRoute(intent)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        noteRoute(intent)
        keepScreenOn()
    }

    override fun onResume() {
        super.onResume()
        keepScreenOn()
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        keepScreenOn()
    }

    private fun keepScreenOn() {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.decorView.keepScreenOn = true
        findViewById<android.view.View>(android.R.id.content)?.keepScreenOn = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // The home screen widget's blend reaches the player through this.
        val blend = MethodChannel(messenger, "beatdeck/blend")
        BlendWidget.position = 4
        BlendWidget.send = { level -> blend.invokeMethod("blend", level) }
        BlendWidget.redraw(applicationContext)
        MethodChannel(messenger, "sidedeck/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "linkMulticast" -> result.success(setLinkMulticast(call.argument<Boolean>("on") ?: false))
                    "takeLaunchRoute" -> {
                        val r = launchRoute
                        launchRoute = null
                        result.success(r)
                    }
                    "usbOutputDevice" -> result.success(findUsbOutput(this))
                    "startUsbPlayback" -> {
                        val handle = (call.argument<Number>("handle") ?: 0).toLong()
                        val deviceId = call.argument<Int>("deviceId") ?: 0
                        val channels = call.argument<Int>("channels") ?: 4
                        result.success(UsbPlayer.start(this, handle, deviceId, channels))
                    }
                    // Ringing or talking, on the phone or in a calling app.
                    "inCall" -> {
                        val mode = (getSystemService(AUDIO_SERVICE) as android.media.AudioManager).mode
                        result.success(mode == android.media.AudioManager.MODE_RINGTONE ||
                            mode == android.media.AudioManager.MODE_IN_CALL ||
                            mode == android.media.AudioManager.MODE_IN_COMMUNICATION)
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        try {
                            val i = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "openAppByName" -> {
                        val name = call.argument<String>("name") ?: ""
                        result.success(openAppByName(name))
                    }
                    "setBrightness" -> {
                        // -1 follows the phone's own brightness.
                        val v = (call.argument<Double>("value") ?: -1.0).toFloat()
                        runOnUiThread {
                            val lp = window.attributes
                            lp.screenBrightness = if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else v
                            window.attributes = lp
                        }
                        result.success(null)
                    }
                    "stopUsbPlayback" -> {
                        UsbPlayer.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "beatdeck/preview")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> {
                        try {
                            stopPreview()
                            val mp = android.media.MediaPlayer()
                            val path = call.argument<String>("path") ?: ""
                            mp.setDataSource(path)
                            preview = mp
                            val begin = {
                                val start = (call.argument<Number>("startMs") ?: 0).toInt().coerceIn(0, maxOf(0, mp.duration - 1000))
                                mp.seekTo(start)
                                mp.start()
                                val len = (call.argument<Number>("lenMs") ?: 30000).toLong()
                                previewStop = Runnable { stopPreview() }
                                previewHandler.postDelayed(previewStop!!, len)
                                result.success(true)
                            }
                            if (path.startsWith("http")) {
                                // A web stream: load it without holding up the screen.
                                mp.setOnPreparedListener { begin() }
                                mp.setOnErrorListener { _, what, _ ->
                                    stopPreview()
                                    result.error("preview", "stream error $what", null)
                                    true
                                }
                                mp.prepareAsync()
                            } else {
                                mp.prepare()
                                begin()
                            }
                        } catch (e: Exception) {
                            stopPreview()
                            result.error("preview", e.toString(), null)
                        }
                    }
                    "stop" -> {
                        stopPreview()
                        result.success(null)
                    }
                    "pause" -> {
                        runCatching { preview?.pause() }
                        result.success(null)
                    }
                    "resume" -> {
                        runCatching { preview?.start() }
                        result.success(null)
                    }
                    "seek" -> {
                        runCatching { preview?.seekTo((call.argument<Number>("ms") ?: 0).toInt()) }
                        result.success(null)
                    }
                    // Where a long stream has got to; null once it is over.
                    "state" -> result.success(preview?.let { mp ->
                        runCatching {
                            mapOf("pos" to mp.currentPosition, "dur" to mp.duration, "playing" to mp.isPlaying)
                        }.getOrNull()
                    })
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "beatdeck/projector")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Names of the second screens that are connected right now.
                    "displays" -> result.success(ProjectorPresentation.displays(this).map { it.name })
                    "start" -> result.success(ProjectorPresentation.start(this))
                    "stop" -> {
                        ProjectorPresentation.stop()
                        result.success(null)
                    }
                    "active" -> result.success(ProjectorPresentation.active())
                    "js" -> {
                        ProjectorPresentation.js(call.argument<String>("code") ?: "")
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "beatdeck/shazam_m")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enabled" -> {
                        val flat = android.provider.Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                        result.success(flat.contains(packageName))
                    }
                    "openSettings" -> {
                        try {
                            startActivity(android.content.Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS").addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
                            result.success(true)
                        } catch (e: Exception) { result.success(false) }
                    }
                    "drain" -> result.success(ShazamBridge.drain(this))
                    else -> result.notImplemented()
                }
            }
        EventChannel(messenger, "beatdeck/shazam").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { ShazamBridge.sink = events }
            override fun onCancel(arguments: Any?) { ShazamBridge.sink = null }
        })
        nowPlaying = NowPlaying(this, messenger)
        val hotplug = UsbHotplug(this)
        usbHotplug = hotplug
        EventChannel(messenger, "sidedeck/usb").setStreamHandler(hotplug)
    }

    override fun onDestroy() {
        BlendWidget.send = null
        BlendWidget.position = 4
        BlendWidget.redraw(applicationContext)
        stopPreview()
        nowPlaying?.release()
        nowPlaying = null
        usbHotplug?.stop()
        usbHotplug = null
        ProjectorPresentation.stop()
        UsbPlayer.stop()
        super.onDestroy()
        // Closing the app (swiped away or backed out) must stop the music. The
        // Shazam notification listener keeps the process alive, and with it the
        // audio engine, so end the process unless this is only a rotation or
        // similar restart. The system re-binds the listener by itself.
        if (!isChangingConfigurations) {
            android.os.Process.killProcess(android.os.Process.myPid())
        }
    }

    /** Opens an installed app whose launcher name matches [name] (case-insensitive). */
    private fun openAppByName(name: String): Boolean {
        if (name.isBlank()) return false
        val pm = packageManager
        val main = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val apps = pm.queryIntentActivities(main, 0)
        val hit = apps.firstOrNull { it.loadLabel(pm).toString().equals(name, ignoreCase = true) }
            ?: apps.firstOrNull { it.loadLabel(pm).toString().contains(name, ignoreCase = true) }
            ?: return false
        val launch = pm.getLaunchIntentForPackage(hit.activityInfo.packageName) ?: return false
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(launch)
        return true
    }

    /** Android 14+ reports the configurations a USB output stream can be opened with. */
    private fun mixerAttributesOf(am: AudioManager, device: AudioDeviceInfo): String {
        if (Build.VERSION.SDK_INT < 34) return ""
        return try {
            am.getSupportedMixerAttributes(device).joinToString("; ") {
                "${it.format.channelCount}ch enc=${it.format.encoding} sr=${it.format.sampleRate}"
            }
        } catch (_: Exception) {
            ""
        }
    }

    private fun findUsbOutput(context: Context): Map<String, Any> {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Log.isLoggable("sidedeck", Log.DEBUG)) {
            for (d in am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                Log.d(
                    "sidedeck",
                    "audio out id=${d.id} type=${d.type} name=${d.productName} " +
                        "maxCh=${UsbDevices.maxChannels(am, d)} " +
                        "counts=[${d.channelCounts.joinToString()}] " +
                        "indexMasks=[${d.channelIndexMasks.joinToString { "0x" + Integer.toHexString(it) }}] " +
                        "rates=[${d.sampleRates.joinToString()}] usb=${UsbDevices.isUsbOutput(d)} " +
                        "mixer=[${mixerAttributesOf(am, d)}]",
                )
            }
        }
        val best = UsbDevices.findBest(am)
        return mapOf(
            "id" to (best?.first?.id ?: 0),
            "channels" to (best?.second ?: 0),
            "name" to (best?.first?.productName?.toString() ?: ""),
        )
    }
}
