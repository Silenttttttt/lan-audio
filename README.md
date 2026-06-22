# lan-audio

Stream audio from one Linux machine to another over LAN. One command to switch routing. Survives reboots.

```
laptop-audio desktop   # route sender audio to the receiver's output device
laptop-audio local     # route sender audio back to its own speakers
laptop-audio toggle    # flip between the two
laptop-audio status    # show where audio is currently going
```

Built on PipeWire's native TCP tunneling — no extra daemons, no virtual cables, no JACK required.

---

## Requirements

- Both machines running **PipeWire** with `pipewire-pulse` (standard on Manjaro, Arch, Ubuntu 22.04+)
- Both machines on the same LAN

> `setup.sh` configures both machines automatically over SSH. If you'd prefer to configure them manually, see [How it works](#how-it-works) and write the PipeWire config files yourself.

---

## Setup

Run this on the **receiver** — the machine with the output device you want audio to play through.

```bash
git clone https://github.com/Silenttttttt/lan-audio
cd lan-audio
chmod +x setup.sh
./setup.sh
```

The script will:
1. Ask for the sender machine's IP and SSH credentials
2. List available audio output devices on the receiver and let you pick one
3. Configure PipeWire on both machines (persisted, survives reboots)
4. Install the `laptop-audio` command to `/usr/local/bin/`

Total setup time: ~30 seconds.

---

## How it works

```
[Sender machine]                       [Receiver machine]
  PipeWire                               PipeWire
  tunnel-sink ──── TCP:4713 ────────→  module-native-protocol-tcp
       ↑                                       ↓
  set-default-sink                      chosen output device
```

The sender loads a `module-tunnel-sink` that appears as a normal audio output device. When set as the default sink, all audio — system sounds, music, video — flows over TCP to the receiver and plays on its output device.

**Why it sounds so good:** PipeWire isn't just streaming raw PCM bytes over the socket — it clock-synchronizes both audio graphs, which is what gives it clean, glitch-free output rather than the drifting and crackling you'd expect from a naive network pipe. Audio at 48kHz stereo is only ~1.5 Mbps, so on a gigabit LAN there's essentially no congestion or jitter to fight. The 100ms buffer exists as a safety net; on a wired connection it almost never needs to fill.

The shell script itself only tells PipeWire which sink to use — once that's set, the shell is out of the picture and PipeWire owns the stream entirely.

Latency defaults to **100ms**, which is comfortable for most home networks. Tune it:

```bash
# On the sender machine:
pactl unload-module module-tunnel-sink
pactl load-module module-tunnel-sink \
  server=tcp:<receiver-ip>:4713 \
  sink=<receiver-sink-name> \
  latency_msec=60   # lower = less delay, higher = fewer dropouts
```

To make a latency change permanent, edit `~/.config/pipewire/pipewire-pulse.conf.d/10-lan-audio-sender.conf` on the sender and restart PipeWire:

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

**No audio after switching to receiver:**
Check the tunnel sink is visible on the sender: `pactl list short sinks | grep tunnel`. If missing, PipeWire may need a restart: `systemctl --user restart pipewire pipewire-pulse`.

**Crackling or dropouts:**
Increase `latency_msec` (try 150–200). Also check whether the machines are on the same switch or going through WiFi.

**SSH timeout on setup:**
Make sure the sender has `sshd` running: `sudo systemctl enable --now sshd`. Check its firewall allows inbound connections from your LAN subnet.

---

## License

MIT
