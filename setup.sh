#!/bin/bash
# lan-audio setup — stream audio from a sender machine to a receiver over LAN
# Run this script on the RECEIVER (the machine with the headset/speakers)

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log()  { echo -e "${GREEN}✓${NC} $1"; }
info() { echo -e "${CYAN}→${NC} $1"; }
warn() { echo -e "${YELLOW}!${NC} $1"; }
die()  { echo -e "${RED}✗ $1${NC}"; exit 1; }

echo -e "\n${BOLD}lan-audio setup${NC}"
echo "────────────────────────────────────────"

# ── Dependencies ─────────────────────────────────────────────────────────────
for cmd in pactl ssh; do
  command -v "$cmd" &>/dev/null || die "Missing dependency: $cmd"
done

if ! command -v sshpass &>/dev/null; then
  info "Installing sshpass..."
  sudo pacman -S --noconfirm sshpass 2>/dev/null || \
  sudo apt-get install -y sshpass 2>/dev/null || \
  sudo dnf install -y sshpass 2>/dev/null || \
  die "Could not install sshpass — install it manually and re-run"
fi
log "Dependencies OK"

# ── Sender details ────────────────────────────────────────────────────────────
echo ""
read -rp "Sender machine IP (e.g. 192.168.1.100): " SENDER_IP
read -rp "Sender SSH user: " SENDER_USER
read -rsp "Sender SSH password: " SENDER_PASS
echo ""

SSH="sshpass -p $SENDER_PASS ssh -o StrictHostKeyChecking=no ${SENDER_USER}@${SENDER_IP}"

info "Testing SSH connection to sender..."
$SSH "echo ok" &>/dev/null || die "Cannot SSH into ${SENDER_USER}@${SENDER_IP} — check IP, user and password"
log "SSH connection OK"

# ── Pick receiver sink ────────────────────────────────────────────────────────
echo ""
info "Available output devices on this machine (receiver):"
echo ""
SINKS=()
while IFS= read -r line; do
  IDX=$(echo "$line" | awk '{print $1}')
  NAME=$(echo "$line" | awk '{print $2}')
  SINKS+=("$NAME")
  echo "  [$((${#SINKS[@]} - 1))] $NAME"
done < <(pactl list short sinks | grep -v monitor)

echo ""
read -rp "Select output device number [0]: " SINK_CHOICE
SINK_CHOICE=${SINK_CHOICE:-0}
RECEIVER_SINK="${SINKS[$SINK_CHOICE]}"
[ -z "$RECEIVER_SINK" ] && die "Invalid selection"
log "Receiver sink: $RECEIVER_SINK"

# ── Port ─────────────────────────────────────────────────────────────────────
PORT=4713
read -rp "TCP port to use [$PORT]: " PORT_INPUT
PORT=${PORT_INPUT:-$PORT}

# ── Detect receiver IP facing the sender ─────────────────────────────────────
RECEIVER_IP=$(ip route get "$SENDER_IP" | awk '/src/ {for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')
[ -z "$RECEIVER_IP" ] && die "Could not determine receiver IP"
log "Receiver IP: $RECEIVER_IP"

# ── Configure receiver (this machine) ─────────────────────────────────────────
info "Configuring receiver..."
mkdir -p ~/.config/pipewire/pipewire-pulse.conf.d/
cat > ~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-receiver.conf << EOF
pulse.cmd = [
    { cmd = "load-module" args = "module-native-protocol-tcp auth-anonymous=1 port=${PORT}" flags = [] }
]
EOF

# Load now without restart
pactl load-module module-native-protocol-tcp auth-anonymous=1 port="$PORT" 2>/dev/null || true
log "Receiver configured (TCP listener on port $PORT)"

# ── Detect sender sink ────────────────────────────────────────────────────────
info "Detecting sender sinks..."
SENDER_LOCAL_SINK=$($SSH "pactl list short sinks | grep -v tunnel | head -1 | awk '{print \$2}'" 2>/dev/null)
[ -z "$SENDER_LOCAL_SINK" ] && die "Could not detect sender sinks"
log "Sender local sink: $SENDER_LOCAL_SINK"
TUNNEL_SINK="tunnel-sink.tcp:${RECEIVER_IP}:${PORT}"

# ── Configure sender ──────────────────────────────────────────────────────────
info "Configuring sender..."
$SSH "mkdir -p ~/.config/pipewire/pipewire-pulse.conf.d/" 2>/dev/null
$SSH "cat > ~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-sender.conf" << EOF
pulse.cmd = [
    { cmd = "load-module" args = "module-tunnel-sink server=tcp:${RECEIVER_IP}:${PORT} sink=${RECEIVER_SINK} latency_msec=100" flags = [] }
]
EOF

# Load now on sender
$SSH "pactl load-module module-tunnel-sink server=tcp:${RECEIVER_IP}:${PORT} sink=${RECEIVER_SINK} latency_msec=100 2>/dev/null; pactl set-default-sink $TUNNEL_SINK 2>/dev/null" || true
log "Sender configured (tunnel -> ${RECEIVER_IP}:${PORT})"

# ── Install laptop-audio switcher ─────────────────────────────────────────────
info "Installing laptop-audio command..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWITCHER_SRC="$SCRIPT_DIR/laptop-audio"

if [ ! -f "$SWITCHER_SRC" ]; then
  die "laptop-audio script not found at $SWITCHER_SRC"
fi

# Inject config into the installed copy
sed \
  -e "s|__LOCAL_SINK__|${SENDER_LOCAL_SINK}|g" \
  -e "s|__TUNNEL_SINK__|${TUNNEL_SINK}|g" \
  -e "s|__SENDER_USER__|${SENDER_USER}|g" \
  -e "s|__SENDER_IP__|${SENDER_IP}|g" \
  -e "s|__SENDER_PASS__|${SENDER_PASS}|g" \
  "$SWITCHER_SRC" | sudo tee /usr/local/bin/laptop-audio > /dev/null

sudo chmod +x /usr/local/bin/laptop-audio
log "Installed: /usr/local/bin/laptop-audio"

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}Setup complete!${NC}"
echo "────────────────────────────────────────"
echo -e "  ${CYAN}laptop-audio desktop${NC}  — send laptop audio to this machine"
echo -e "  ${CYAN}laptop-audio local${NC}    — send laptop audio to laptop speakers"
echo -e "  ${CYAN}laptop-audio status${NC}   — show current routing"
echo ""
echo -e "${YELLOW}Note:${NC} Config is persisted in PipeWire — survives reboots on both machines."
echo ""
