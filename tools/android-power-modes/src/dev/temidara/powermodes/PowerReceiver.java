package dev.temidara.powermodes;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public final class PowerReceiver extends BroadcastReceiver {
    @Override public void onReceive(Context context, Intent intent) {
        Profiles profiles = new Profiles(context);
        profiles.refreshTile();
    }
}
