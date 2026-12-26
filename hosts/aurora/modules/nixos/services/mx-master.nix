# MX Master 3S thumb button: hold it and move the mouse, like Logitech
# Options+ on macOS. logid turns the gesture into the workspace shortcuts from
# hyprland.lua. It sleeps until the mouse reports something, and leaves the
# wheels, DPI and the other buttons alone.
{ pkgs, ... }:
let
  super = key: {
    type = "Keypress";
    keys = [ "KEY_LEFTMETA" key ];
  };
  # fires once per press, as soon as the mouse has moved far enough
  move = direction: key: {
    inherit direction;
    mode = "OnThreshold";
    threshold = 60;
    action = super key;
  };
in
{
  services.logiops = {
    enable = true;
    config = {
      io_timeout = 4000;
      devices = [
        {
          name = "MX Master 3S";
          buttons = [
            {
              cid = 195; # 0xc3, the thumb gesture button
              action = {
                type = "Gestures";
                gestures = [
                  (move "Left" "KEY_PAGEUP") # previous workspace
                  (move "Right" "KEY_PAGEDOWN") # next workspace
                  {
                    direction = "None"; # a plain click
                    mode = "OnRelease";
                    action = super "KEY_O";
                  }
                ];
              };
            }
          ];
        }
      ];
    };
  };

  # logid frequently races BLE HID++ initialization right after wake or mouse
  # reconnect ("Failed to add device /dev/hidrawN after 5 tries") and never
  # retries. Rebind logid once the MX Master 3S hidraw node has settled.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="hidraw", KERNELS=="0005:046D:B034.*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="logid-rebind.service"
  '';

  systemd.services.logid-rebind = {
    description = "Rebind logid after MX Master 3S Bluetooth connect or resume";
    wantedBy = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target" ];
    after = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target" "logid.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash -c 'sleep 2 && exec /run/current-system/sw/bin/systemctl restart logid.service'";
    };
  };
}
