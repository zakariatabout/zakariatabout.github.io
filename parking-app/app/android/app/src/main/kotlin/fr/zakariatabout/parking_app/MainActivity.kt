package fr.zakariatabout.parking_app

import android.app.Activity
import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.atan2

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "parkradar/compass")
            .setStreamHandler(Compass(this))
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
