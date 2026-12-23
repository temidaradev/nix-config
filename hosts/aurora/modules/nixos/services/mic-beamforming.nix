# J614s (MacBook Pro 14" M4 Pro, AID34) audio tuning:
#
# 1. WirePlumber IRQ-driven ALSA scheduling (`99-j614-jack-irq`):
#    Persists `api.alsa.disable-tsched = true` for the cyclic ADMAC speaker PCM
#    (`hw:AppleJ614,1`) and the AOP headphone jack (`hw:AppleJack,0` playback),
#    preventing timer-scheduled underruns/glitches.
#
# 2. Optional Voice Isolation PipeWire filter-chain (`60-j614-mic-voice-isolation`):
#    speakerguardd-v2 already compiles Apple's AID34 `builtin_microphone_general`
#    graph into `/run/speakerguardd/mic.bin` (`sgv2.mic.j614`, priority 2005):
#      - 30/35 Hz DC blocker (`dcBlocker`)
#      - Per-mic sensitivity trims (`dbgn_Mic1=0 dB`, `dbgn_Mic2=0 dB`, `dbgn_Mic3=-4.0 dB`)
#      - 3-ch 48 kHz noise calibration (`micSense` / `aufx sens appl`) + `+33.8 dB` `preDSPGain`
#      - 3-mic 1-beam beamformer (`BF` / `aufx bmfd appl`, Az 0 deg, El 90 deg, 480-sample FFT)
#      - 31-stage `ToneMeister` EQ/dynamics (`aufx tmst appl`)
#
#    Reversing AID34's `builtin_microphone_dictation` graph (`DSP/Graphs/builtin_microphone_dictation.dspg`
#    and `DSP/Strips/builtin_microphone_dictation.austrip`) shows three key differences from `general`:
#      - `extMicGain = 32.0 dB` (-1.8 dB relative to `general`'s `33.8 dB` for plosive headroom)
#      - `extMicHPFilter` (`aufx nbeq appl`): Bands 0 & 1 active, Type 2 (2nd-order Butterworth HPF,
#        Q = 0.7071) both at 80.0 Hz -> cascaded 4th-order 24 dB/oct 80 Hz rumble filter
#      - Neural speech isolation (`NNSPP` 6-layer int8 ELU DNN + `PMWF` denoiser + `MCLP` dereverb)
#
#    This module leaves `sgv2.mic.j614` untouched as the default studio/general
#    microphone and adds a passive, zero-idle-CPU secondary source
#    ("MacBook Pro Microphone (Voice Isolation)", priority 1900) chained on top of
#    `sgv2.mic.j614`:
#      1. -1.8 dB headroom trim (`Gain 1 = 0.8128`), matching `extMicGain` (32.0 dB) vs `preDSPGain` (33.8 dB).
#      2. Cascaded 2x 2nd-order Butterworth 80 Hz HPF (24 dB/oct), matching `extMicHPFilter`.
#      3. RNNoise mono neural noise suppression (`librnnoise_ladspa.so`) at 48 kHz mono end-to-end.
{ pkgs, ... }:
{
  # Persist J614s built-in speaker (hw:AppleJ614,1) and AOP headphone jack
  # (hw:AppleJack,0) IRQ-driven period scheduling in WirePlumber.
  services.pipewire.wireplumber.extraConfig."99-j614-jack-irq" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          { "api.alsa.path" = "~^hw:AppleJ614,1$"; }
          {
            "api.alsa.path" = "~^hw:AppleJack,0$";
            "api.alsa.pcm.stream" = "playback";
          }
        ];
        actions = {
          update-props = {
            "api.alsa.disable-tsched" = true;
          };
        };
      }
    ];
  };

  services.pipewire.extraConfig.pipewire."60-j614-mic-voice-isolation" = {
    "context.modules" = [
      {
        name = "libpipewire-module-filter-chain";
        flags = [ "nofail" ];
        args = {
          "node.description" = "MacBook Pro Microphone (Voice Isolation)";
          "media.name" = "MacBook Pro Microphone (Voice Isolation)";
          "filter.graph" = {
            nodes = [
              {
                type = "builtin";
                name = "pre_trim";
                label = "mixer";
                control = {
                  # -1.8 dB (10^(-1.8/20)): aligns general (+33.8 dB) to dictation (+32.0 dB)
                  "Gain 1" = 0.8128;
                };
              }
              {
                type = "builtin";
                name = "hpf_stage1";
                label = "bq_highpass";
                control = {
                  "Freq" = 80.0;
                  "Q" = 0.7071;
                };
              }
              {
                type = "builtin";
                name = "hpf_stage2";
                label = "bq_highpass";
                control = {
                  "Freq" = 80.0;
                  "Q" = 0.7071;
                };
              }
              {
                type = "ladspa";
                name = "rnnoise";
                plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                label = "noise_suppressor_mono";
                control = {
                  "VAD Threshold (%)" = 50.0;
                  "VAD Grace Period (ms)" = 200.0;
                  "Retroactive VAD Grace (ms)" = 0.0;
                };
              }
            ];
            links = [
              {
                output = "pre_trim:Out";
                input = "hpf_stage1:In";
              }
              {
                output = "hpf_stage1:Out";
                input = "hpf_stage2:In";
              }
              {
                output = "hpf_stage2:Out";
                input = "rnnoise:Input";
              }
            ];
            inputs = [ "pre_trim:In 1" ];
            outputs = [ "rnnoise:Output" ];
          };
          "capture.props" = {
            "node.name" = "j614.mic.voice_isolation.in";
            "node.description" = "MacBook Pro Microphone Voice Isolation input";
            "target.object" = "sgv2.mic.j614";
            "node.dont-fallback" = true;
            "node.passive" = true;
            "audio.rate" = 48000;
            "audio.channels" = 1;
            "audio.position" = [ "MONO" ];
          };
          "playback.props" = {
            "node.name" = "j614.mic.voice_isolation";
            "node.description" = "MacBook Pro Microphone (Voice Isolation)";
            "media.class" = "Audio/Source";
            "audio.rate" = 48000;
            "audio.channels" = 1;
            "audio.position" = [ "MONO" ];
            "priority.driver" = 1900;
            "priority.session" = 1900;
            "node.passive" = true;
            "node.virtual" = false;
            "device.icon-name" = "audio-input-microphone";
          };
        };
      }
    ];
  };
}
