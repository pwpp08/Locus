package wtf.openstrap.openstrap_edge

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.accessibility.AccessibilityEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The goal app blocker. Opt-in and off by default: the user picks apps that
 * stay closed until today's step goal or strain target is reached, and Locus
 * shows its own "goal not reached" screen in their place.
 *
 * Dart owns every decision about the GOAL (it has the numbers); this side only
 * holds what it needs to act while Dart may not be running: the list, whether
 * the blocker is on, the day the goal was met, and a short pass for one app.
 */
object AppBlocker {
    const val CHANNEL = "openstrap/app_block"
    private const val PREFS = "app_block"
    private const val ROUTE = "/app-block"

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    /** Whether opening [pkg] now should land on the blocked screen instead. */
    fun shouldBlock(ctx: Context, pkg: String, nowMs: Long = System.currentTimeMillis()): Boolean {
        val p = prefs(ctx)
        if (!p.getBoolean("enabled", false)) return false
        if (pkg !in (p.getStringSet("packages", emptySet()) ?: emptySet())) return false
        if (p.getString("met_day", null) == today()) return false
        if (p.getString("pass_pkg", null) == pkg && nowMs < p.getLong("pass_until", 0)) return false
        return true
    }

    /** Until when [pkg]'s pass runs, or 0 for none. */
    fun passUntil(ctx: Context, pkg: String): Long {
        val p = prefs(ctx)
        return if (p.getString("pass_pkg", null) == pkg) p.getLong("pass_until", 0) else 0
    }

    /** Bring Locus forward on the blocked screen for [pkg]. */
    fun showBlocked(ctx: Context, pkg: String) {
        val name = try {
            val pm = ctx.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
        } catch (_: Throwable) { pkg }
        val route = Uri.Builder().path(ROUTE)
            .appendQueryParameter("pkg", pkg)
            .appendQueryParameter("name", name)
            .build().toString()
        val i = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(MainActivity.EXTRA_ROUTE, route)
        try { ctx.startActivity(i) } catch (_: Throwable) {}
    }

    private fun serviceOn(ctx: Context): Boolean {
        val want = ComponentName(ctx, AppBlockService::class.java).flattenToString()
        val on = Settings.Secure.getString(
            ctx.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        return on.split(':').any { it.equals(want, ignoreCase = true) }
    }

    fun register(engine: FlutterEngine, app: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The whole state Dart decided, in one write.
                    "configure" -> {
                        val pk = call.argument<List<String>>("packages") ?: emptyList()
                        prefs(app).edit()
                            .putBoolean("enabled", call.argument<Boolean>("enabled") == true)
                            .putStringSet("packages", pk.toSet())
                            .putString("met_day", call.argument<String>("metDay"))
                            .apply()
                        result.success(null)
                    }
                    // A pass of [minutes] for one app, then that app opened.
                    "grantPass" -> {
                        val pkg = call.argument<String>("package")
                        val minutes = call.argument<Int>("minutes") ?: 5
                        if (pkg == null) { result.success(false); return@setMethodCallHandler }
                        val until = System.currentTimeMillis() + minutes * 60_000L
                        prefs(app).edit().putString("pass_pkg", pkg).putLong("pass_until", until).apply()
                        AppBlockService.live?.armPassEnd(pkg, until)
                        result.success(open(app, pkg))
                    }
                    "open" -> result.success(call.argument<String>("package")?.let { open(app, it) } ?: false)
                    "serviceEnabled" -> result.success(serviceOn(app))
                    "openAccessibilitySettings" -> {
                        try {
                            app.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            result.success(true)
                        } catch (_: Throwable) { result.success(false) }
                    }
                    // Close: out to the home screen, not back into the app.
                    "goHome" -> {
                        try {
                            app.startActivity(Intent(Intent.ACTION_MAIN)
                                .addCategory(Intent.CATEGORY_HOME)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (_: Throwable) {}
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun open(ctx: Context, pkg: String): Boolean {
        val i = ctx.packageManager.getLaunchIntentForPackage(pkg) ?: return false
        return try {
            ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
        } catch (_: Throwable) { false }
    }
}

/**
 * Sees which app comes to the front (window-state changes only, no window
 * content) and hands a blocked one to [AppBlocker.showBlocked].
 */
class AppBlockService : AccessibilityService() {
    companion object {
        @Volatile var live: AppBlockService? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private var front: String? = null
    private var lastShown = 0L
    private var lastShownPkg: String? = null

    override fun onServiceConnected() {
        super.onServiceConnected()
        live = this
    }

    override fun onDestroy() {
        if (live === this) live = null
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    override fun onInterrupt() {}

    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        if (e?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = e.packageName?.toString() ?: return
        if (pkg == packageName) { front = pkg; return }
        front = pkg
        check(pkg)
    }

    private fun check(pkg: String) {
        if (!AppBlocker.shouldBlock(this, pkg)) return
        // One app can raise several window events as it opens.
        val now = System.currentTimeMillis()
        if (pkg == lastShownPkg && now - lastShown < 1500) return
        lastShown = now
        lastShownPkg = pkg
        AppBlocker.showBlocked(this, pkg)
    }

    /** When a pass runs out with the app still open, close it then. */
    fun armPassEnd(pkg: String, until: Long) {
        main.postDelayed({
            if (front == pkg && System.currentTimeMillis() >= AppBlocker.passUntil(this, pkg)) check(pkg)
        }, (until - System.currentTimeMillis()).coerceAtLeast(0) + 500)
    }
}
