# Pukka — Demo Day Runbook & Contingencies

One-page field guide for the graded demo. Print it. The golden rule:

> **Anything can fail and you can still demo.** Clearing the Scanner address in
> the app drops the entire scan flow onto `MockPiClient` — a full, repeatable,
> hardware-free demo. Same for the catalog (clear the Database address →
> `MockCatalogClient`). Hardware is the *upgrade*, the mock is the *floor*.

---

## 0. The graceful-degradation ladder (memorize this)

Run at the highest tier that works. Drop a tier the moment something breaks —
don't debug hardware in front of judges.

| Tier | What's running | How to get here |
|---|---|---|
| **A — Full hardware** | Phone → main Pi → camera + weight workers, real sensors | All 3 Pis up, app Scanner address = main Pi |
| **B — Mock app, real story** | App runs the whole flow on `MockPiClient`; no Pis needed | **Clear** the Scanner address in Settings → Account → Scanner |
| **C — Canned video** | Screen recording of a clean Tier-A run | Play the pre-recorded scan |

There is **no partial-hardware tier**: `default_pipeline()` is all-real
(`PUKKA_ROLE=main`) or all-mock (`PUKKA_ROLE` unset). If *any one* Pi dies and
you can't revive it fast, **go to Tier B** — don't try to half-fix the mesh.

**Record a Tier-C video the night before.** It costs nothing and is your
absolute backstop.

---

## 1. Pre-demo setup checklist

- [ ] All 3 Pis powered (each on its own supply / power bank).
- [ ] LAN up (travel router *or* hotspot — see §4). Phone + 3 Pis all joined.
- [ ] Health checks pass (from a laptop on the same WiFi):
  - [ ] `curl http://<main-pi>:8080/ping`  → `{"ok": true}`
  - [ ] `curl http://<cam-pi>:8080/ping`   → role `camera_worker`
  - [ ] `curl http://<weight-pi>:8080/ping`→ role `weight_worker`
  - [ ] From the **main Pi**, curl *both* workers (this is the link that breaks first).
- [ ] App Scanner address set to main Pi; tap ping → green.
- [ ] Catalog backend up: `curl http://<host>:${CATALOG_PORT:-8000}/stats`; app Database address set, seed shoe present.
- [ ] One full real scan completed end-to-end (genuine result).
- [ ] One full **Tier-B** scan completed (Scanner address cleared) — confirm the mock still works.
- [ ] Phone charged >80%, laptop charged, power strip + power banks packed.
- [ ] Tier-C video on the phone, playable offline.
- [ ] Demo shoe(s) physically present and staged.

---

## 2. Contingency table — symptom → on-the-spot fix

| Symptom | Likely cause | Fix at the booth |
|---|---|---|
| App ping to Scanner is red | Wrong address / Pi not on LAN / mDNS not resolving | Re-type the main Pi's **IP** (not `.local`); confirm it joined the WiFi; if no luck → **Tier B** (clear address) |
| Scan starts, then "capture failed" | A **worker Pi** unreachable (main times out on it) | curl that worker from the main Pi; power-cycle it; if not instant → **Tier B** |
| Scan hangs, progress bar stuck | WebSocket dropped, or sensor read blocking | Auto-fails after ~20s of silence → tap **Try again**; if it recurs → **Tier B** |
| Result is "inconclusive" | Lighting / partial capture | Rescan with steady lighting; if it keeps happening, **Tier B** gives clean genuine/counterfeit |
| Camera not detected (main or Pi 2) | picamera2 / ribbon cable loose | Reseat the camera ribbon, reboot that Pi; else **Tier B** |
| Spectral read fails (main Pi) | AS7263 I²C not found | Reseat I²C wiring, `i2cdetect -y 1`; else **Tier B** |
| Weight is wild / negative | HX711 not tared / load cell knocked | Restart `weight_worker` (re-tares at startup); keep platform empty during tare; else **Tier B** |
| A Pi won't boot | SD corruption / power | Swap to **spare flashed SD card**; if none → **Tier B** |
| Hotspot dies | Battery / data / toggle | Bring up backup LAN (§4); Pis with same-SSID rejoin automatically; else **Tier B** |
| "Add a shoe" / Registry fails | Catalog backend down or port taken | See §3; or clear Database address → mock catalog |
| Whole app misbehaves | — | Force-quit, relaunch; worst case **Tier C** video |

---

## 3. Catalog backend gotchas

- Default host port is **8000**, but a prior course-lab container
  (`server-webserver-1`) auto-starts on Docker boot and **holds 8000**. Don't
  stop it — start the catalog on another port: `CATALOG_PORT=8001 docker compose up --build`,
  and set the app's Database address to `<host>:8001`.
- If the catalog is flaky, **clear the Database address** in Settings →
  Account → Database → app falls back to `MockCatalogClient`. Registry/add-shoe
  still demo fine.
- Confirm the **seed shoe** is loaded (`backend/app/seed.py`) so the registry
  isn't empty on screen.

---

## 4. Network variants — pick ONE primary, keep the other as backup

The scan is **all LAN**; it needs **no internet**. A hotspot/router only has to
connect phone + 3 Pis on one subnet, no client isolation.

**Variant R — Travel router (recommended primary).** Stable SSID + DHCP
reservations → use **static IPs**. Survives reboots, needs no internet.
```bash
# main Pi
export PUKKA_ROLE=main
export PUKKA_CAMERA_WORKER_URL=http://192.168.8.21:8080   # Pi 2
export PUKKA_WEIGHT_WORKER_URL=http://192.168.8.22:8080   # Pi 3
python main.py
# app Scanner address: 192.168.8.20:8080
```

**Variant H — Phone hotspot (backup).** iPhone hotspots use `172.20.10.x` and
assign IPs in join order → **IPs are unstable**, so use **`.local` mDNS names**:
```bash
# main Pi
export PUKKA_ROLE=main
export PUKKA_CAMERA_WORKER_URL=http://pukka-cam.local:8080
export PUKKA_WEIGHT_WORKER_URL=http://pukka-weight.local:8080
python main.py
# app Scanner address: pukka-pi.local:8080
```

**Fast hotspot failover:** set the backup phone's hotspot to the **same SSID +
same password** (iPhone: General → About → Name = SSID). When the primary dies,
turn on the backup; Pis configured in Variant H rejoin with no reconfiguration.

> Rule of thumb: **router → static IPs; phone hotspot → `.local` names.**
> Do **not** use UCSD-PROTECTED / enterprise — client isolation breaks the
> main↔worker links and mDNS is usually blocked.

---

## 5. Quick command reference

```bash
# Health
curl http://<host>:8080/ping

# Restart a worker (re-tares the scale on weight Pi)
export PUKKA_ROLE=camera_worker && python worker.py     # Pi 2
export PUKKA_ROLE=weight_worker && python worker.py     # Pi 3

# I2C sanity (main Pi, spectral)
i2cdetect -y 1

# Catalog on an alternate port
CATALOG_PORT=8001 docker compose up --build
```

App escape hatches (Settings → Account):
- **Scanner address blank** → MockPiClient (Tier B full scan demo).
- **Database address blank** → MockCatalogClient (registry demo).

---

## 6. Roles during the demo

Assign before you start so nobody scrambles:
- **Driver** — runs the app, narrates, controls the scan.
- **Pi/network wrangler** — watches the 3 Pis + LAN, runs health checks, executes failover.
- **Hardware** — handles the shoe, lighting, sensor placement.

If the wrangler can't fix a fault in ~30 seconds, they call **"mock"** and the
driver clears the Scanner address — the demo continues without a beat.
