#!/bin/sh
# Qwen4-35B-A3B on Splash, http://127.0.0.1:8100/v1. Extra arguments go to `splash serve`.
set -eu
SPLASH_API_KEY=$(cat "$HOME/.config/splash/api-key")
export SPLASH_API_KEY
exec /opt/homebrew/bin/splash serve --model unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M \
  --host 127.0.0.1 --port 8100 --max-memory 20G --idle-release 10m \
  --max-concurrent-requests 2 --lora "$HOME/.config/splash/qwen4-multilingual-fix/peft" --max-cache-disk 16G --max-cache-disk-writes 50G --offline "$@"
