#!/bin/bash
# 아무것도 없는 Apple Silicon Mac에 로컬 LLM 데몬을 설치하고 띄운다. 다시 실행해도 된다.
# 실행 파일은 ~/.local-llm 에 복사해 쓰므로, 설치 뒤 받은 폴더는 지워도 된다.
set -euo pipefail

LABEL=local.llm
BASE=http://127.0.0.1:8100
BREW=/opt/homebrew/bin/brew
MODEL_CACHE=$HOME/.cache/huggingface/hub/models--unsloth--Qwen4-35B-A3B-GGUF
APP=$HOME/.local-llm
CONFIG=$HOME/.config/splash
LORA=$CONFIG/qwen4-multilingual-fix/peft
LORA_URL=https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA/resolve/7aa8b663942e660f6b672b4584799778d4dac50c/peft
PLIST=$HOME/Library/LaunchAgents/$LABEL.plist
LOG=$HOME/Library/Logs/local-llm.log
DOMAIN=gui/$(id -u)
DIR=$(cd "$(dirname "$0")" && pwd -P)

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\n오류: %s\n' "$*" >&2; exit 1; }
ready() { curl -fs -m 5 -o /dev/null "$BASE/ready"; }

say "환경 확인"
[ "$(id -u)" -ne 0 ] || die "sudo 없이 실행하세요."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ] || die "Apple Silicon Mac이 필요합니다."
[ "$(sysctl -n hw.memsize)" -ge $((32 << 30)) ] || die "메모리 32GB 이상이 필요합니다(서버가 최대 20GB 사용)."
# 모델 37GB + 디스크 캐시 최대 16GB
if [ ! -d "$MODEL_CACHE" ] && [ "$(df -k "$HOME" | awk 'NR==2 {print $4}')" -lt $((55 * 1024 * 1024)) ]; then
  die "디스크 여유 공간이 55GB 이상 필요합니다."
fi

if [ ! -x "$BREW" ]; then
  say "Homebrew 설치 (관리자 암호를 묻습니다)"
  installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)
  /bin/bash -c "$installer"
fi

say "Splash 설치"
"$BREW" tap incoai/tap
"$BREW" trust --formula incoai/tap/splash
"$BREW" list --formula incoai/tap/splash >/dev/null 2>&1 || "$BREW" install incoai/tap/splash

say "API 키와 한국어 LoRA 준비"
mkdir -p "$LORA" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
chmod 700 "$CONFIG"
[ -s "$CONFIG/api-key" ] || (umask 077; openssl rand -hex 20 > "$CONFIG/api-key")
fetch() { # 파일명 sha256
  if ! echo "$2  $LORA/$1" | shasum -a 256 -c - >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$LORA/$1.part" "$LORA_URL/$1"
    echo "$2  $LORA/$1.part" | shasum -a 256 -c - >/dev/null || die "$1 체크섬이 다릅니다."
    mv "$LORA/$1.part" "$LORA/$1"
  fi
}
fetch adapter_config.json 1cd436a4aa52163a4912aa2df58c50699f6610045667366bbed3e3f9a838a353
fetch adapter_model.safetensors 44c9f9d63173599aee0dc6cde6e71a9063450079a50f1046540afb52ec2b6ba7

say "~/.local-llm 에 파일 복사"
if [ "$DIR" != "$(mkdir -p "$APP" && cd "$APP" && pwd -P)" ]; then
  # 고쳐 쓰던 실행 옵션을 덮어쓰기 전에 남겨 둔다.
  if [ -f "$APP/serve.sh" ] && ! cmp -s "$DIR/serve.sh" "$APP/serve.sh"; then
    cp "$APP/serve.sh" "$APP/serve.sh.bak"
    echo "기존 serve.sh 는 $APP/serve.sh.bak 에 남겼습니다."
  fi
  for f in install.sh serve.sh "$LABEL.plist" README.md; do cp "$DIR/$f" "$APP/$f"; done
fi
chmod +x "$APP/install.sh" "$APP/serve.sh"

say "기존 데몬 정리"
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
for _ in $(seq 40); do launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1 || break; sleep 1; done
if lsof -nP -iTCP:8100 -sTCP:LISTEN; then die "위 프로세스가 8100 포트를 쓰고 있습니다. 끄고 다시 실행하세요."; fi

say "모델 준비 (처음이면 약 37GB 다운로드, 끊기면 다시 실행)"
# 데몬은 --offline으로만 뜨므로, 같은 설정을 --offline만 빼고 한 번 띄워 모델을 받는다.
sh -c "$(sed 's/ --offline//' "$APP/serve.sh")" &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT
until ready; do
  kill -0 $pid 2>/dev/null || die "모델 준비에 실패했습니다. 위 메시지를 확인하세요."
  sleep 3
done
kill $pid
wait $pid || true
trap - EXIT

say "데몬 등록"
tmp=$(mktemp)
cp "$APP/$LABEL.plist" "$tmp"
# plutil -replace는 배열 항목을 바꾸지 않고 끼워 넣으므로 지우고 넣는다.
plutil -remove ProgramArguments.0 "$tmp"
plutil -insert ProgramArguments.0 -string "$APP/serve.sh" "$tmp"
plutil -replace StandardOutPath -string "$LOG" "$tmp"
plutil -replace StandardErrorPath -string "$LOG" "$tmp"
install -m 644 "$tmp" "$PLIST"
rm -f "$tmp"
launchctl enable "$DOMAIN/$LABEL"
launchctl bootstrap "$DOMAIN" "$PLIST"
for _ in $(seq 100); do ready && break; sleep 3; done
ready || die "데몬이 5분 안에 준비되지 않았습니다. 로그: $LOG"
curl -fs -m 10 -o /dev/null -H @- "$BASE/v1/models" <<< "Authorization: Bearer $(cat "$CONFIG/api-key")" ||
  die "서버는 떴지만 API 키 인증에 실패했습니다. 로그: $LOG"

cat <<DONE

완료. 로그인할 때마다 자동으로 뜹니다.
  주소    $BASE/v1
  API 키  $CONFIG/api-key
  설정    $APP/serve.sh
  로그    $LOG
  중지    launchctl bootout $DOMAIN/$LABEL
DONE
