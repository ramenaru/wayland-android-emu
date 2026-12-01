set -u

AVD=""
GPU="auto"
CHECK_ONLY=0
INSTALL_DEPS=0
VERBOSE=0
SDK=""

RED=$'\033[31m'; GRN=$'\033[32m'; YLW=$'\033[33m'; BLU=$'\033[34m'; RST=$'\033[0m'
ok()   { echo "${GRN}[ OK ]${RST} $*"; }
warn() { echo "${YLW}[WARN]${RST} $*"; }
err()  { echo "${RED}[FAIL]${RST} $*"; }
info() { echo "${BLU}[INFO]${RST} $*"; }

usage() {
  cat <<'EOF'
Usage: bash emulator.sh [options]

  -a AVD    launch a specific AVD
  -g MODE   GPU mode: auto | host | software | angle
  -s SDK    set the SDK path manually
  -c        run checks only, don't launch
  -i        install missing libraries (uses sudo)
  -v        verbose emulator output
  -h        show this help
EOF
}

while getopts "a:g:s:civh" opt; do
  case $opt in
    a) AVD="$OPTARG" ;;
    g) GPU="$OPTARG" ;;
    s) SDK="$OPTARG" ;;
    c) CHECK_ONLY=1 ;;
    i) INSTALL_DEPS=1 ;;
    v) VERBOSE=1 ;;
    h) usage; exit 0 ;;
    *) exit 1 ;;
  esac
done

PROBLEMS=0

echo "== Session =="
SESSION="${XDG_SESSION_TYPE:-unknown}"
info "Session type: $SESSION"

if [ "$SESSION" = "wayland" ]; then
  if [ -z "${DISPLAY:-}" ]; then
    err "DISPLAY is empty, so XWayland is not running or not exported."
    echo "      Install it (xorg-xwayland / xwayland) and make sure your compositor starts it."
    echo "      Niri users: install xwayland-satellite and run it."
    PROBLEMS=$((PROBLEMS+1))
  else
    ok "XWayland available (DISPLAY=$DISPLAY)"
  fi
fi

if [ "${QT_QPA_PLATFORM:-}" = "wayland" ]; then
  warn "QT_QPA_PLATFORM=wayland is set globally; overriding to xcb for the emulator."
fi
export QT_QPA_PLATFORM=xcb

echo; echo "== Android SDK =="
find_sdk() {
  local c
  for c in "$SDK" "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" \
           "$HOME/Android/Sdk" "$HOME/Android/sdk" "$HOME/Packages/Android" \
           "$HOME/.android/sdk" "/opt/android-sdk" "/opt/android-sdk-linux" \
           "/usr/lib/android-sdk"; do
    [ -n "$c" ] && [ -x "$c/emulator/emulator" ] && { echo "$c"; return 0; }
  done
  local f
  f=$(find "$HOME" -maxdepth 5 -type f -name emulator -path "*/emulator/emulator" 2>/dev/null | head -n1)
  [ -n "$f" ] && { dirname "$(dirname "$f")"; return 0; }
  return 1
}

SDK_FOUND=$(find_sdk) || SDK_FOUND=""
if [ -z "$SDK_FOUND" ]; then
  err "Could not find the emulator binary."
  echo "      Install it in Android Studio: SDK Manager > SDK Tools > Android Emulator"
  echo "      or pass the path: bash emulator.sh -s /path/to/sdk"
  exit 1
fi
SDK="$SDK_FOUND"
export ANDROID_SDK_ROOT="$SDK"
export ANDROID_HOME="$SDK"
export PATH="$SDK/emulator:$SDK/platform-tools:$PATH"
ok "SDK: $SDK"

echo; echo "== Hardware acceleration (KVM) =="
if [ ! -e /dev/kvm ]; then
  err "/dev/kvm not found. Enable virtualization (VT-x / AMD-V / SVM) in BIOS and load kvm modules."
  PROBLEMS=$((PROBLEMS+1))
