package wtf.openstrap.openstrap_edge

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Reads Health Connect every ~30 min with the app closed, so a watch or ring
 * read through it is fresh without opening Locus.
 *
 * It never starts a Dart isolate of its own: a second engine writing the same
 * database is what got the old Dart WorkManager tasks pulled (see main.dart).
 * It wakes the ONE app engine ([EdgeApplication.ensureEngine], a no-op when it
 * is already up) and asks it over [CHANNEL] to read; the read runs inside the
 * app's own state, which re-derives whatever it banks. Until the app's state
 * has attached its handler the call comes back not-implemented, so the worker
 * asks again for a short while.
 *
 * Armed by Dart (lib/health/hc_background.dart) while a Health Connect device
 * is connected; [enabled] mirrors that in Flutter's prefs so a cold start can
 * re-arm it.
 */
class HealthConnectReadWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    companion object {
        private const val TAG = "HcReadWorker"
        private const val WORK_NAME = "edge_hc_background_read"
        const val CHANNEL = "openstrap/hc_background"
        private const val PERIOD_MIN = 30L
        private const val ATTACH_WAIT_MS = 90_000L
        private const val CALL_WAIT_S = 100L

        @JvmStatic
        fun enabled(context: Context): Boolean = try {
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getBoolean("flutter.hc_background_read", false)
        } catch (_: Exception) {
            false
        }

        /** Arm the periodic read (KEEPs an existing chain). */
        @JvmStatic
        fun schedule(context: Context) {
            try {
                val req = PeriodicWorkRequestBuilder<HealthConnectReadWorker>(
                    PERIOD_MIN, TimeUnit.MINUTES,
                ).build()
                WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                    WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, req,
                )
            } catch (e: Exception) {
                Log.w(TAG, "schedule failed: $e")
            }
        }

        @JvmStatic
        fun cancel(context: Context) {
            try {
                WorkManager.getInstance(context).cancelUniqueWork(WORK_NAME)
            } catch (e: Exception) {
                Log.w(TAG, "cancel failed: $e")
            }
        }
    }

    override fun doWork(): Result {
        val ctx = applicationContext
        if (!enabled(ctx)) return Result.success()
        val main = Handler(Looper.getMainLooper())
        val deadline = System.currentTimeMillis() + ATTACH_WAIT_MS
        while (true) {
            val latch = CountDownLatch(1)
            var outcome: String? = null
            main.post {
                try {
                    val engine = EdgeApplication.ensureEngine(ctx)
                    MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                        .invokeMethod("read", null, object : MethodChannel.Result {
                            override fun success(result: Any?) {
                                outcome = result as? String ?: "ok"
                                latch.countDown()
                            }

                            override fun error(code: String, msg: String?, details: Any?) {
                                outcome = "error:$code"
                                latch.countDown()
                            }

                            override fun notImplemented() {
                                outcome = "not_ready"
                                latch.countDown()
                            }
                        })
                } catch (e: Exception) {
                    outcome = "error:$e"
                    latch.countDown()
                }
            }
            latch.await(CALL_WAIT_S, TimeUnit.SECONDS)
            if (outcome != "not_ready" || System.currentTimeMillis() > deadline) {
                Log.i(TAG, "read: ${outcome ?: "timed out"}")
                return Result.success()
            }
            Thread.sleep(3_000)
        }
    }
}
