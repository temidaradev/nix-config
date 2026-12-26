{ pkgs }:

# Laptop-only packages (shared NixOS packages live in modules/nixos/packages.nix,
# and laptop power/hardware tools live in modules/nixos/laptop/default.nix).
with pkgs;
let
  llamaSrc = fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "b13665";
    hash = "sha256-Sk2P6lTXqy+fKyFFCrHHA1FAWRqqLQ6npXsgsohopm4=";
  };

  shadercSources = lib.importJSON "${llamaSrc}/ggml/src/ggml-vulkan/cmake/shaderc/sources.json";
  shadercArchive = name: fetchurl {
    inherit (shadercSources.${name}) url sha256;
    name = "${name}.tar.gz";
  };
  shadercSrc = runCommand "ggml-vulkan-shaderc-sources" { } ''
    unpack() { mkdir -p "$2"; tar -xzf "$1" --strip-components=1 -C "$2"; }
    unpack ${shadercArchive "shaderc"} $out
    unpack ${shadercArchive "glslang"} $out/third_party/glslang
    unpack ${shadercArchive "spirv-tools"} $out/third_party/spirv-tools
    unpack ${shadercArchive "spirv-headers"} $out/third_party/spirv-headers
  '';

  llama = (llama-cpp.override { vulkanSupport = true; }).overrideAttrs (old: {
    version = "13665";
    src = llamaSrc;
    npmDepsHash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
    nativeBuildInputs = old.nativeBuildInputs ++ [ python3 ];
    cmakeFlags = old.cmakeFlags ++ [ "-DGGML_VULKAN_SHADERC_SOURCE_DIR=${shadercSrc}" ];
  });

  qwen4Port = "8002";
  qwen4Ctx = "262144";

  qwen4-server = writeShellScriptBin "qwen4-server" ''
    PORT=${qwen4Port}
    MODEL="''${QWEN4_MODEL:-$HOME/models/qwen4-35b-a3b/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf}"
    DRAFT="''${QWEN4_DRAFT:-$HOME/models/qwen4-35b-a3b/Qwen4-35B-A3B-DFlash2-Q4_K_M.gguf}"
    LOG="$HOME/.cache/qwen4-server.log"
    if ${curl}/bin/curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; then exit 0; fi
    echo "Starting Qwen4 35B-A3B on GPU (log: $LOG)..."
    export GGML_VK_DISABLE_COOPMAT=1
    nohup ${llama}/bin/llama-server \
      -m "$MODEL" --alias qwen4 --jinja -ngl 99 -c ${qwen4Ctx} --parallel 1 -fa on \
      --load-mode none -ub 512 -b 2048 \
      -md "$DRAFT" -ngld 99 --spec-type draft-dflash2 --spec-draft-n-max 3 \
      --chat-template-kwargs '{"reasoning_effort":"low"}' \
      --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
      --host 127.0.0.1 --port "$PORT" "$@" >"$LOG" 2>&1 &
    echo $! > "$HOME/.cache/qwen4-server.pid"
    for i in $(seq 1 300); do
      ${curl}/bin/curl -sf "http://127.0.0.1:$PORT/health" >/dev/null && { echo "Ready."; exit 0; }
      sleep 1
    done
    echo "Server didn't come up; see $LOG"; exit 1
  '';

  qwen4-claude = writeShellScriptBin "qwen4-claude" ''
    qwen4-server || exit 1
    export ANTHROPIC_BASE_URL=http://127.0.0.1:${qwen4Port}
    export ANTHROPIC_AUTH_TOKEN=local
    export ANTHROPIC_MODEL=qwen4
    export ANTHROPIC_DEFAULT_HAIKU_MODEL=qwen4
    export ANTHROPIC_DEFAULT_SONNET_MODEL=qwen4
    export ANTHROPIC_DEFAULT_OPUS_MODEL=qwen4
    export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
    export CLAUDE_CODE_MAX_CONTEXT_TOKENS=${qwen4Ctx}
    exec claude "$@"
  '';

  qwen4-codex = writeShellScriptBin "qwen4-codex" ''
    qwen4-server || exit 1
    exec codex --profile qwen4 "$@"
  '';

  qwen4-autolith = writeShellScriptBin "qwen4-autolith" ''
    qwen4-server || exit 1
    export AUTOLITH_QWEN4_KEY=local
    exec autolith --model qwen4-local/qwen4 "$@"
  '';

  qwen4-stop = writeShellScriptBin "qwen4-stop" ''
    PIDF="$HOME/.cache/qwen4-server.pid"
    if [ -f "$PIDF" ] && kill "$(cat "$PIDF")" 2>/dev/null; then rm -f "$PIDF"; echo "Qwen4 server stopped."; else rm -f "$PIDF"; echo "Not running."; fi
  '';

  flintPort = "8003";
  flintCtx = "262144";

  flint-server = writeShellScriptBin "flint-server" ''
    PORT=${flintPort}
    MODEL="''${FLINT_MODEL:-$HOME/models/flint-v1.1/Flint-v1.1-F4.gguf}"
    LOG="$HOME/.cache/flint-server.log"
    if ${curl}/bin/curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; then exit 0; fi
    echo "Starting Flint v1.1 (39.8B-A2.5B) on GPU (log: $LOG)..."
    export GGML_VK_DISABLE_COOPMAT=1
    export GGML_VK_DISABLE_FUSION=1
    export GGML_VK_DISABLE_CODEGEN=1
    nohup ${llama}/bin/llama-server \
      -m "$MODEL" --alias flint --jinja -ngl 99 -c ${flintCtx} --parallel 1 -fa on \
      --load-mode none -ctk q8_0 -ctv q8_0 -ub 512 -b 2048 \
      --spec-type ngram-mod \
      --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
      --host 127.0.0.1 --port "$PORT" "$@" >"$LOG" 2>&1 &
    echo $! > "$HOME/.cache/flint-server.pid"
    for i in $(seq 1 300); do
      ${curl}/bin/curl -sf "http://127.0.0.1:$PORT/health" >/dev/null && { echo "Ready."; exit 0; }
      sleep 1
    done
    echo "Server didn't come up; see $LOG"; exit 1
  '';

  flint-claude = writeShellScriptBin "flint-claude" ''
    flint-server || exit 1
    export ANTHROPIC_BASE_URL=http://127.0.0.1:${flintPort}
    export ANTHROPIC_AUTH_TOKEN=local
    export ANTHROPIC_MODEL=flint
    export ANTHROPIC_DEFAULT_HAIKU_MODEL=flint
    export ANTHROPIC_DEFAULT_SONNET_MODEL=flint
    export ANTHROPIC_DEFAULT_OPUS_MODEL=flint
    export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
    export CLAUDE_CODE_MAX_CONTEXT_TOKENS=${flintCtx}
    exec claude "$@"
  '';

  flint-codex = writeShellScriptBin "flint-codex" ''
    flint-server || exit 1
    exec codex --profile flint "$@"
  '';

  flint-autolith = writeShellScriptBin "flint-autolith" ''
    flint-server || exit 1
    export AUTOLITH_FLINT_KEY=local
    exec autolith --model flint-local/flint "$@"
  '';

  flint-stop = writeShellScriptBin "flint-stop" ''
    PIDF="$HOME/.cache/flint-server.pid"
    if [ -f "$PIDF" ] && kill "$(cat "$PIDF")" 2>/dev/null; then rm -f "$PIDF"; echo "Flint server stopped."; else rm -f "$PIDF"; echo "Not running."; fi
  '';
in {
  system = [
    llama
    qwen4-server qwen4-claude qwen4-codex qwen4-autolith qwen4-stop
    flint-server flint-claude flint-codex flint-autolith flint-stop
  ];
}