elif [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
  err "No read/write access to /dev/kvm."
  echo "      Fix: sudo usermod -aG kvm \$USER   (then log out and back in)"
  PROBLEMS=$((PROBLEMS+1))
else
  ok "/dev/kvm is accessible"
fi

echo; echo "== Libraries =="
PM=""; PKGS=""
if   command -v pacman  >/dev/null; then PM="pacman"; PKGS="libpulse nss libxkbfile libxcb xcb-util-cursor xorg-xwayland"
elif command -v apt-get >/dev/null; then PM="apt";    PKGS="libpulse0 libnss3 libxkbfile1 libxcb-cursor0 xwayland"
elif command -v dnf     >/dev/null; then PM="dnf";    PKGS="pulseaudio-libs nss libxkbfile xcb-util-cursor xorg-x11-server-Xwayland"
fi

EMU_BIN="$SDK/emulator/emulator"
QEMU_BIN=$(ls "$SDK"/emulator/qemu/linux-x86_64/qemu-system-x86_64* 2>/dev/null | head -n1)
MISSING=""
for b in "$QEMU_BIN" "$EMU_BIN"; do
  [ -n "$b" ] && [ -f "$b" ] || continue
  m=$(LD_LIBRARY_PATH="$SDK/emulator/lib64:$SDK/emulator/lib64/qt/lib:${LD_LIBRARY_PATH:-}" ldd "$b" 2>/dev/null | awk '/not found/ {print $1}')
  MISSING="$MISSING $m"
done
MISSING=$(echo "$MISSING" | tr ' ' '\n' | sort -u | grep -v '^$' || true)

if [ -n "$MISSING" ]; then
  err "Missing shared libraries:"
  echo "$MISSING" | sed 's/^/        /'
  PROBLEMS=$((PROBLEMS+1))
  NEED_INSTALL=1
else
  ok "No missing shared libraries detected"
  NEED_INSTALL=0
fi

if [ "$INSTALL_DEPS" = 1 ]; then
  case "$PM" in
    pacman) info "Running: sudo pacman -S --needed $PKGS"
            sudo pacman -S --needed $PKGS \
              || warn "pacman failed (404s usually mean stale mirrors). Try: sudo pacman -Syy (or -Syu) and rerun." ;;
    apt)    info "Running: sudo apt install $PKGS"; sudo apt-get install -y $PKGS ;;
    dnf)    info "Running: sudo dnf install $PKGS"; sudo dnf install -y $PKGS ;;
    *)      warn "Unknown package manager; install these manually: libpulse, nss, libxkbfile, xcb-util-cursor, xwayland" ;;
  esac
elif [ "$NEED_INSTALL" = 1 ] && [ -n "$PM" ]; then
  echo "      Rerun with -i to install, or run: ($PM) $PKGS"
fi

echo; echo "== Emulator accel check =="
"$EMU_BIN" -accel-check 2>&1 | sed 's/^/    /' || true

echo; echo "== GPU =="
GPU_INFO=$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -n3)
[ -n "$GPU_INFO" ] && echo "$GPU_INFO" | sed 's/^/    /'
if echo "$GPU_INFO" | grep -qi nvidia && [ "$SESSION" = "wayland" ] && [ "$GPU" = "auto" ]; then
  warn "NVIDIA + Wayland can crash with hardware GL. If the emulator dies, rerun with: -g software"
fi

GPU_ARGS=()
case "$GPU" in
  auto)     ;;
  host)     GPU_ARGS=(-gpu host) ;;
  software) GPU_ARGS=(-gpu swiftshader_indirect) ;;
  angle)    GPU_ARGS=(-gpu angle_indirect) ;;
  *) err "Unknown GPU mode: $GPU (use auto|host|software|angle)"; exit 1 ;;
esac

echo; echo "== Virtual devices =="
mapfile -t AVDS < <("$EMU_BIN" -list-avds 2>/dev/null | grep -v '^INFO' | grep -v '^$')
if [ ${#AVDS[@]} -eq 0 ]; then
  err "No AVDs found. Create one in Android Studio: Device Manager > + > Create Virtual Device"
  exit 1
fi
printf '    %s\n' "${AVDS[@]}"

if [ -z "$AVD" ]; then
  if [ ${#AVDS[@]} -eq 1 ]; then
    AVD="${AVDS[0]}"
  else
    echo; echo "Pick an AVD:"
    select a in "${AVDS[@]}"; do [ -n "${a:-}" ] && { AVD="$a"; break; }; done
  fi
fi
ok "Using AVD: $AVD"

echo
if [ "$PROBLEMS" -gt 0 ]; then
  warn "$PROBLEMS problem(s) found above. Launch may fail."
fi
if [ "$CHECK_ONLY" = 1 ]; then
  info "Checks only (-c); not launching."
  exit "$PROBLEMS"
fi

ARGS=(-avd "$AVD" "${GPU_ARGS[@]}")
[ "$VERBOSE" = 1 ] && ARGS+=(-verbose)

info "Launching: QT_QPA_PLATFORM=xcb emulator ${ARGS[*]}"
exec "$EMU_BIN" "${ARGS[@]}"
