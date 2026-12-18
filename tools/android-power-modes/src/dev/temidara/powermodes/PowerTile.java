package dev.temidara.powermodes;

import android.app.AlertDialog;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.database.ContentObserver;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.Settings;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import android.view.ContextThemeWrapper;

public final class PowerTile extends TileService {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean listening;
    private AlertDialog dialog;
    private ModePanel panel;
    private final BroadcastReceiver receiver = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) { update(); }
    };
    private final ContentObserver observer = new ContentObserver(handler) {
        @Override public void onChange(boolean selfChange) { update(); }
    };

    @Override public void onStartListening() {
        if (!listening) {
            IntentFilter filter = new IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED);
            filter.addAction(Intent.ACTION_BATTERY_CHANGED);
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED);
            getContentResolver().registerContentObserver(Settings.Global.getUriFor("low_power"), false, observer);
            listening = true;
        }
        update();
    }

    private void update() {
        Tile tile = getQsTile();
        if (tile == null) return;
        Profiles profiles = new Profiles(this);
        tile.setLabel("Power modes");
        String state = new String[] {"Normal", "Saver", "Ultra"}[profiles.mode()];
        if (!profiles.ready()) state = "Setup required";
        else if (profiles.mode() != 0 && profiles.plugged()) state += " · charging";
        else if (profiles.mode() != 0 && !profiles.saving()) state += " · check";
        else if (profiles.mode() == 0 && profiles.saving()) state = "System saver";
        tile.setSubtitle(state);
        tile.setState(profiles.mode() == 0 && !profiles.saving() ? Tile.STATE_INACTIVE : Tile.STATE_ACTIVE);
        tile.setContentDescription("Power modes, " + state + ". Choose one of three modes.");
        tile.setStateDescription(state);
        tile.updateTile();
        if (panel != null) panel.refresh();
    }

    @Override public void onClick() {
        if (isLocked()) unlockAndRun(this::open); else open();
    }

    private void open() {
        if (dialog != null && dialog.isShowing()) return;
        Context themed = new ContextThemeWrapper(this, R.style.AppTheme);
        panel = new ModePanel(themed);
        dialog = new AlertDialog.Builder(themed).setTitle("Power modes")
                .setView(panel).setPositiveButton("Done", null).create();
        dialog.setOnDismissListener(ignored -> { dialog = null; panel = null; update(); });
        showDialog(dialog);
    }

    @Override public void onStopListening() {
        if (listening) {
            unregisterReceiver(receiver);
            getContentResolver().unregisterContentObserver(observer);
            listening = false;
        }
    }

    @Override public void onDestroy() {
        onStopListening();
        if (dialog != null) dialog.dismiss();
        handler.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
}
