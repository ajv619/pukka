# Pukka Pi server

FastAPI service that exposes the Pukka scanner over HTTP + WebSocket.
The iOS app (`Pukka/Core/PiClient.swift`) talks to this. Bonjour/mDNS
handles discovery so the phone never needs the Pi's IP.

> **Working on hardware (camera, spectral, load cell, or auth model)?** You only edit `server/sensors.py`. Skim Steps 1–3 to get the server running, then jump to Step 4.

## Quickstart for teammates

Follow this top to bottom. About 10 min on a laptop, 15 on a fresh Pi.

### 1. Install prerequisites

You need:

- Python 3.10 or newer (`python3 --version` to check)
- `jq` for the curl smoke test
- `websocat` if you want to watch live progress over WebSocket

```bash
# macOS
brew install jq websocat

# Raspberry Pi / Ubuntu
sudo apt update && sudo apt install -y jq python3-venv
# websocat: `cargo install websocat`, or grab a release binary from
# https://github.com/vi/websocat/releases
```

### 2. Clone and run the server

```bash
git clone <repo-url> && cd Pukka/pi/server
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python main.py            # binds 0.0.0.0:8080
```

You should see `Uvicorn running on http://0.0.0.0:8080`.

### 3. Smoke test the mocks

In a second terminal:

```bash
curl http://localhost:8080/ping
# {"ok":true,"service":"pukka","version":"0.1.0"}

cid=$(curl -s -X POST http://localhost:8080/capture | jq -r .captureID)
sleep 2
curl http://localhost:8080/capture/$cid/status
curl -X POST http://localhost:8080/capture/$cid/authenticate
sleep 3
curl http://localhost:8080/capture/$cid/result
```

Live progress over WebSocket:

```bash
cid=$(curl -s -X POST http://localhost:8080/capture | jq -r .captureID)
websocat ws://localhost:8080/capture/$cid/progress
```

If the WebSocket ticks through `capturing → captured → authenticating → done`, the mocks are working end-to-end and you're ready to swap in real code.

### 4. Plug in your code

Open `server/sensors.py`. Find the mock you're replacing:

- **Camera** → `MockImageCapture.capture(capture_id, on_progress) -> list[str]`
- **Spectral** → `MockSpectralReader.read(capture_id, on_progress) -> list[float]`
- **Load cell** → `MockWeightReader.read(capture_id) -> float`
- **Auth model** → `MockAuthenticator.authenticate(frames, on_progress) -> ScanResult`

Rules:

1. **Match the signature.** No subclassing — Python duck-types it against the `Protocol` classes above the mocks.
2. **Call `on_progress(p)`** with `p` between `0.0` and `1.0`, monotonically increasing. Don't call it after the function returns. The iOS app draws its progress bar straight from these ticks, so be generous (every ~5% is fine).
3. **Raise on failure** with a clear message. The server catches it and reports `captureFailed` or `authenticationFailed` — the user sees a "Scan failed, try again" sheet on the phone, so the message matters.
4. **Update `default_pipeline()`** at the bottom of `sensors.py` to return your class instead of the `Mock`. Nothing in `main.py` changes.

Rerun Step 3 to confirm everything still works end-to-end with your code wired in.

### 5. Test from another machine (Pi only)

Once the server's running on a Pi with Bonjour installed (see next section), hit it from a laptop or phone on the same WiFi:

```bash
curl http://pukka-pi.local:8080/ping
```

If that times out: confirm you're on the same network, the hostname is set, and the firewall allows port 8080.

## Option B: Pi 4 main + weight worker

The single-Pi quickstart above runs every sensor on one box. The current demo
build splits the scanner across **two Pis**: the app-facing Pi 4 orchestrates
the scan and reads the top camera + spectral sensor locally, while a separate
weight-scale Pi supplies HX711 readings over HTTP. The iPhone only ever talks to
the **camera/spectral Pi 4 main**.

```
iPhone ──▶ Pi 4 MAIN (top camera + AS7263 spectral)   main.py, PUKKA_ROLE=main
                │  GET /sensor/weight  ──▶ Weight Pi   worker.py, weight_worker
```

The same codebase runs on both Pis — only environment variables differ
(see `server/config.py`). `main.py` is unchanged; the role just decides which
drivers `default_pipeline()` wires in.

### Per-Pi setup

On **every** Pi: clone the repo, make a venv, then install the base deps plus
only the hardware libs that Pi needs (`server/requirements-pi.txt` lists which):

```bash
cd Pukka/pi/server
python3 -m venv .venv --system-site-packages   # site packages so picamera2 is visible
source .venv/bin/activate
pip install -r requirements.txt
# then the hardware libs for THIS Pi — see requirements-pi.txt comments
```

