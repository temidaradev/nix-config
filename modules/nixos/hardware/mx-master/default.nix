# MX Master 3S thumb button: hold it and move the mouse, like Logitech
# Options+ on macOS. logid turns the gesture into workspace shortcuts that niri
# and Hyprland share. It sleeps until the mouse reports something, and leaves
# the wheels, DPI and the other buttons alone.
{ ... }:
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
    config.devices = [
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
}
