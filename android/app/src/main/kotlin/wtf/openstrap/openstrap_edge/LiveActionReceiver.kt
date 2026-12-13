package wtf.openstrap.openstrap_edge

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The live card's Complete Set. A broadcast rather than an activity, so it
 * works from the lock screen without unlocking the phone; not exported, so
 * only the card's own PendingIntent can reach it.
 */
class LiveActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == LiveActivityNotifier.ACTION_COMPLETE_SET) {
            LiveActivityNotifier.completeSet()
        }
    }
}