**Pi 4 main** (top camera + AS7263 spectral):

```bash
sudo apt install -y python3-picamera2
pip install adafruit-blinka adafruit-circuitpython-as726x Pillow numpy
export PUKKA_ROLE=main
export PUKKA_WEIGHT_WORKER_URL=http://pukka-weight.local:8080
python main.py
```

**Weight-scale Pi**:

```bash
pip install RPi.GPIO hx711
export PUKKA_ROLE=weight_worker
python worker.py     # tares the load cells on first read — keep platform empty
```

Leave `PUKKA_ROLE` unset to get the all-mock dev server (the Step 3 smoke test).

### Capturing demo baselines

Before using the baseline authenticator, capture one authentic and one
counterfeit baseline from the camera/spectral Pi 4 while the weight worker is
running:

```bash
cd ~/Pukka/pi/server
source .venv/bin/activate
export PUKKA_WEIGHT_WORKER_URL=http://pukka-weight.local:8080

# Put the authentic shoe on the scanner:
python capture_baseline.py authentic

# Swap to the counterfeit shoe:
python capture_baseline.py counterfeit
```

Each run captures the top image, total weight, one generic spectrum, and then
prompts you to place the covered spectral sensor on:

- black leather
- white leather
- suede

Those material readings are stored inside `baselines.json` as real-vs-fake
spectral pairs, for example authentic black leather versus counterfeit black
leather. During a scan, the authenticator chooses the closest material pair and
scores the live spectrum against the authentic and counterfeit versions of that
same material. The iOS app now asks you to scan black leather, white leather,
and suede during the live scan, then the server averages those material-pair
scores before returning the verdict.

This writes `baselines.json` and copies baseline images into `baseline_images/`.
Those files are generated hardware data and are ignored by git. If you need the
old quick capture with no material prompts, add `--skip-materials`.

### Optional material classifier debug

The main demo no longer needs a separate material-only classifier file. The
real-vs-fake material comparison comes from `capture_baseline.py` and
`baselines.json`.

If you only want to debug whether the AS7263 can tell black leather, white
leather, and suede apart as material types, you can still write the optional
`material_baselines.json` file:

```bash
cd ~/Pukka/pi/server
source .venv/bin/activate

python capture_material_baseline.py black_leather
python capture_material_baseline.py white_leather
python capture_material_baseline.py suede
```

This writes `material_baselines.json`, which is generated hardware data and is
ignored by git. This is a sensor debug helper, not the real/fake decision path.

The spectral reader turns on the AS7263 board's built-in driver LED only while
sampling, then turns it off afterward. Defaults are intentionally dim for the
covered sensor rig:

```bash
export PUKKA_SPECTRAL_DRIVER_LED_CURRENT_MA=12.5
export PUKKA_SPECTRAL_GAIN=16
export PUKKA_SPECTRAL_INTEGRATION_MS=100
```

If readings are still too high, lower gain first:

```bash
export PUKKA_SPECTRAL_GAIN=3.7
```

### Wiring + pins

Pins live in `server/config.py` (`LOAD_CELLS`) on the weight Pi: cell 1 = DOUT 5
/ SCK 6, cell 2 = DOUT 13 / SCK 19. A third cell entry is left commented out
until that HX711 is wired and responding. The AS7263 is plain I2C (SDA/SCL) on
the camera/spectral Pi 4; enable I2C with `sudo raspi-config` → Interface
Options → I2C. Enable the camera interface on that Pi too.

### Per-cell readings + balance

The weight Pi reads **each load cell separately** and returns both the per-cell
grams and the total, so you can check whether the shoe is sitting evenly:

```bash
curl http://pukka-weight.local:8080/sensor/weight
# For raw local debugging on the weight Pi, run load_test.py.
```

The scan pipeline consumes the summed weight. Per-cell values are still useful
when running the local load-cell test scripts on the weight Pi.

### Calibrating the load cells (do this on the hardware)

Calibration is the shared `WEIGHT_SCALE` (raw counts per pound) in `config.py`,
currently `-250000` from the tested rig. `LOAD_CELL_SIGNS` flips cells whose raw
reading moves in the opposite direction under load. The driver tares
automatically on first read, so **start the weight worker with the platform
empty**. To recalibrate:

1. Start empty (auto-tare), then place a known weight on the platform.
2. Read raw counts and compute `SCALE = raw_counts / pounds`.
3. Put the value in `WEIGHT_SCALE` in `config.py` and restart.

Tune `PUKKA_SPECTRAL_GAIN`, `PUKKA_SPECTRAL_INTEGRATION_MS`, and
`PUKKA_SPECTRAL_DRIVER_LED_CURRENT_MA` the same way for your lighting.

