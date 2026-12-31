package com.misoor.grobi

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.OnNmeaMessageListener
import android.location.altitude.AltitudeConverter
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/**
 * ارتفاع الجهاز **فوق سطح البحر** من GPS، دون إنترنت.
 *
 * `Location.getAltitude()` ارتفاع إهليلجي (WGS84) يختلف عن سطح البحر حتى عشرات
 * الأمتار، فنُعيد معه ما يكفي للتحويل: `mslAltitude` من نموذج الجيوئيد المضمَّن في
 * النظام (أندرويد 14+)، وجملة NMEA `GGA` من الشريحة لما قبله (تُحلَّل في Dart).
 */
class AltitudeReader(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private var busy = false

    @SuppressLint("MissingPermission") // الإذن مفحوص أدناه
    fun read(timeoutMs: Long, result: MethodChannel.Result) {
        val manager = context.getSystemService(LocationManager::class.java)
        when {
            busy -> return result.error("busy", null, null)
            // GPS نفسه يتطلّب الموقع الدقيق؛ «التقريبي» لا يحمل ارتفاعاً.
            context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)
                != PackageManager.PERMISSION_GRANTED -> return result.error("no_precise", null, null)
            manager == null || !manager.allProviders.contains(LocationManager.GPS_PROVIDER) ->
                return result.error("unsupported", null, null)
            !manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ->
                return result.error("disabled", null, null)
        }
        busy = true

        var best: Location? = null
        var gga: String? = null
        var fixes = 0
        lateinit var stop: () -> Unit

        val nmea = OnNmeaMessageListener { message, _ ->
            if (message.length > 6 && message.startsWith("GGA", 3)) gga = message.trim()
        }
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (!location.hasAltitude()) return
                fixes++
                if (best == null || accuracyOf(location) <= accuracyOf(best!!)) best = location
                // القراءات الأولى بعد التشغيل متذبذبة، فلا نكتفي بواحدة.
                if (fixes >= MIN_FIXES && accuracyOf(best!!) <= GOOD_ACCURACY_M) stop()
            }

            // بلا هذه الثلاث ينهار التطبيق قبل أندرويد 11 (لم تكن لها صيغ افتراضية).
            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
            override fun onProviderEnabled(provider: String) = Unit
            override fun onProviderDisabled(provider: String) = Unit
        }

        var done = false
        stop = {
            if (!done) {
                done = true
                main.removeCallbacksAndMessages(null)
                manager!!.removeUpdates(listener)
                manager.removeNmeaListener(nmea)
                deliver(best, gga, result)
            }
        }
        try {
            manager!!.addNmeaListener(nmea, main)
            manager.requestLocationUpdates(
                LocationManager.GPS_PROVIDER, 0L, 0f, listener, Looper.getMainLooper())
            main.postDelayed({ stop() }, timeoutMs)
        } catch (e: Exception) {
            done = true
            manager!!.removeUpdates(listener)
            manager.removeNmeaListener(nmea)
            busy = false
            result.error("failed", e.message, null)
        }
    }

    /** التحويل إلى سطح البحر يقرأ ملفات النظام، فيجري خارج الخيط الرئيسي. */
    private fun deliver(location: Location?, gga: String?, result: MethodChannel.Result) {
        if (location == null) {
            busy = false
            result.success(null)
            return
        }
        thread {
            var msl: Double? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                try {
                    if (!location.hasMslAltitude()) {
                        AltitudeConverter().addMslAltitudeToLocation(context, location)
                    }
                    if (location.hasMslAltitude()) msl = location.mslAltitudeMeters
                } catch (_: Exception) { /* يبقى مسار NMEA */ }
            }
            val reading = mapOf(
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "ellipsoidAltitude" to location.altitude,
                "accuracy" to accuracyOf(location),
                "mslAltitude" to msl,
                "gga" to gga,
            )
            main.post {
                busy = false
                result.success(reading)
            }
        }
    }

    /** الدقّة الرأسية بالأمتار؛ وقبل أندرويد 8 نقدّرها بضعف الأفقية. */
    private fun accuracyOf(location: Location): Double =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && location.hasVerticalAccuracy()) {
            location.verticalAccuracyMeters.toDouble()
        } else {
            location.accuracy * 2.0
        }

    private companion object {
        const val MIN_FIXES = 3
        const val GOOD_ACCURACY_M = 10.0
    }
}
