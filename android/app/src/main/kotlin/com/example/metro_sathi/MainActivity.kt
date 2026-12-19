package com.example.metro_sathi

import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.AssetFileDescriptor
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.net.Uri
import android.nfc.NfcAdapter
import android.os.Build
import android.provider.MediaStore
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var launchChannel: MethodChannel? = null
    private var launchHandled = false
    private var pendingPick: MethodChannel.Result? = null
    private var pendingTurnOn: MethodChannel.Result? = null

    // The app's short sounds (assets/sounds), played only with the ringer on.
    private var soundChannel: MethodChannel? = null
    private var soundPool: SoundPool? = null
    private val soundIds = mutableMapOf<String, Int>()
    private val soundReady = mutableSetOf<Int>()
    private val soundWaiting = mutableSetOf<Int>()
    private val soundFiles = mutableMapOf<Int, AssetFileDescriptor>()
    private var ringerReceiver: BroadcastReceiver? = null

    /** Silent or vibrate: the app keeps quiet. */
    private fun ringerSilent(): Boolean {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return audio.ringerMode != AudioManager.RINGER_MODE_NORMAL
    }

    private fun pool(): SoundPool = soundPool ?: SoundPool.Builder()
        .setMaxStreams(4)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        .build()
        .also { p ->
            p.setOnLoadCompleteListener { pool, id, status ->
                soundFiles.remove(id)?.close()
                if (status == 0) {
                    soundReady.add(id)
                    if (soundWaiting.remove(id)) pool.play(id, 1f, 1f, 1, 0, 1f)
                }
            }
            soundPool = p
        }

    /** Plays assets/sounds/[name].wav; loads it the first time, and plays it once loaded. */
    private fun playSound(name: String) {
        if (ringerSilent()) return
        val pool = pool()
        val id = soundIds[name] ?: run {
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/sounds/$name.wav")
            val fd = assets.openFd(key)
            pool.load(fd, 1).also {
                soundIds[name] = it
                soundFiles[it] = fd
            }
        }
        if (id in soundReady) pool.play(id, 1f, 1f, 1, 0, 1f) else soundWaiting.add(id)
    }

    override fun onDestroy() {
        ringerReceiver?.let { unregisterReceiver(it) }
        ringerReceiver = null
        soundPool?.release()
        soundPool = null
        super.onDestroy()
    }

    @Deprecated("Deprecated in Android, still the simplest way for a one-off pick")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == TURN_ON_LOCATION) {
            pendingTurnOn?.success(resultCode == RESULT_OK)
            pendingTurnOn = null
            return
        }
        if (requestCode != PICK_TEXT) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val text = contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
            result.success(text)
        } catch (e: Exception) {
            result.error("read_failed", e.message, null)
        }
    }

    companion object {
        private const val PICK_TEXT = 4021
        private const val TURN_ON_LOCATION = 4022
    }

    /// A card held to the phone while the app is already open.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == NfcAdapter.ACTION_TECH_DISCOVERED) {
            launchChannel?.invokeMethod("cardTapped", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Was the app opened by holding a metro card to the phone? Answers once.
        launchChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "metro_sathi/launch").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "launchedByCard") {
                    val byCard = !launchHandled && intent?.action == NfcAdapter.ACTION_TECH_DISCOVERED
                    launchHandled = true
                    result.success(byCard)
                } else {
                    result.notImplemented()
                }
            }
        }
        // Android's own "Turn on location?" dialog: one tap switches it on,
        // without leaving the app. Answers whether location is now on.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "metro_sathi/location")
            .setMethodCallHandler { call, result ->
                if (call.method != "turnOn") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val request = LocationSettingsRequest.Builder()
                    .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000).build())
                    .setAlwaysShow(true)
                    .build()
                LocationServices.getSettingsClient(this).checkLocationSettings(request)
                    .addOnSuccessListener { result.success(true) }
                    .addOnFailureListener { e ->
                        if (e is ResolvableApiException) {
                            try {
                                pendingTurnOn?.success(false)
                                pendingTurnOn = result
                                e.startResolutionForResult(this, TURN_ON_LOCATION)
                            } catch (_: Exception) {
                                pendingTurnOn = null
                                result.error("no_dialog", e.message, null)
                            }
                        } else {
                            result.error("no_dialog", e.message, null)
                        }
                    }
            }
        // Short sounds, and the ringer: the app asks whether the phone is on
        // silent, and hears when that changes, so Live's trains fall quiet too.
        soundChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "metro_sathi/sound").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "play" -> {
                        try {
                            call.argument<String>("name")?.let { playSound(it) }
                        } catch (_: Exception) {
                            // A missing or unreadable sound just isn't heard.
                        }
                        result.success(null)
                    }
                    "silent" -> result.success(ringerSilent())
                    else -> result.notImplemented()
                }
            }
        }
        if (ringerReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    soundChannel?.invokeMethod("silentChanged", ringerSilent())
                }
            }
            val filter = IntentFilter(AudioManager.RINGER_MODE_CHANGED_ACTION)
            if (Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            else registerReceiver(receiver, filter)
            ringerReceiver = receiver
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "metro_sathi/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Writes a PDF to the shared Downloads folder (Android 10+, no permission needed).
                    "saveToDownloads" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.error("unsupported", "Saving needs Android 10 or newer", null)
                            return@setMethodCallHandler
                        }
                        val name = call.argument<String>("name")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (name == null || bytes == null) {
                            result.error("bad_args", "Missing file name or content", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val values = ContentValues().apply {
                                put(MediaStore.Downloads.DISPLAY_NAME, name)
                                put(MediaStore.Downloads.MIME_TYPE, call.argument<String>("mime") ?: "application/pdf")
                                put(MediaStore.Downloads.IS_PENDING, 1)
                            }
                            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                ?: throw IllegalStateException("the phone did not create the file")
                            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                                ?: throw IllegalStateException("the file could not be opened")
                            values.clear()
                            values.put(MediaStore.Downloads.IS_PENDING, 0)
                            contentResolver.update(uri, values, null, null)
                            result.success(uri.toString())
                        } catch (e: Exception) {
                            result.error("save_failed", e.message, null)
                        }
                    }
                    // Opens a saved PDF in whatever PDF viewer the phone has.
                    "openPdf" -> {
                        val uri = call.argument<String>("uri")
                        if (uri == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(Intent.ACTION_VIEW)
                            .setDataAndType(Uri.parse(uri), "application/pdf")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        try {
                            startActivity(intent)
                            result.success(true)
                        } catch (e: ActivityNotFoundException) {
                            result.success(false)
                        }
                    }
                    // Lets the rider choose a backup file; answers with its text, or null.
                    "pickTextFile" -> {
                        pendingPick?.success(null)
                        pendingPick = result
                        val pick = Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("*/*")
                            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
                        try {
                            startActivityForResult(pick, PICK_TEXT)
                        } catch (e: ActivityNotFoundException) {
                            pendingPick = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
