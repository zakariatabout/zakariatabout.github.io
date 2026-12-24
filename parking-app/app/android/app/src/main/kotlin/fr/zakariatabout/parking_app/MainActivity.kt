package fr.zakariatabout.parking_app

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Bundle
import android.view.Surface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.atan2

class MainActivity : FlutterActivity() {
    /**
     * Ce qu'on demande d'un appui long sur l'icône de l'app
     * (`lib/services/launch_requests.dart`).
     *
     * Canal `parkradar/launch` :
     *  - `take` → la demande qui a ouvert l'app, une seule fois ;
     *  - `offer` [{ id, title }] → raccourcis de l'icône ;
     *  - `ask`, envoyé à Flutter : une demande reçue app ouverte.
     */
    private var launches: MethodChannel? = null
    private var pending: String? = null

    /** Vrai une fois que Flutter a pris la première demande : il écoute. */
    private var isHeard = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Rouverte par Android, ou depuis les apps récentes, l'app ne rejoue pas
        // la demande qui l'avait ouverte : la voiture serait notée ailleurs.
        val flags = intent?.flags ?: 0
        val isFromHistory = (flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState != null || isFromHistory) intent?.removeExtra(REQUEST)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "parkradar/compass").setStreamHandler(Compass(this))
        // `lib/services/share_sheet.dart` : `share` { text, title } → Boolean,
        // faux si la feuille de partage n'a pas pu s'ouvrir.
        MethodChannel(messenger, "parkradar/share").setMethodCallHandler { call, result ->
            when (call.method) {
                "share" -> result.success(share(call.argument("text"), call.argument("title")))
                else -> result.notImplemented()
            }
        }
        // `lib/services/live_status.dart` : `allow`, au premier trajet.
        MethodChannel(messenger, "parkradar/live").setMethodCallHandler { call, result ->
            when (call.method) {
                "allow" -> askToNotify(result)
                else -> result.notImplemented()
            }
        }
        pending = requestOf(intent)
        isHeard = false
        launches = MethodChannel(messenger, "parkradar/launch").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        isHeard = true
                        result.success(pending)
                        pending = null
                    }
                    "offer" -> {
                        offer(call.arguments as? List<*> ?: emptyList<Any>())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val request = requestOf(intent) ?: return
        if (isHeard) launches?.invokeMethod("ask", request) else pending = request
    }

    /** Lue une fois : tourner le téléphone ne redemande rien. */
    private fun requestOf(intent: Intent?): String? {
        if (intent == null) return null
        val request = intent.getStringExtra(REQUEST)
        intent.removeExtra(REQUEST)
        return request
    }

    /** Qui attend la réponse à [askToNotify]. */
    private var notifier: MethodChannel.Result? = null

    /**
     * Android 13 cache sans cela la notification du trajet. Un refus suffit.
     * Répond vrai si l'accord vient d'être donné.
     */
    private fun askToNotify(result: MethodChannel.Result) {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (notifier != null ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED ||
            shouldShowRequestPermissionRationale(permission)
        ) {
            result.success(false)
            return
        }
        notifier = result
        requestPermissions(arrayOf(permission), NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATIONS) return
        notifier?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        notifier = null
    }

    private fun share(text: String?, title: String?): Boolean {
        val message = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TEXT, text ?: return false)
            .putExtra(Intent.EXTRA_SUBJECT, title)
        return try {
            startActivity(Intent.createChooser(message, title))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private fun offer(items: List<*>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val manager = getSystemService(ShortcutManager::class.java) ?: return
        manager.dynamicShortcuts = items
            .mapNotNull { it as? Map<*, *> }
            .take(manager.maxShortcutCountPerActivity)
            .mapNotNull { item ->
                val id = item["id"] as? String ?: return@mapNotNull null
                val title = item["title"] as? String ?: return@mapNotNull null
                val picture = when (id) {
                    "car" -> R.drawable.shortcut_car
                    "park" -> R.drawable.shortcut_park
                    "home" -> R.drawable.shortcut_home
                    "work" -> R.drawable.shortcut_work
                    else -> R.drawable.shortcut_around
                }
                ShortcutInfo.Builder(this, id)
                    .setShortLabel(title)
                    .setIcon(Icon.createWithResource(this, picture))
                    .setIntent(
                        Intent(this, MainActivity::class.java)
                            .setAction(Intent.ACTION_MAIN)
                            .putExtra(REQUEST, id),
                    )
                    .build()
            }
    }

    private companion object {
        const val REQUEST = "parkradar.request"
        const val NOTIFICATIONS = 7301
    }
}

/**
 * Boussole de la marche à pied (`lib/services/compass_native.dart`).
 *
 * Canal d'événements `parkradar/compass` : direction du haut de l'écran, en
 * degrés depuis le nord. Il se tait sans boussole, ou quand elle doute d'elle.
 * Rien n'est gardé ni envoyé.
 */
private class Compass(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var events: EventChannel.EventSink? = null

    /** Écart, à cet endroit, entre le nord des aimants et le vrai. */
    private var declination = 0.0
    private var told = Double.NaN

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) ?: return
        val (latitude, longitude) = (arguments as? List<*>)
            ?.mapNotNull { (it as? Number)?.toFloat() }
            ?.takeIf { it.size == 2 }
            ?: listOf(null, null)
        declination = if (latitude == null || longitude == null) {
            0.0
        } else {
            GeomagneticField(latitude, longitude, 0f, System.currentTimeMillis())
                .declination.toDouble()
        }
        told = Double.NaN
        events = sink
        sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        events = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) return
        val held = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(held, event.values)
        val (x, y) = when (screenRotation()) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        val screen = FloatArray(9)
        SensorManager.remapCoordinateSystem(held, x, y, screen)
        // Téléphone à plat, le haut de l'écran montre le chemin ; tenu droit,
        // c'est son dos. Leur somme passe de l'un à l'autre sans à-coup.
        val east = (screen[1] - screen[2]).toDouble()
        val north = (screen[4] - screen[5]).toDouble()
        val heading = (Math.toDegrees(atan2(east, north)) + declination + 360) % 360
        if (abs((heading - told + 540) % 360 - 180) < 1) return
        told = heading
        events?.success(heading)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    @Suppress("DEPRECATION")
    private fun screenRotation(): Int = activity.windowManager.defaultDisplay.rotation
}
