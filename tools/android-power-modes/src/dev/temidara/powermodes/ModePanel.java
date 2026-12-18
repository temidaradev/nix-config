package dev.temidara.powermodes;

import android.content.Context;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

final class ModePanel extends ScrollView {
    private final Profiles profiles;
    private final TextView status;
    private final Button[] buttons = new Button[3];
    private final Switch smartPixelsSwitch;
    private final Switch disableBlursSwitch;
    private final boolean dark;
    private final int foreground;
    private final int accent;
    private final int surface;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable refresh = this::refresh;

    ModePanel(Context context) {
        super(context);
        profiles = new Profiles(context);
        dark = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        foreground = context.getColor(dark ? android.R.color.system_neutral1_50 : android.R.color.system_neutral1_900);
        accent = context.getColor(dark ? android.R.color.system_accent1_200 : android.R.color.system_accent1_700);
        surface = context.getColor(dark ? android.R.color.system_neutral1_800 : android.R.color.system_neutral1_100);
        setFillViewport(true);
        LinearLayout content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(24), dp(24), dp(24), dp(20));
        addView(content);
        TextView title = text("A little less power.\nStill your phone.", 28);
        title.setTypeface(Typeface.create("sans-serif", Typeface.BOLD));
        content.addView(title);
        status = text("", 14);
        status.setPadding(0, dp(12), 0, dp(20));
        status.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
        content.addView(status);
        String[] descriptions = {
            "Original refresh rate, brightness and timeout",
            "Up to 60 Hz · gentler brightness · no always-on display",
            "Up to 60 Hz · dimmer display · 15-second timeout"
        };
        for (int index = 0; index < buttons.length; index++) {
            final int selected = index;
            Button button = new Button(context);
            button.setAllCaps(false);
            button.setTextSize(17);
            button.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
            button.setPadding(dp(20), dp(16), dp(20), dp(16));
            button.setMinHeight(dp(88));
            button.setTag(descriptions[index]);
            LinearLayout.LayoutParams layout = new LinearLayout.LayoutParams(-1, -2);
            layout.bottomMargin = dp(8);
            content.addView(button, layout);
            buttons[index] = button;
            button.setOnClickListener(view -> {
                try {
                    profiles.apply(selected);
                    refresh();
                    handler.removeCallbacks(refresh);
                    handler.postDelayed(refresh, 900);
                } catch (Exception exception) {
                    android.util.Log.e("PowerModes", "Mode change failed", exception);
                    status.setText("Mode not applied: " + exception.getMessage());
                }
            });
        }
        LinearLayout extrasCard = new LinearLayout(context);
        extrasCard.setOrientation(LinearLayout.VERTICAL);
        extrasCard.setPadding(dp(20), dp(14), dp(20), dp(14));
        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setColor(surface);
        cardBg.setCornerRadius(dp(22));
        extrasCard.setBackground(cardBg);
        LinearLayout.LayoutParams cardLayout = new LinearLayout.LayoutParams(-1, -2);
        cardLayout.topMargin = dp(8);
        cardLayout.bottomMargin = dp(8);
        content.addView(extrasCard, cardLayout);

        TextView extrasHeading = text("Ultra extras", 13);
        extrasHeading.setTypeface(Typeface.create("sans-serif", Typeface.BOLD));
        extrasHeading.setTextColor(accent);
        extrasHeading.setPadding(0, 0, 0, dp(6));
        extrasCard.addView(extrasHeading);

        smartPixelsSwitch = toggle(context, "Smart Pixels (25% OLED off)", profiles.ultraSmartPixels());
        disableBlursSwitch = toggle(context, "Disable window blurs", profiles.ultraDisableBlurs());
        extrasCard.addView(smartPixelsSwitch);
        extrasCard.addView(disableBlursSwitch);

        android.widget.CompoundButton.OnCheckedChangeListener extrasListener = (view, checked) -> {
            try {
                profiles.setUltraExtras(smartPixelsSwitch.isChecked(), disableBlursSwitch.isChecked());
                refresh();
            } catch (Exception exception) {
                android.util.Log.e("PowerModes", "Ultra extras change failed", exception);
                status.setText("Extras not applied: " + exception.getMessage());
                refresh();
            }
        };
        smartPixelsSwitch.setOnCheckedChangeListener(extrasListener);
        disableBlursSwitch.setOnCheckedChangeListener(extrasListener);

        TextView note = text("Calls, Wi-Fi, Bluetooth, mobile data, sync and apps stay enabled. "
                + "No app freezing, root, tracking or background polling.\n\n"
                + "Android and individual apps may still defer background work. "
                + "Brightness and refresh-rate savings pause while charging. Select Normal before uninstalling.", 13);
        note.setPadding(0, dp(12), 0, 0);
        content.addView(note);
        if (!profiles.ready()) {
            TextView setup = text("One-time computer setup:\n"
                    + "adb shell pm grant dev.temidara.powermodes android.permission.WRITE_SECURE_SETTINGS\n"
                    + "adb shell appops set dev.temidara.powermodes WRITE_SETTINGS allow", 13);
            setup.setTextIsSelectable(true);
            setup.setPadding(0, dp(20), 0, 0);
            content.addView(setup);
        }
        refresh();
    }

    void refresh() {
        status.setText(profiles.status());
        for (int index = 0; index < buttons.length; index++) {
            boolean selected = index == profiles.mode();
            Button button = buttons[index];
            String description = index == 2 ? ultraDescription() : button.getTag().toString();
            button.setText((selected ? "✓  " : "") + Profiles.NAMES[index] + "\n" + description);
            button.setContentDescription(Profiles.NAMES[index] + (selected ? ", selected. " : ". ") + description);
            button.setSelected(selected);
            button.setEnabled(profiles.ready());
            button.setTextColor(selected ? getContext().getColor(dark
                    ? android.R.color.system_accent1_900 : android.R.color.system_accent1_0) : foreground);
            GradientDrawable shape = new GradientDrawable();
            shape.setColor(selected ? accent : surface);
            shape.setCornerRadius(dp(selected ? 30 : 18));
            button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), shape, null));
        }
        smartPixelsSwitch.setEnabled(profiles.ready());
        disableBlursSwitch.setEnabled(profiles.ready());
    }

    private String ultraDescription() {
        StringBuilder summary = new StringBuilder("Up to 60 Hz · dimmer display · 15-second timeout");
        if (profiles.ultraSmartPixels()) summary.append(" · Smart Pixels");
        if (profiles.ultraDisableBlurs()) summary.append(" · no blurs");
        return summary.toString();
    }

    private Switch toggle(Context context, String label, boolean checked) {
        Switch control = new Switch(context);
        control.setText(label);
        control.setTextSize(15);
        control.setTextColor(foreground);
        control.setChecked(checked);
        control.setPadding(0, dp(8), 0, dp(8));
        return control;
    }

    private TextView text(String value, int size) {
        TextView view = new TextView(getContext());
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(foreground);
        return view;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @Override protected void onDetachedFromWindow() {
        handler.removeCallbacksAndMessages(null);
        super.onDetachedFromWindow();
    }
}
