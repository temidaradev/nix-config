package dev.temidara.powermodes;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Bundle;
import android.os.PowerManager;

public final class MainActivity extends Activity {
    private ModePanel panel;
    private final BroadcastReceiver receiver = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            panel.refresh();
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        panel = new ModePanel(this);
        panel.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets bars = insets.getInsets(android.view.WindowInsets.Type.systemBars());
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            return insets;
        });
        setContentView(panel);
    }

    @Override public void onStart() {
        super.onStart();
        IntentFilter filter = new IntentFilter(Intent.ACTION_BATTERY_CHANGED);
        filter.addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED);
        registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED);
        panel.refresh();
    }

    @Override public void onStop() {
        unregisterReceiver(receiver);
        super.onStop();
    }
}