> **Heads up on the drivers:** the camera/spectral/HX711 code is a first pass
> written to your part numbers — it needs a real run on the hardware. The most
> likely thing to adjust is the AS7263 channel property names in
> `AS726xSpectralReader` (they vary by library version) and the calibration
> numbers above.

## Bonjour setup on the Pi

This is what lets the iPhone discover the Pi without typing an IP. Skip if you're only running on your laptop.

### Set the Pi's hostname

With multiple Pis on one network, give each a **unique** hostname so they don't
collide and so the main Pi can reach the weight worker by name. Use the names
the main Pi's `PUKKA_WEIGHT_WORKER_URL` env var expects:

- Camera/spectral main Pi → `pukka-pi`
- Weight Pi → `pukka-weight`

```bash
sudo raspi-config        # System Options → Hostname → <name from above>
# headless equivalent (run on each Pi with its own name):
sudo hostnamectl set-hostname pukka-pi
sudo reboot
```

### Install the avahi service

```bash
sudo apt install -y avahi-daemon
sudo cp avahi/pukka.service /etc/avahi/services/pukka.service
sudo systemctl restart avahi-daemon
```

### Open the firewall (if `ufw` is enabled)

```bash
sudo ufw allow 8080/tcp
```

### Confirm discovery from your laptop

On macOS:

```bash
dns-sd -B _pukka._tcp .
```

You should see `pukka-pi` in the list. Then `curl http://pukka-pi.local:8080/ping` should return `{"ok": true, ...}`.

## Architecture

```
iPhone (LANPiClient)        Pi (this server)
       │
       │  Bonjour: _pukka._tcp  ◀───── avahi-daemon publishes pukka.service
       │
       │  POST /capture        ─────▶ kicks off image + spectral + weight reads
       │  WS /capture/{id}/progress  ◀── streams {phase, progress}
       │  POST /capture/{id}/authenticate ▶ runs Authenticator over frames
       │  GET  /capture/{id}/result  ◀── final ScanResult JSON
```

Two-phase (capture, then authenticate) matches the iOS protocol exactly. Progress is exposed both ways: poll `GET /capture/{id}/status` if you want plain HTTP, or open the WebSocket if you want push updates.

## JSON contract reference

`POST /capture` →
```json
{"captureID": "1f3b6d2a-..."}
```

`GET /capture/{id}/status` / WebSocket message →
```json
{"captureID": "1f3b6d2a-...", "phase": "capturing", "progress": 0.42}
```

Phases: `queued` → `capturing` → `captured` → `authenticating` → `done` (or `failed` / `cancelled` at any point).

`GET /capture/{id}/result` →
```json
{
  "verdict": "genuine",
  "confidence": 0.93,
  "notes": "All features matched the reference library.",
  "detectedBrand": "Nike",
  "detectedModel": "Air Jordan 1 Retro High"
}
```

Field names match `ScanResult` in `Pukka/Core/Models.swift` exactly. If you change one side, change the other.

## Why this shape (vs. MQTT)

For a one-Pi-to-one-phone discrete scan event, REST + WebSocket beats MQTT: no broker to run, easy to debug with curl, and FastAPI gives you both transports out of the box. If you later want telemetry to multiple subscribers (a dashboard, a cloud relay, a second phone), drop in a Mosquitto broker and publish the same status snapshots — but don't pay that cost until you have a feature that needs it.

## Pointing the app at this server

The iOS app talks to this server as soon as you give it an address — no rebuild:

1. Run the app, go to the **Account** tab → **Scanner** section.
2. Type the server's address into **Scanner address**:
   - On a Pi with Bonjour set up: `pukka-pi.local`
   - Or the raw IP / `host:port`: `192.168.1.50` or `192.168.1.50:8080`
   - In the iOS **Simulator** talking to a server on the same Mac: `localhost`
3. Tap **Test connection** — it should flip to **Connected**.
4. Run a scan. It now drives the real `/capture → /authenticate → /result` flow.

Leave the field **blank** to fall back to the built-in demo (no hardware needed).

## Next steps

- [ ] Replace mocks in `sensors.py` with the real camera / spectral / load-cell code.
- [x] Wire `LANPiClient.capture` / `LANPiClient.authenticate` — done (HTTP + WebSocket, see `Pukka/Core/PiClient.swift`).
- [ ] Add a systemd unit so the server starts on boot.
- [ ] (Optional) Implement real Bonjour resolution in `PiBrowser` so the app auto-discovers the Pi instead of typing an address.
- [ ] Decide whether to add a cloud relay for remote scans (see README in repo root).
