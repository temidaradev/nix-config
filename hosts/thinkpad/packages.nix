{ pkgs }:

# Laptop-only packages (shared NixOS packages live in modules/nixos/packages.nix,
# and laptop power/hardware tools live in modules/nixos/laptop/default.nix).
with pkgs;
let
  llama = (llama-cpp.override { vulkanSupport = true; }).overrideAttrs (old: rec {
    version = "13146";
    src = fetchFromGitHub {
      owner = "ggml-org";
      repo = "llama.cpp";
      tag = "b${version}";
      hash = "sha256-Q5bRhW9WPTwFSnocvBFf2/2VyC3MKil0rSYH6nmo2YE=";
    };
    npmDepsHash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
  });

  qwen4Port = "8002";
  qwen4Ctx = "131072";

  qwen4-server = writeShellScriptBin "qwen4-server" ''
    PORT=${qwen4Port}
    MODEL="''${QWEN4_MODEL:-$HOME/models/qwen4-35b-a3b/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf}"
    LOG="$HOME/.cache/qwen4-server.log"
    if ${curl}/bin/curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; then exit 0; fi
    echo "Starting Qwen4 35B-A3B on GPU (log: $LOG)..."
    nohup ${llama}/bin/llama-server \
      -m "$MODEL" --alias qwen4 --jinja -ngl 99 -c ${qwen4Ctx} --parallel 1 -fa on \
      --load-mode none -ub 2048 -b 2048 \
      --spec-type draft-mtp --spec-draft-n-max 2 \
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
in {
  system = [ llama qwen4-server qwen4-claude qwen4-codex qwen4-autolith qwen4-stop ];
}
