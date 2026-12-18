# Power modes for Evolution X

A local, dependency-free Android app with a Quick Settings tile and three explicit choices. The panel uses system dynamic colors, rounded selected cards, scalable text, and native dialogs. The separate appearance preset uses the ROM's existing expressive features; it does not replace SystemUI.

## Modes

| Mode | On battery | Other changes |
| --- | --- | --- |
| Normal | Battery Saver off; normal refresh and brightness behavior | Restores the saved timeout, AOD preference, Smart Pixels, window blurs, Battery Saver policy, and automatic schedule |
| Power saver | Native Battery Saver, up to 60 Hz rendering, 0.90 brightness factor | AOD off; original screen timeout, Smart Pixels, and window blurs |
| Ultra power saver | Native Battery Saver, up to 60 Hz rendering, 0.70 brightness factor | AOD off; screen timeout at most 15 seconds; optional Smart Pixels (25% OLED off) and disabled window blurs (both on by default, toggleable in-app) |

Brightness factors are Android policy inputs, not guaranteed percentages of perceived brightness or battery savings. Adaptive brightness remains enabled if it was enabled previously. Refresh and brightness savings pause while charging; the selected profile resumes automatically on battery. Ultra's timeout, optional Smart Pixels / blur overrides, and the AOD preference remain applied while charging.

Both saver profiles preserve radios, app enablement, synchronization settings, location, optional sensors, vibration, and animations. The policy disables Battery Saver's firewall, forced app standby, background checking, and accelerated Doze, while deferring backups and disabling launch boost. Individual apps can still react to Android's Battery Saver signal; uninterrupted notifications and a specific runtime improvement cannot be guaranteed.

This is a display-focused custom profile, **not** an OEM extreme mode that suspends most apps. No root, Shizuku, network permission, accessibility service, foreground service, or background polling is used.

While a saver is selected, the app temporarily sets Android's percentage-based Battery Saver threshold to 100. Android itself handles charging transitions and boot persistence even without the app running. Normal restores the original schedule. If Battery Saver is manually paused outside the app, select Normal and then the desired saver again. Other automation tools changing the same settings can conflict.

## Build and install

Requires JDK 17+, Android SDK platform 36, build-tools 36.0.0, Bash, and zip. Run from this directory:

```sh
bash build.sh
adb -s SERIAL install --no-incremental -r -t build/power-modes.apk
adb -s SERIAL shell pm grant dev.temidara.powermodes android.permission.WRITE_SECURE_SETTINGS
adb -s SERIAL shell appops set dev.temidara.powermodes WRITE_SETTINGS allow
adb -s SERIAL shell am start -n dev.temidara.powermodes/.MainActivity
adb -s SERIAL shell cmd statusbar add-tile dev.temidara.powermodes/.PowerTile
```

`ANDROID_HOME`, `ANDROID_PLATFORM`, and `ANDROID_BUILD_TOOLS` override SDK defaults. Keep the generated `signing.keystore` to sign future updates; it and build outputs are git-ignored. This is a local-use signing key, not a Play Store release setup.

The granted settings permission is powerful. Only grant it to a build you trust. The app exports no profile-changing intent or receiver. Selecting modes from a locked device requires unlocking. No phone-side developer tools need to remain connected after setup.

**Select Normal before uninstalling or clearing app data.** Android does not undo global settings when an app is removed. If permissions were revoked, grant them again and select Normal before removal.

## Reversible appearance preset

The preset is device-specific: A059, Evolution X 17.0, Android 17. It selects the installed Inflate clock with automatic coloring, expressive palette generation, compact lock-screen notifications, default tile animations, and a less crowded status bar. It removes the additional QS volume slider and clipped usage footer, keeps the full-width brightness slider, and places a labeled Power modes tile on the first page. Existing wallpaper, unlock methods, private-notification visibility, and applications are untouched.

```sh
python3 customize.py --serial SERIAL --apply
python3 customize.py --serial SERIAL --restore
```

Original appearance settings are saved with owner-only permissions under `$XDG_STATE_HOME/evox-power-modes/appearance-before.json` (default `~/.local/state`). Restore returns those settings and the previous tile order; it reconstructs the observed full-size original tiles and leaves the new tile compact. The app remains installed. This script does not read or store notification contents.

## Validation and limits

Verified on the connected A059 build `CP2A.260605.016`, Evolution X 17.0:

- APK compilation, signature verification, installation, and permission grants.
- Opening the three-choice panel from Quick Settings; locked access requests authentication.
- Ultra selection while charging, simulated unplug activation, native 60 Hz render vote and 0.70 brightness policy, and charging deactivation.
- Policy inspection confirms no Battery Saver firewall, forced standby, forced background checks, or accelerated Doze.
- Returning to Normal restores the original 30-second timeout and absent custom policy/schedule settings.
- Appearance restore was checked against every saved settings value and then the preset was reapplied.

No real reboot, overnight battery benchmark, incoming-call test, or cross-app notification delivery test has been performed. Do not equate these smoke checks with flawless behavior across future ROM updates.

## UI/UX audit

- The pre-change shade had two narrow sliders and a visibly truncated data-usage footer. The preset uses one full-width brightness slider and removes that footer.
- The unavailable Wallet tile occupied the first page; it is now at the end. Power modes is a full-size, labeled tile rather than an ambiguous battery icon.
- Compact lock-screen notifications and the existing flashlight/camera shortcuts are preserved. Carrier text and charging diagnostics are hidden; the Inflate clock is selected from installed ROM plugins. These are aesthetic choices, not a new security model.
- Long Bluetooth device names still truncate in two-column tiles. This is a space limitation, not evidence that the Bluetooth connection is broken.
- Before styling, a fresh sample during five scripted shade expand/collapse command pairs recorded 98 janky frames out of 580 (16.90%); the earlier accumulated SystemUI sample was 10.48%. The shell collapse command did not reliably dismiss the new shade, so this is not a controlled user-interaction benchmark. No causal performance improvement is claimed from the appearance changes.
- Initial SystemUI exit history contained explicit `restartSystemUI` entries, not crashes or ANRs. During live appearance restore/reapply and lock transitions, however, SystemUI **crashed at 18:24:44 on December 15, 2026** with `IllegalArgumentException: Cannot round NaN value`, in `BackgroundBlurAlphaSync.sync()` called from `onPreDraw()`. Android restarted SystemUI automatically. This is an unresolved ROM rendering defect, not a successful stability test. The optional squish-animation experiment was reverted to default; this is not claimed to fix the crash.
- The existing 375-dpi override (physical density 420) was left unchanged to avoid disrupting app layouts. Private lock-screen notification visibility was also left unchanged; hide sensitive previews separately if desired.

The matching [Evolution X blur synchronization source](https://github.com/Evolution-X/frameworks_base/blob/cnb/packages/SystemUI/src/com/android/systemui/common/ui/view/BackgroundBlurAlphaSync.kt) multiplies ancestor alpha values, clamps them, then calls `roundToInt()` without checking finiteness. Clamping does not sanitize NaN. A ROM-level fix should validate the effective alpha before rounding and before publishing the glass region, then investigate which transition produces the invalid alpha. No SystemUI APK, ROM, boot image, or framework was patched or flashed here.
