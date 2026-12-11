package wtf.openstrap.openstrap_edge

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * Attaches to the single long-lived engine owned by [EdgeApplication] (created lazily
 * via ensureEngine(), then cached) rather than spinning
 * up its own, and refuses to destroy that engine when the Activity is finished. Combined
 * with the EdgeTracking foreground service keeping the process alive, this lets the Dart
 * side (BLE connection + notification relay) keep running after the app is swiped from
 * recents — instead of Android tearing the engine down (onDetachedFromEngine).
 *
 * Platform channels are registered on the engine in EdgeApplication (NativeChannels), not
 * here, so they exist even while no Activity is attached (headless channel calls work).
 * The one exception is CompanionDeviceManager association, which must launch a system
 * dialog — [CompanionBridge] borrows this Activity for that (registered in onCreate,
 * result forwarded from onActivityResult).
 *
 * FlutterFragmentActivity (not FlutterActivity) is required by the `health` plugin — its
 * Health Connect permission flow uses the AndroidX activity-result APIs, which need a
 * FragmentActivity host. The cached-engine overrides work the same on either base.
 */
class MainActivity : FlutterFragmentActivity() {
    companion object {
        @Volatile
        var activityAttached: Boolean = false

        /** An intent extra naming the screen a native notification is about. */
        const val EXTRA_ROUTE = "locus_route"
        private const val CHANNEL = "openstrap/activity"

        /**
         * True only while a workout is live (set from LiveActivityNotifier's
         * start/end). While true, this window shows over the lock screen and
         * wakes the screen, like a navigation app: the workout can be glanced
         * at and tapped without unlocking. A process kill resets it to false,
         * so it can never outlive the workout.
         */
        @Volatile
        var showOverLock: Boolean = false
            private set

        @Volatile
        private var live: MainActivity? = null

        fun setShowOverLock(on: Boolean) {
            showOverLock = on
            val a = live ?: return
            a.runOnUiThread { a.applyShowOverLock() }
        }
    }

    private fun applyShowOverLock() {
        val on = showOverLock
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    override fun getCachedEngineId(): String = EdgeApplication.ENGINE_ID
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // The shared engine is created lazily now (EdgeApplication.ensureEngine).
        // getCachedEngineId() is consulted during super.onCreate, so the cache
        // entry must exist before it runs.
        // True when Dart was already running before this window: the app was
        // swiped away and reopened, or the tracking service started it.
        val warm = FlutterEngineCache.getInstance().contains(EdgeApplication.ENGINE_ID)
        EdgeApplication.ensureEngine(applicationContext)
        activityAttached = true
        clearPendingHeadlessBoot()
        super.onCreate(savedInstanceState)
        live = this
        applyShowOverLock()
        // A null state is a new window, not one Android is putting back. Dart
        // still holds the last screen and has not read this window's intent
        // (which is where a tapped notification is), so say so.
        if (savedInstanceState == null) {
            val route = routeOf(intent)
            if (warm) tellDart("relaunched", route)
            else if (route != null) tellDart("open", route)
        }
        CompanionBridge.currentActivity = this
        // Re-arm CDM device-presence observation for an already-associated band
        // (idempotent; no-op below API 31 or when nothing is associated).
        CompanionBridge.ensureObserving(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        routeOf(intent)?.let { tellDart("open", it) }
    }

    /** Not for an intent replayed from the recents list: that tap is spent. */
    private fun routeOf(intent: Intent?): String? =
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) null
        else intent.getStringExtra(EXTRA_ROUTE)

    private fun tellDart(method: String, route: String?) {
        val engine = FlutterEngineCache.getInstance().get(EdgeApplication.ENGINE_ID) ?: return
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).invokeMethod(method, route)
    }

    override fun onStart() {
        super.onStart()
        activityAttached = true
        clearPendingHeadlessBoot()
    }

    override fun onResume() {
        super.onResume()
        // The app is in front: the lock screen opener must not linger in the
        // shade as a second notification about the same workout.
        LiveActivityNotifier.dismissLock(applicationContext)
    }

    override fun onStop() {
        activityAttached = false
        super.onStop()
    }

    override fun onDestroy() {
        if (live === this) live = null
        if (isFinishing) BackupFolderBridge.cancelPicker()
        if (CompanionBridge.currentActivity === this) {
            CompanionBridge.currentActivity = null
        }
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // ACTIVITY_RECOGNITION for the phone step counter — same borrow-the-Activity
        // pattern as the CDM dialog below. Only OUR request code is consumed here;
        // everything else still reaches the plugins.
        if (PhoneStepCounter.handlePermissionResult(applicationContext, requestCode, grantResults)) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    @Deprecated("Deprecated in AndroidX; Flutter still routes plugin results through it")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (BackupFolderBridge.handleActivityResult(applicationContext, requestCode, resultCode, data)) {
            return
        }
        // CDM association dialog result → CompanionBridge (consumed there).
        if (CompanionBridge.handleActivityResult(applicationContext, requestCode, resultCode)) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun clearPendingHeadlessBoot() {
        val prefs = applicationContext.getSharedPreferences(
            "openstrap_runtime",
            Context.MODE_PRIVATE
        )
        if (prefs.getBoolean("pending_headless_boot", false)) {
            prefs.edit().putBoolean("pending_headless_boot", false).apply()
        }
    }
}
