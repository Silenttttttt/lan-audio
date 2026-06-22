#!/bin/bash
# Removes lan-audio config from both machines
# Run on the receiver machine

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

log() { echo -e "${GREEN}✓${NC} $1"; }
info() { echo -e "${CYAN}→${NC} $1"; }

INSTALLED="/usr/local/bin/laptop-audio"

if [ ! -f "$INSTALLED" ]; then
  echo -e "${RED}✗${NC} laptop-audio not installed — nothing to do"
  exit 1
fi

# Extract sender info from installed script
SENDER_USER=$(grep '__SENDER_USER__\|SENDER_USER=' "$INSTALLED" | grep -v '__' | head -1 | grep -oP "(?<=ssh -o StrictHostKeyChecking=no )\S+(?=@)" || true)
SENDER_IP=$(grep 'SSH_CMD' "$INSTALLED" | grep -oP '\d+\.\d+\.\d+\.\d+' | head -1)
SENDER_PASS=$(grep 'SSH_CMD' "$INSTALLED" | grep -oP "(?<=-p )\S+" | head -1)

echo ""
echo "This will remove lan-audio from this machine and ${SENDER_IP}."
read -rp "Continue? [y/N] " CONFIRM
[[ "$CONFIRM" =~ ^[Yy]$ ]] || exit 0

# Receiver cleanup
info "Cleaning up receiver..."
rm -f ~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-receiver.conf
pactl unload-module module-native-protocol-tcp 2>/dev/null || true
sudo rm -f /usr/local/bin/laptop-audio
log "Receiver cleaned up"

# Sender cleanup
if [ -n "$SENDER_IP" ] && [ -n "$SENDER_USER" ]; then
  info "Cleaning up sender (${SENDER_USER}@${SENDER_IP})..."
  SSH="sshpass -p $SENDER_PASS ssh -o StrictHostKeyChecking=no ${SENDER_USER}@${SENDER_IP}"
  $SSH "
    rm -f ~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-sender.conf
    LOCAL_SINK=\$(pactl list short sinks | grep -v tunnel | head -1 | awk '{print \$2}')
    pactl set-default-sink \"\$LOCAL_SINK\" 2>/dev/null
    pactl unload-module module-tunnel-sink 2>/dev/null || true
    echo ok
  " 2>/dev/null && log "Sender cleaned up" || echo "Could not reach sender — clean it manually"
fi

echo ""
echo "Done. Restart PipeWire on both machines to fully apply:"
echo "  systemctl --user restart pipewire pipewire-pulse"
echo ""
