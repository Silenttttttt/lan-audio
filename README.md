# lan-audio

Stream audio from one Linux machine to another over LAN. One command to switch routing. Survives reboots.

```
laptop-audio desktop   # laptop speakers → your headset on the other machine
laptop-audio local     # back to laptop speakers
laptop-audio toggle    # flip between the two
laptop-audio status    # where is audio going right now?
```

Built on PipeWire's native TCP tunneling — no extra daemons, no virtual cables, no JACK required.

---

## Requirements

- Both machines running **PipeWire** with `pipewire-pulse` (standard on Manjaro, Arch, Ubuntu 22.04+)
- **SSH access** from receiver → sender
- `sshpass` (installed automatically by `setup.sh` if missing)

---

## Setup

Run this on the **receiver** — the machine with the headset or speakers you want to hear audio through.

```bash
git clone https://github.com/Silenttttttt/lan-audio
cd lan-audio
chmod +x setup.sh
./setup.sh
```

The script will:
1. Ask for the sender machine's IP and SSH credentials
2. Show available audio output devices and let you pick one
3. Configure PipeWire on both machines (persisted, survives reboots)
4. Install the `laptop-audio` command to `/usr/local/bin/`

Total setup time: ~30 seconds.

---

## How it works

```
[Sender laptop]                        [Receiver desktop]
  PipeWire                               PipeWire
  tunnel-sink ──── TCP:4713 ────────→  module-native-protocol-tcp
       ↑                                       ↓
  set-default-sink                      your headset/speakers
```

The sender loads a `module-tunnel-sink` that appears as a normal audio output device. When selected as the default sink, all audio — system sounds, music, video — flows over TCP to the receiver and plays on its output device.

Latency defaults to **100ms**, which is comfortable for most use. Tune it:

```bash
# On the sender machine:
pactl unload-module module-tunnel-sink
pactl load-module module-tunnel-sink \
  server=tcp:<receiver-ip>:4713 \
  sink=<receiver-sink-name> \
  latency_msec=60   # lower = less delay, higher = fewer dropouts
```

For a permanent change, edit `~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-sender.conf` on the sender and restart PipeWire:

```bash
systemctl --user restart pipewire pipewire-pulse
```

---

## Uninstall

```bash
./uninstall.sh
```

Removes config from both machines and restores the sender's default audio output.

---

## Troubleshooting

**No audio after switching to desktop:**
Check the tunnel sink is visible on the sender: `pactl list short sinks | grep tunnel`. If missing, PipeWire may need a restart: `systemctl --user restart pipewire pipewire-pulse`.

**Crackling or dropouts:**
Increase `latency_msec` (try 150–200). Also check if the two machines are on the same switch vs. going through WiFi.

**SSH timeout on setup:**
Make sure the sender has `sshd` running: `sudo systemctl enable --now sshd`. Also check its firewall allows inbound connections from your LAN subnet.

---

## License

MIT
