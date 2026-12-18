package dev.temidara.powermodes;

import android.Manifest;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.BatteryManager;
import android.os.PowerManager;
import android.provider.Settings;
import android.service.quicksettings.TileService;
import org.json.JSONObject;

final class Profiles {
    static final String[] NAMES = {"Normal", "Power saver", "Ultra power saver"};
    private static final String[] KEYS = {
        "system:screen_off_timeout", "secure:doze_always_on",
        "global:battery_saver_constants", "global:automatic_power_save_mode",
        "global:low_power_trigger_level",
        "secure:smart_pixel_filter_enabled", "global:disable_window_blurs"
    };
    private final Context context;
    private final SharedPreferences preferences;

    Profiles(Context context) {
        this.context = context.getApplicationContext();
        preferences = this.context.getSharedPreferences("profiles", Context.MODE_PRIVATE);
    }

    int mode() {
        return preferences.getInt("mode", 0);
    }

    boolean ultraSmartPixels() {
        return preferences.getBoolean("ultra_smart_pixels", true);
    }

    boolean ultraDisableBlurs() {
        return preferences.getBoolean("ultra_disable_blurs", true);
    }

    synchronized void setUltraExtras(boolean smartPixels, boolean disableBlurs) throws Exception {
        if (!preferences.edit()
                .putBoolean("ultra_smart_pixels", smartPixels)
                .putBoolean("ultra_disable_blurs", disableBlurs)
                .commit()) {
            throw new IllegalStateException("Could not save Ultra extras.");
        }
        if (mode() == 2 && ready()) apply(2);
    }

