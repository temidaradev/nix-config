# Hardware-accelerated video decode/encode stack for Apple Silicon (T6040/J614s).
#
# Live-verified on this machine via `/run/opengl-driver/lib/dri/aurora-agx_drv_video.so`
# (`libva-v4l2request` / `omarchy-m1-video`), backed by:
#   - `/dev/video14` (`avd` + `/dev/media0`, Request API stateless decoder, open fw v5-t2):
#     VAEntrypointVLD bit-exact framemd5 parity vs software for H.264 (CBP/Main/High),
#     HEVC Main (NV12), HEVC Main10 (10-bit P010), VP9 (Profile 0/2), and AV1 (Profile 0).
#   - `/dev/video18` (`apple-ave`, stateful V4L2 M2M encoder):
#     VAEntrypointEncSlice verified for `h264_vaapi`, `hevc_vaapi` (8-bit NV12 and
#     10-bit P010 Main10); direct `h264_v4l2m2m` / `hevc_v4l2m2m` also verified for 8-bit NV12.
#   - `/dev/video17` (`apple-scaler`, V4L2 M2M format converter):
#     Used internally by `libva-v4l2request` for surface format conversion; scaling stays
#     on GPU shaders (`vo=gpu-next`) rather than `scale_vaapi`.
{ lib, pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    ffmpeg
    mpv
    v4l-utils
    libva-utils
  ];

  # Ensure libva and GStreamer consumers discover the Aurora VA-API bridge without
  # overriding explicit user or desktop profile settings.
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = lib.mkDefault "aurora-agx";
    GST_VA_ALL_DRIVERS = lib.mkDefault "1";
  };

  # System-wide mpv defaults for zero-copy VA-API hardware decode on Wayland.
  environment.etc."mpv/mpv.conf".text = ''
    vo=gpu-next
    gpu-context=wayland
    hwdec=vaapi
    hwdec-codecs=h264,hevc,vp9,av1
    vaapi-device=/dev/dri/renderD128
  '';
}
