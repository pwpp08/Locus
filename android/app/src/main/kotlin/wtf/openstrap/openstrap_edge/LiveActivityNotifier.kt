package wtf.openstrap.openstrap_edge

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The live workout's notification: Android's stand-in for a Live Activity.
 *
 * Two looks. Below Android 16, or when the owner turns the status bar chip
 * off, it is the card measured off the reference lock screen (heart rate,
 * timer, zone track, two figures either side of the wordmark), coloured
 * dark. On Android 16 and up it is a promoted Live Update instead: the
 * system's own layout with the zones as a segmented progress bar, which buys
 * the chip in the status bar (and Samsung's Now Bar), the nearest thing
 * Android has to the Dynamic Island. Promotion forbids a custom layout, so
 * one notification cannot be both.
 *
 * While the band's tracking service runs, the card takes over that
 * service's foreground notification: only a foreground service's
 * notification may be colourised, and the workout is the thing worth
 * showing while it runs. When the session ends the service's own
 * notification comes back.
 */
object LiveActivityNotifier {
    private const val METHOD_CHANNEL = "openstrap/live_activity"
    private const val CHANNEL_ID = "live_workout"
    private const val OWN_ID = 4310
    private const val LOCK_CHANNEL_ID = "live_workout_lock"
    private const val LOCK_ID = 4311
    private const val LOCK_TTL_MS = 6_000L
    private const val TAG = "LiveActivity"

    /** The page under the card, and the grey of zone 0 and the labels. */
    private const val CARD = 0xFF121619.toInt()
    private const val IDLE = 0xFF8E9499.toInt()
    private const val TRACK = 0xFF4A4F53.toInt()
    private const val BLUE = 0xFF0093E7.toInt()

    /** Zone 0 (below zone 1) to zone 5, the app's zone colours. */
    private val ZONES = intArrayOf(
        IDLE,
        0xFFAEC2CD.toInt(),
        0xFF479AC2.toInt(),
        0xFF59B896.toInt(),
        0xFFFBAC5D.toInt(),
        0xFFFF6422.toInt(),
    )

    private data class Session(
        val startedAtMs: Long,
        val name: String,
        val promote: Boolean,
        val imperial: Boolean,
    )

    private data class Frame(
        val hr: Int? = null,
        val zone: Int = 0,
        /** 0..6: zone n's segment spans [n, n + 1]. */
        val zonePos: Double = 0.0,
        val strain: Double? = null,
        val calories: Int? = null,
        val distanceKm: Double? = null,
        val paceSecPerKm: Double? = null,
        /** The app's own clock, pauses taken out; null falls back to wall time. */
        val elapsedSec: Long? = null,
        val paused: Boolean = false,
    )

    /** A strength session's set: shown in place of the heart-rate card. */
    /** The set on the card: [set] is "Set 1/4", [kg] null without a load,
     *  and the load is shown in pounds when [imperial]. */
    private data class StrengthSet(
        val name: String,
        val line: String,
        val image: String?,
        val set: String,
        val reps: Int,
        val kg: Double?,
        val imperial: Boolean,
        /** "Last week 80 kg × 8 reps", or null. */
        val ref: String?,
    )

    @Volatile private var session: Session? = null
    @Volatile private var frame = Frame()
    @Volatile private var strength: StrengthSet? = null
    private var wordmark: Bitmap? = null
    private var channel: MethodChannel? = null

    const val ACTION_COMPLETE_SET = "wtf.openstrap.openstrap_edge.COMPLETE_SET"
    const val ACTION_STEP = "wtf.openstrap.openstrap_edge.STEP_SET"
    const val EXTRA_REPS = "reps"
    const val EXTRA_LOAD = "load"

    /** One press of a − or + on the card: the reps by [dReps], the load by
     *  [dLoad] steps (2.5 kg, or 5 lb in pounds). The card changes at once;
     *  Dart is told, so the session's row and the set it logs follow. */
    fun step(ctx: Context, dReps: Int, dLoad: Int) {
        val st = strength ?: return
        val reps = (st.reps + dReps).coerceIn(0, 999)
        val unit = if (st.imperial) 5 * 0.45359237 else 2.5
        val kg = when {
            dLoad == 0 -> st.kg
            st.kg == null -> if (dLoad > 0) unit else null
            else -> (st.kg + dLoad * unit).coerceIn(0.0, 2000.0)
        }?.let { Math.round(it * 1000) / 1000.0 }
        strength = st.copy(reps = reps, kg = kg)
        post(ctx.applicationContext)
        main.post {
            channel?.invokeMethod("adjustSet", mapOf("reps" to reps, "kg" to kg))
        }
    }

    private fun loadText(st: StrengthSet): String {
        val kg = st.kg ?: return "–"
        val v = if (st.imperial) kg / 0.45359237 else kg
        return if (Math.abs(v - Math.round(v)) < 0.05) Math.round(v).toString()
        else String.format(Locale.US, "%.1f", v)
    }

    /** Complete Set, from [LiveActionReceiver]: Dart logs the set and sends
     *  the next one. Nothing to do once the app's engine has gone. */
    fun completeSet() {
        main.post { channel?.invokeMethod("completeSet", null) }
    }

    fun register(engine: FlutterEngine, app: Context) {
        // A fresh process holds no session, so a card still on its own id is
        // a leftover from a process that died mid-workout: it would sit in the
        // shade, ongoing and unswipeable, naming nothing. Dart starts it again
        // if the workout is resumed.
        if (session == null) {
            (app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(OWN_ID)
        }
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
        channel = ch
        ch
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        session = Session(
                            startedAtMs = (call.argument<Number>("startedAtMs")
                                ?: System.currentTimeMillis()).toLong(),
                            name = call.argument<String>("name") ?: "Live session",
                            promote = call.argument<Boolean>("promote") ?: true,
                            imperial = call.argument<Boolean>("imperial") ?: false,
                        )
                        frame = Frame()
                        post(app)
                        // The workout shows over the lock screen while it runs.
                        MainActivity.setShowOverLock(true)
                        watchScreen(app)
                        result.success(true)
                    }
                    "update" -> {
                        frame = Frame(
                            hr = call.argument<Number>("hr")?.toInt()?.takeIf { it > 0 },
                            zone = (call.argument<Number>("zone")?.toInt() ?: 0).coerceIn(0, 5),
                            zonePos = (call.argument<Number>("zonePos")?.toDouble() ?: 0.0)
                                .coerceIn(0.0, 6.0),
                            strain = call.argument<Number>("strain")?.toDouble(),
                            calories = call.argument<Number>("calories")?.toInt(),
                            distanceKm = call.argument<Number>("distanceKm")?.toDouble(),
                            paceSecPerKm = call.argument<Number>("paceSecPerKm")?.toDouble(),
                            elapsedSec = call.argument<Number>("elapsedSec")?.toLong(),
                            paused = call.argument<Boolean>("paused") ?: false,
                        )
                        post(app)
                        result.success(true)
                    }
                    "strength" -> {
                        val a = call.arguments as? Map<*, *>
                        strength = a?.let {
                            StrengthSet(
                                name = it["name"] as? String ?: "",
                                line = it["line"] as? String ?: "",
                                image = it["image"] as? String,
                                set = it["set"] as? String ?: "",
                                reps = (it["reps"] as? Number)?.toInt() ?: 0,
                                kg = (it["kg"] as? Number)?.toDouble(),
                                imperial = it["imperial"] as? Boolean ?: false,
                                ref = (it["ref"] as? String)?.takeIf { r -> r.isNotBlank() },
                            )
                        }
                        // A strength session keeps the app behind the lock:
                        // only this card, with Complete Set, works locked.
                        if (strength != null) {
                            MainActivity.setShowOverLock(false)
                            unwatchScreen(app)
                        } else if (session != null) {
                            MainActivity.setShowOverLock(true)
                            watchScreen(app)
                        }
                        post(app)
                        result.success(true)
                    }
                    "end" -> {
                        session = null
                        frame = Frame()
                        strength = null
                        MainActivity.setShowOverLock(false)
                        unwatchScreen(app)
                        restore(app)
                        result.success(true)
                    }
                    "canUseFullScreenIntent" -> {
                        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
                                nm.canUseFullScreenIntent(),
                        )
                    }
                    "openFullScreenSettings" -> {
                        openFullScreenSettings(app)
                        result.success(true)
                    }
                    "promotedStatus" -> result.success(promotedStatus(app))
                    "openPromotionSettings" -> {
                        openPromotionSettings(app)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ── over the lock screen from any app ────────────────────────────────

    private var screenReceiver: BroadcastReceiver? = null
    private val main = Handler(Looper.getMainLooper())

    /** The lock-screen opener's take-down, alone. Clearing the whole handler
     *  for it also dropped the workout card's end retries and a queued
     *  Complete Set: a screen-on or an app resume right after End left the
     *  card in the shade. */
    private val lockTtl = Runnable { appCtx?.let { ctx ->
        (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(LOCK_ID)
    } }
    private var appCtx: Context? = null

    /**
     * While a workout is live: when the screen comes on with the keyguard up
     * (the power button), post a full-screen-intent notification so the live
     * screen opens over the lock screen whatever app was in front. Posted at
     * screen ON, not OFF: a full-screen intent fires the moment it is posted,
     * and one posted as the screen goes dark would light it straight up again.
     */
    private fun watchScreen(ctx: Context) {
        if (screenReceiver != null) return
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                if (session == null) return
                val km = c.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                if (km.isKeyguardLocked) postLockScreen(c)
            }
        }
        // SCREEN_ON is a protected system broadcast: not exported is right.
        ContextCompat.registerReceiver(
            ctx, r, IntentFilter(Intent.ACTION_SCREEN_ON), ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        screenReceiver = r
    }

    private fun unwatchScreen(ctx: Context) {
        screenReceiver?.let {
            try {
                ctx.unregisterReceiver(it)
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "unregister: $e")
            }
        }
        screenReceiver = null
        main.removeCallbacks(lockTtl)
        (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(LOCK_ID)
    }

    private fun ensureLockChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(LOCK_CHANNEL_ID) != null) return
        // High importance is what a full-screen intent needs; silent all the same.
        val ch = NotificationChannel(
            LOCK_CHANNEL_ID, "Workout on lock screen", NotificationManager.IMPORTANCE_HIGH,
        )
        ch.description = "Opens your live workout when you wake the phone"
        ch.setSound(null, null)
        ch.enableVibration(false)
        ch.setShowBadge(false)
        ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        nm.createNotificationChannel(ch)
    }

    /** The lock screen opener has done its job once the app is in front:
     *  MainActivity calls this on resume, so it never sits in the shade
     *  beside the live card. */
    fun dismissLock(ctx: Context) {
        main.removeCallbacks(lockTtl)
        (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(LOCK_ID)
    }

    private fun postLockScreen(ctx: Context) {
        val s = session ?: return
        val nmCheck = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        // Without the full-screen permission it opens nothing and would only
        // be a second notification about the same workout.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            !nmCheck.canUseFullScreenIntent()
        ) return
        ensureLockChannel(ctx)
        val i = Intent(ctx, MainActivity::class.java)
        i.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        i.putExtra(MainActivity.EXTRA_ROUTE, "/workouts/idle")
        val pi = PendingIntent.getActivity(
            ctx, 1, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = NotificationCompat.Builder(ctx, LOCK_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_heart)
            .setContentTitle(s.name)
            .setContentText("Workout in progress")
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setTimeoutAfter(LOCK_TTL_MS)
            .setContentIntent(pi)
            .setFullScreenIntent(pi, true)
            .build()
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            nm.notify(LOCK_ID, n)
        } catch (e: SecurityException) {
            Log.w(TAG, "lock screen notify refused: $e")
            return
        }
        // It has done its job once the screen is up; do not leave it in the shade.
        appCtx = ctx.applicationContext
        main.removeCallbacks(lockTtl)
        main.postDelayed(lockTtl, LOCK_TTL_MS)
    }

    /**
     * Android 16+ Live Updates ("Live Alerts" on OxygenOS): "unsupported"
     * below Android 16 or where the system has no such switch, else "on" or
     * "off" for this app. The method is newer than some SDK stubs, so it is
     * looked up rather than called.
     */
    private fun promotedStatus(ctx: Context): String {
        if (Build.VERSION.SDK_INT < 36) return "unsupported"
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return try {
            val m = NotificationManager::class.java.getMethod("canPostPromotedNotifications")
            if (m.invoke(nm) as Boolean) "on" else "off"
        } catch (e: Exception) {
            Log.w(TAG, "promoted status: $e")
            "unsupported"
        }
    }

    /** The phone's own Live Updates switch for this app, or failing that
     *  the app's notification settings. */
    private fun openPromotionSettings(ctx: Context) {
        val tries = ArrayList<Intent>()
        if (Build.VERSION.SDK_INT >= 36) {
            tries.add(
                Intent("android.settings.APP_NOTIFICATION_PROMOTION_SETTINGS")
                    .putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName),
            )
        }
        tries.add(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName))
        for (i in tries) {
            try {
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ctx.startActivity(i)
                return
            } catch (e: Exception) {
                Log.w(TAG, "promotion settings: $e")
            }
        }
    }

    private fun openFullScreenSettings(ctx: Context) {
        val tries = ArrayList<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            tries.add(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:" + ctx.packageName)))
        }
        tries.add(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName))
        for (i in tries) {
            try {
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ctx.startActivity(i)
                return
            } catch (e: Exception) {
                Log.w(TAG, "settings: $e")
            }
        }
    }

    /** The workout's notification while one is live, for the tracking
     *  service to show instead of its own when it (re)starts mid-session. */
    fun current(ctx: Context): Notification? = session?.let { build(ctx, it, frame) }

    private fun post(ctx: Context) {
        val n = current(ctx) ?: return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            if (EdgeTrackingService.running) {
                // The service took over: drop the card posted on its own id
                // while the service was down, or two would show.
                nm.cancel(OWN_ID)
                nm.notify(EdgeTrackingService.NOTIF_ID, n)
            } else {
                nm.notify(OWN_ID, n)
            }
        } catch (e: SecurityException) {
            // Notifications not granted: the workout still runs in the app.
            Log.w(TAG, "notify refused: $e")
        }
    }

    /**
     * Takes the workout card down. Android sheds notification updates posted
     * faster than about five a second, and the end lands right after the last
     * frame and the tracking service's own restart: the take-down could be the
     * one shed, leaving the card in the shade with its timer still counting.
     * So it is said again once that burst is over.
     */
    private fun restore(ctx: Context) {
        restoreNow(ctx)
        main.postDelayed({ if (session == null) restoreNow(ctx) }, 1500)
        main.postDelayed({ if (session == null) restoreNow(ctx) }, 5000)
    }

    private fun restoreNow(ctx: Context) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(OWN_ID)
        try {
            if (EdgeTrackingService.running) {
                nm.notify(EdgeTrackingService.NOTIF_ID, EdgeTrackingService.baseNotification(ctx))
            } else {
                // The service went away while the card stood on its id.
                nm.cancel(EdgeTrackingService.NOTIF_ID)
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "restore refused: $e")
        }
    }

    private fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        // Default importance so the card shows on the lock screen and can be
        // promoted; silent, because it is updated every few seconds.
        val ch = NotificationChannel(
            CHANNEL_ID, "Live workout", NotificationManager.IMPORTANCE_DEFAULT,
        )
        ch.description = "Your heart rate, zone and time while a workout runs"
        ch.setSound(null, null)
        ch.enableVibration(false)
        ch.setShowBadge(false)
        ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        nm.createNotificationChannel(ch)
    }

    private fun openApp(ctx: Context): PendingIntent {
        val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            ?: Intent(ctx, MainActivity::class.java)
        i.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        // The live session screen (kRouteWorkoutIdle in Dart).
        i.putExtra(MainActivity.EXTRA_ROUTE, "/workouts/idle")
        return PendingIntent.getActivity(
            ctx, 0, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** The End button: opens the app, which asks before ending a workout
     *  that is really running, and clears the card when none is. */
    private fun endIntent(ctx: Context): PendingIntent {
        val i = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            ?: Intent(ctx, MainActivity::class.java)
        i.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        i.putExtra(MainActivity.EXTRA_ROUTE, "/workouts/idle?end=1")
        return PendingIntent.getActivity(
            ctx, 2, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun build(ctx: Context, s: Session, f: Frame): Notification {
        ensureChannel(ctx)
        strength?.let { return strengthCard(ctx, s, f, it) }
        return if (s.promote && Build.VERSION.SDK_INT >= 36) liveUpdate(ctx, s, f) else card(ctx, s, f)
    }

    // ── a strength session's set ─────────────────────────────────────────

    /**
     * The set the session is on, as the system lays a notification out: the
     * exercise, "Set 1/4 – 40 kg × 3 reps", its picture in a circle, and
     * Complete Set. The button is a broadcast, so it works over the lock
     * screen without unlocking; an activity action would ask for the PIN.
     */
    private fun strengthCard(ctx: Context, s: Session, f: Frame, st: StrengthSet): Notification {
        ensureStrengthChannel(ctx)
        val done = PendingIntent.getBroadcast(
            ctx, 3,
            Intent(ctx, LiveActionReceiver::class.java).setAction(ACTION_COMPLETE_SET),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // The − and +: broadcasts too, so they work over the lock screen.
        fun stepIntent(code: Int, dReps: Int, dLoad: Int) = PendingIntent.getBroadcast(
            ctx, code,
            Intent(ctx, LiveActionReceiver::class.java).setAction(ACTION_STEP)
                .putExtra(EXTRA_REPS, dReps).putExtra(EXTRA_LOAD, dLoad),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val unit = if (st.imperial) "lb" else "kg"
        fun steppers(v: RemoteViews) {
            v.setTextViewText(R.id.reps, st.reps.toString())
            v.setTextViewText(R.id.kg, loadText(st))
            v.setOnClickPendingIntent(R.id.reps_down, stepIntent(4, -1, 0))
            v.setOnClickPendingIntent(R.id.reps_up, stepIntent(5, 1, 0))
            v.setOnClickPendingIntent(R.id.kg_down, stepIntent(6, 0, -1))
            v.setOnClickPendingIntent(R.id.kg_up, stepIntent(7, 0, 1))
        }
        val big = RemoteViews(ctx.packageName, R.layout.strength_card)
        big.setTextViewText(R.id.name, st.name)
        big.setTextViewText(R.id.set, st.set)
        big.setTextViewText(R.id.kg_label, if (st.imperial) "WEIGHT (LB)" else "WEIGHT (KG)")
        big.setTextViewText(R.id.ref, st.ref ?: "")
        big.setViewVisibility(R.id.ref, if (st.ref == null) View.GONE else View.VISIBLE)
        steppers(big)
        // Folded — which is how the lock screen shows it — the card still
        // carries the steppers and a Done, so nothing needs opening.
        val small = RemoteViews(ctx.packageName, R.layout.strength_card_small)
        small.setTextViewText(R.id.title, "${st.name} · ${st.set}")
        steppers(small)
        small.setTextViewText(R.id.kg, "${loadText(st)} $unit")
        small.setOnClickPendingIntent(R.id.done, done)

        val line = "${st.set} – " +
            (if (st.kg == null) "" else "${loadText(st)} $unit × ") +
            "${st.reps} ${if (st.reps == 1) "rep" else "reps"}"
        fun builder() = NotificationCompat.Builder(ctx, STRENGTH_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_heart)
            .setContentTitle(st.name)
            .setContentText(line)
            // The header line, folded or not: last week's same set.
            .setSubText(st.ref)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(small)
            .setCustomBigContentView(big)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setWhen(System.currentTimeMillis() - elapsedMs(s, f))
            .setShowWhen(!f.paused)
            .setUsesChronometer(!f.paused)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setContentIntent(openApp(ctx))
            .addAction(
                NotificationCompat.Action.Builder(0, "Complete Set", done)
                    .setAuthenticationRequired(false)
                    .build(),
            )
        // A lock screen set to hide notification content shows the public
        // version instead of "Contents hidden": it is the same card, since a
        // set and its weight are nothing to hide.
        return builder().setPublicVersion(builder().build()).build()
    }

    private const val STRENGTH_CHANNEL_ID = "strength_set"

    /** The strength card's own channel: high, so the lock screen shows it in
     *  full rather than among the silent ones, and public there. Silent, and
     *  it alerts once (setOnlyAlertOnce), so a set change never buzzes. */
    private fun ensureStrengthChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(STRENGTH_CHANNEL_ID) != null) return
        val ch = NotificationChannel(
            STRENGTH_CHANNEL_ID, "Strength sets", NotificationManager.IMPORTANCE_HIGH,
        )
        ch.description = "The set you are on, with reps, weight and Complete Set"
        ch.setSound(null, null)
        ch.enableVibration(false)
        ch.setShowBadge(false)
        ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        nm.createNotificationChannel(ch)
    }

    // ── the two figures under the track ──────────────────────────────────

    /** Left and right: distance and pace on a route, strain and calories
     *  otherwise. Absent stays "–", never 0. */
    private fun figures(s: Session, f: Frame): List<Pair<CharSequence, String>> {
        val dash = "–"
        if (f.distanceKm != null) {
            val unit = if (s.imperial) "mi" else "km"
            val d = if (s.imperial) f.distanceKm / 1.609344 else f.distanceKm
            val pace = f.paceSecPerKm?.let { if (s.imperial) it * 1.609344 else it }
                ?.takeIf { it.isFinite() && it in 60.0..3600.0 }
            return listOf(
                withUnit(String.format(Locale.US, "%.2f", d), unit) to "DISTANCE",
                (pace?.let { withUnit(clock(it.roundToInt()), "/ $unit") } ?: dash) to "PACE",
            )
        }
        return listOf(
            (f.strain?.let { String.format(Locale.US, "%.1f", it) } ?: dash) to "STRAIN",
            (f.calories?.let { withUnit("$it", "kcal") } ?: dash) to "CALORIES",
        )
    }

    private fun withUnit(value: String, unit: String): CharSequence {
        val b = SpannableStringBuilder(value).append(' ')
        val at = b.length
        b.append(unit)
        b.setSpan(RelativeSizeSpan(.62f), at, b.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        b.setSpan(ForegroundColorSpan(0xCCFFFFFF.toInt()), at, b.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        return b
    }

    /** How long the session has run, in ms: the app's clock when it sent one. */
    private fun elapsedMs(s: Session, f: Frame): Long =
        f.elapsedSec?.let { it * 1000 } ?: (System.currentTimeMillis() - s.startedAtMs)

    /** "ZONE n", or nothing while no heart rate is arriving. */
    private fun zoneLabel(f: Frame): String = if (f.hr == null) "" else "ZONE ${f.zone}"

    private fun clock(sec: Int) = "${sec / 60}:${(sec % 60).toString().padStart(2, '0')}"

    // ── the card ─────────────────────────────────────────────────────────

    private fun card(ctx: Context, s: Session, f: Frame): Notification {
        val tint = ZONES[f.zone]
        val base = SystemClock.elapsedRealtime() - elapsedMs(s, f)
        val hr = f.hr?.toString() ?: "--"

        val big = RemoteViews(ctx.packageName, R.layout.live_card)
        big.setTextViewText(R.id.hr, hr)
        big.setInt(R.id.heart, "setColorFilter", tint)
        big.setInt(R.id.timer_icon, "setColorFilter", BLUE)
        big.setChronometer(R.id.timer, base, null, !f.paused)
        big.setImageViewBitmap(R.id.track, track(ctx, f))
        big.setImageViewBitmap(R.id.glow, glow(tint))
        wordmark(ctx)?.let { big.setImageViewBitmap(R.id.wordmark, it) }
        val (left, right) = figures(s, f)
        big.setTextViewText(R.id.left_value, left.first)
        big.setTextViewText(R.id.left_label, left.second)
        big.setTextViewText(R.id.right_value, right.first)
        big.setTextViewText(R.id.right_label, right.second)

        val small = RemoteViews(ctx.packageName, R.layout.live_card_small)
        small.setTextViewText(R.id.hr, hr)
        small.setInt(R.id.heart, "setColorFilter", tint)
        small.setInt(R.id.timer_icon, "setColorFilter", BLUE)
        small.setTextViewText(R.id.zone, if (f.paused) "PAUSED" else zoneLabel(f))
        small.setTextColor(R.id.zone, tint)
        small.setChronometer(R.id.timer, base, null, !f.paused)

        return NotificationCompat.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_heart)
            .setContentTitle(if (f.hr == null) s.name else "$hr bpm · Zone ${f.zone}")
            .setContentText(s.name)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(small)
            .setCustomBigContentView(big)
            .setColor(CARD)
            .setColorized(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(openApp(ctx))
            .addAction(0, "End", endIntent(ctx))
            .build()
    }

    private fun dp(ctx: Context, v: Float) = v * ctx.resources.displayMetrics.density

    /**
     * The zone track: six segments, the live zone's lit, a white marker at
     * the heart rate's place and ZONE n under it in the zone's colour. Drawn
     * at the card's likely width (the screen less the shade's margins), so
     * the fitXY stretch is at most a few percent.
     */
    private fun track(ctx: Context, f: Frame): Bitmap {
        val dm = ctx.resources.displayMetrics
        val w = max(dp(ctx, 200f), dm.widthPixels - dp(ctx, 64f)).roundToInt()
        val h = dp(ctx, 30f).roundToInt()
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val gap = dp(ctx, 3f)
        val y = dp(ctx, 8f)
        val seg = (w - gap * 5) / 6f
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            strokeWidth = dp(ctx, 3f)
            strokeCap = Paint.Cap.ROUND
        }
        for (i in 0 until 6) {
            val x0 = i * (seg + gap)
            line.color = if (i == f.zone) ZONES[f.zone] else TRACK
            c.drawLine(x0 + line.strokeWidth / 2, y, x0 + seg - line.strokeWidth / 2, y, line)
        }
        // No heart rate: the bare track, no marker and no label.
        if (f.hr == null) return bmp
        // The marker: the heart rate's place within its zone's segment.
        val zi = min(5, f.zonePos.toInt())
        val within = (f.zonePos - zi).coerceIn(0.0, 1.0)
        val mx = (zi * (seg + gap) + within * seg).toFloat()
            .coerceIn(dp(ctx, 7f), w - dp(ctx, 7f))
        val dot = Paint(Paint.ANTI_ALIAS_FLAG)
        dot.color = CARD
        c.drawCircle(mx, y, dp(ctx, 7.5f), dot)
        dot.color = Color.WHITE
        c.drawCircle(mx, y, dp(ctx, 6f), dot)
        // ZONE n under it, kept inside the track.
        val label = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ZONES[f.zone]
            textSize = dp(ctx, 10f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            letterSpacing = .12f
        }
        val text = "ZONE ${f.zone}"
        val tw = label.measureText(text)
        val tx = (mx - tw / 2).coerceIn(0f, w - tw)
        c.drawText(text, tx, h - dp(ctx, 3f), label)
        return bmp
    }

    /** The card's glow: the zone's colour lit from the top left, fading
     *  into the dark by the middle. Small; the ImageView stretches it. */
    private fun glow(tint: Int): Bitmap {
        val w = 160
        val h = 70
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        val lit = Color.argb(150, Color.red(tint), Color.green(tint), Color.blue(tint))
        p.shader = RadialGradient(
            0f, h * .35f, w * .55f,
            intArrayOf(lit, Color.argb(0, Color.red(tint), Color.green(tint), Color.blue(tint))),
            floatArrayOf(0f, 1f), Shader.TileMode.CLAMP,
        )
        c.drawRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), p)
        return bmp
    }

    /** LOCUS in Super Bubble, read from the app's own font asset; null if
     *  the asset cannot be read, and the card goes without it. */
    private fun wordmark(ctx: Context): Bitmap? {
        wordmark?.let { return it }
        return try {
            val face = Typeface.createFromAsset(
                ctx.assets, "flutter_assets/assets/fonts/SuperBubble/SuperBubble-Regular.ttf",
            )
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = face
                textSize = dp(ctx, 15f)
                color = IDLE
                letterSpacing = .08f
            }
            val text = "LOCUS"
            val w = p.measureText(text).roundToInt() + 4
            val h = dp(ctx, 18f).roundToInt()
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            Canvas(bmp).drawText(text, 2f, h * .8f, p)
            wordmark = bmp
            bmp
        } catch (e: Exception) {
            Log.w(TAG, "wordmark: $e")
            null
        }
    }

    // ── the Live Update (Android 16+) ────────────────────────────────────

    private fun liveUpdate(ctx: Context, s: Session, f: Frame): Notification {
        val hr = f.hr?.toString() ?: "--"
        val (left, right) = figures(s, f)
        val line = (if (f.hr == null) "" else "Zone ${f.zone} · ") +
            "${left.first} ${left.second.lowercase()} · " +
            "${right.first} ${right.second.lowercase()}"
        val elapsed = elapsedMs(s, f)
        val style = Notification.ProgressStyle()
            .setStyledByProgress(false)
            .setProgressSegments(
                ZONES.map { Notification.ProgressStyle.Segment(100).setColor(it) },
            )
            .setProgress((f.zonePos * 100).roundToInt().coerceIn(0, 600))
            .setProgressTrackerIcon(
                // A plain dot, as on the drawn card: a heart riding the track read as a
                // second heart-rate icon, not a position.
                Icon.createWithResource(ctx, R.drawable.ic_live_dot),
            )
        return Notification.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_heart)
            // The workout's name always leads: a bare "142 bpm" said nothing
            // about what was being tracked.
            .setContentTitle(if (f.hr == null) s.name else "${s.name} · $hr bpm")
            .setContentText(line)
            .setStyle(style)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setWhen(System.currentTimeMillis() - elapsed)
            .setShowWhen(!f.paused)
            .setUsesChronometer(!f.paused)
            .setShortCriticalText(if (f.paused) "Paused" else if (f.hr == null) "Live" else "$hr bpm")
            // Asks Android 16 to promote it (the chip). The builder method is
            // newer than this SDK's stubs; the extra is what it sets.
            .addExtras(Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
            .setCategory(Notification.CATEGORY_WORKOUT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(openApp(ctx))
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(ctx, R.drawable.ic_live_heart), "End", endIntent(ctx),
                ).build(),
            )
            .build()
    }
}