    boolean ready() {
        return context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS)
                == PackageManager.PERMISSION_GRANTED && Settings.System.canWrite(context);
    }

    boolean plugged() {
        Intent battery = context.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        return battery != null && battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0;
    }

    boolean saving() {
        return context.getSystemService(PowerManager.class).isPowerSaveMode();
    }

    String status() {
        if (!ready()) return "Setup required — open Power modes";
        if (preferences.contains("error")) return preferences.getString("error", "Check settings");
        if (mode() == 0) return saving() ? "Android Battery Saver is enabled separately" : "Your original display settings";
        if (plugged()) return "Selected · Battery Saver resumes when unplugged";
        if (!saving()) return "Paused by Android — select Normal, then a saver mode";
        return "Active · apps and radios remain enabled";
    }

    String read(String entry) {
        String[] parts = entry.split(":", 2);
        return switch (parts[0]) {
            case "system" -> Settings.System.getString(context.getContentResolver(), parts[1]);
            case "secure" -> Settings.Secure.getString(context.getContentResolver(), parts[1]);
            default -> Settings.Global.getString(context.getContentResolver(), parts[1]);
        };
    }

    private void write(String entry, String value) {
        String[] parts = entry.split(":", 2);
        boolean success = switch (parts[0]) {
            case "system" -> Settings.System.putString(context.getContentResolver(), parts[1], value);
            case "secure" -> Settings.Secure.putString(context.getContentResolver(), parts[1], value);
            default -> Settings.Global.putString(context.getContentResolver(), parts[1], value);
        };
        if (!success) throw new IllegalStateException("Could not change " + parts[1]);
    }

    private JSONObject snapshot() throws Exception {
        JSONObject values = new JSONObject();
        for (String entry : KEYS) {
            String value = read(entry);
            values.put(entry, value == null ? JSONObject.NULL : value);
        }
        return values;
    }

    private void restore(JSONObject values) {
        RuntimeException failure = null;
        for (String entry : KEYS) {
            try {
                if (values.has(entry)) write(entry, values.isNull(entry) ? null : values.optString(entry));
            } catch (RuntimeException exception) {
                if (failure == null) failure = exception; else failure.addSuppressed(exception);
            }
        }
        if (failure != null) throw failure;
    }

    private void restoreKey(JSONObject values, String entry) {
        if (values.has(entry)) write(entry, values.isNull(entry) ? null : values.optString(entry));
    }

    private float number(JSONObject values, String key, float fallback) {
        try {
            return Float.parseFloat(values.getString(key));
        } catch (Exception exception) {
            return fallback;
        }
    }

    synchronized void apply(int selected) throws Exception {
        if (selected < 0 || selected >= NAMES.length) throw new IllegalArgumentException("Unknown mode");
        if (!ready()) throw new SecurityException("Grant the two setup permissions first.");
        JSONObject previous = snapshot();
        String previousLowPower = read("global:low_power");
        String previousSticky = read("global:low_power_sticky");
        String baselineText = preferences.getString("baseline", null);
        JSONObject baseline = baselineText == null ? previous : new JSONObject(baselineText);
        boolean baselineUpdated = baselineText == null;
        if (baselineText != null) {
            for (String entry : KEYS) {
                if (!baseline.has(entry) && previous.has(entry)) {
                    baseline.put(entry, previous.get(entry));
                    baselineUpdated = true;
                }
            }
        }
        if (selected != 0 && baselineUpdated) {
            if (!preferences.edit().putString("baseline", baseline.toString()).commit()) {
                throw new IllegalStateException("Could not save your original settings.");
            }
        }
        try {
            if (selected == 0) {
                write("global:low_power", "0");
                write("global:low_power_sticky", "0");
                if (baselineText != null) restore(baseline);
            } else {
                String originalPolicy = baseline.isNull("global:battery_saver_constants")
                        ? "" : baseline.optString("global:battery_saver_constants", "");
                String policy = "enable_firewall=false,enable_datasaver=false,"
                        + "force_all_apps_standby=false,force_background_check=false,"
                        + "enable_quick_doze=false,disable_optional_sensors=false,"
                        + "location_mode=0,soundtrigger_mode=0,disable_vibration=false,"
                        + "disable_animation=false,disable_aod=true,disable_launch_boost=true,"
                        + "defer_full_backup=true,defer_keyvalue_backup=true,"
                        + "enable_brightness_adjustment=true,adjust_brightness_factor="
                        + (selected == 2 ? "0.70" : "0.90");
                write("global:battery_saver_constants", originalPolicy.isEmpty()
                        ? policy : originalPolicy + "," + policy);
                write("secure:doze_always_on", "0");
                if (selected == 2) {
                    write("system:screen_off_timeout", Integer.toString((int) Math.min(15000f,
                            number(baseline, "system:screen_off_timeout", 30000f))));
                    if (ultraSmartPixels()) {
                        write("secure:smart_pixel_filter_enabled", "1");
                    } else {
                        restoreKey(baseline, "secure:smart_pixel_filter_enabled");
                    }
                    if (ultraDisableBlurs()) {
                        write("global:disable_window_blurs", "1");
                    } else {
                        restoreKey(baseline, "global:disable_window_blurs");
                    }
                } else {
                    restoreKey(baseline, "system:screen_off_timeout");
                    restoreKey(baseline, "secure:smart_pixel_filter_enabled");
                    restoreKey(baseline, "global:disable_window_blurs");
                }
                write("global:automatic_power_save_mode", "0");
                write("global:low_power_trigger_level", "100");
            }
            SharedPreferences.Editor editor = preferences.edit().putInt("mode", selected).remove("error");
            if (selected == 0) editor.remove("baseline");
            if (!editor.commit()) throw new IllegalStateException("Could not save selected mode.");
        } catch (Exception exception) {
            try {
                restore(previous);
                write("global:low_power", previousLowPower);
                write("global:low_power_sticky", previousSticky);
            } catch (Exception rollbackError) {
                exception.addSuppressed(rollbackError);
            }
            recordError("Change failed — open Power modes and select Normal");
            throw exception;
        } finally {
            refreshTile();
        }
    }

    void recordError(String error) {
        preferences.edit().putString("error", error).commit();
        refreshTile();
    }

    void refreshTile() {
        TileService.requestListeningState(context, new ComponentName(context, PowerTile.class));
    }
}
