package wtf.openstrap.openstrap_edge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The live card's Complete Set and its − and +. A broadcast rather than an activity, so it
 * works from the lock screen without unlocking the phone; not exported, so
 * only the card's own PendingIntent can reach it.
 */
class LiveActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            LiveActivityNotifier.ACTION_COMPLETE_SET -> LiveActivityNotifier.completeSet()
            LiveActivityNotifier.ACTION_STEP -> LiveActivityNotifier.step(
                context,
                intent.getIntExtra(LiveActivityNotifier.EXTRA_REPS, 0),
                intent.getIntExtra(LiveActivityNotifier.EXTRA_LOAD, 0),
            )
        }
    }
}
