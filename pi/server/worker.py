"""
Pukka worker server.

Runs on satellite Pis. In the current two-Pi build, the app-facing Pi 4 reads
camera + spectral locally, and a separate weight Pi exposes HX711 readings.

    Optional camera-only Pi:
        export PUKKA_ROLE=camera_worker
        python worker.py            # POST /sensor/image/{capture_id}

    Weight-scale Pi:
        export PUKKA_ROLE=weight_worker
        python worker.py            # GET  /sensor/weight

Both bind 0.0.0.0:8080, same as main.py, so the avahi/firewall setup is
identical on every Pi. The phone never talks to a worker directly; only the
main Pi does.
"""

from __future__ import annotations

import base64
import logging

from fastapi import FastAPI, HTTPException

import config

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("pukka-worker")

app = FastAPI(title="Pukka Worker", version="0.1.0")


@app.get("/ping")
async def ping():
    return {"ok": True, "service": "pukka-worker", "role": config.ROLE}


if config.ROLE == "camera_worker":
    from sensors import PiCameraCapture

    _camera = PiCameraCapture(prefix="cam2")

    @app.post("/sensor/image/{capture_id}")
    async def sensor_image(capture_id: str):
        """Capture stills and return them base64-encoded for the main Pi."""
        try:
            paths = await _camera.capture(capture_id, lambda _p: None)
        except Exception as e:
            log.exception("camera capture failed")
            raise HTTPException(status_code=500, detail=f"cameraFailed: {e}")

        images = []
        for path in paths:
            with open(path, "rb") as f:
                images.append(base64.b64encode(f.read()).decode("ascii"))
        log.info("camera_worker: returned %d image(s) for %s", len(images), capture_id)
        return {"images": images, "count": len(images)}


elif config.ROLE == "weight_worker":
    from sensors import HX711WeightReader

    _scale = HX711WeightReader()

    @app.get("/sensor/weight")
    async def sensor_weight():
        """Read all load cells: per-cell grams (for balance) plus the total."""
        try:
            cells = await _scale.read_cells("worker")
        except Exception as e:
            log.exception("weight read failed")
            raise HTTPException(status_code=500, detail=f"weightFailed: {e}")
        total = round(sum(cells.values()), 1)
        log.info("weight_worker: total %.1f g | cells %s", total, cells)
        return {"grams": total, "cells": cells}


else:
    @app.get("/sensor/{_rest:path}")
    async def misconfigured(_rest: str):
        raise HTTPException(
            status_code=500,
            detail=(
                "PUKKA_ROLE must be 'camera_worker' or 'weight_worker' to run "
                f"worker.py (got '{config.ROLE}'). For the main Pi run main.py."
            ),
        )


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("worker:app", host="0.0.0.0", port=8080, reload=False)
