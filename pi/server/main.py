"""
Pukka Pi server.

The iOS app (Pukka/Core/PiClient.swift) expects this exact surface:

    GET  /ping                              -> 200 OK
    POST /capture                           -> {"captureID": "<uuid>"}
    GET  /capture/{id}/status               -> {"phase": "...", "progress": 0.0..1.0}
    WS   /capture/{id}/progress             -> stream of status JSON, one per tick
    POST /capture/{id}/authenticate         -> 202 Accepted, kicks off auth
    GET  /capture/{id}/result               -> ScanResult JSON

Two-phase design (capture, then authenticate) matches PiClient.swift's
contract. Progress is exposed two ways: polling /status for clients that
prefer simple HTTP, and a WebSocket for clients that want push updates.
The iOS client can pick either. The WebSocket is the recommended path
because it removes polling latency.

Run locally:
    uvicorn main:app --host 0.0.0.0 --port 8080

The Pi binds 0.0.0.0 so phones on the same WiFi can reach it.
"""

from __future__ import annotations

import asyncio
import logging
import time
import uuid
from dataclasses import dataclass, field
from enum import Enum
from typing import Optional

from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.responses import JSONResponse

import config
from sensors import (
    CaptureFrames,
    Pipeline,
    ScanResult,
    default_pipeline,
)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("pukka")


# ---------- Job state ----------
#
# Every POST /capture creates a Job and stashes it in `jobs` keyed by id.
# The Job owns its asyncio Task, a current phase + progress, the captured
# frames once they exist, and the final ScanResult once auth finishes.
# WebSocket subscribers attach to job.subscribers; the runner fans out
# updates whenever phase or progress changes.

class Phase(str, Enum):
    queued = "queued"
    capturing = "capturing"
    captured = "captured"            # waiting for /authenticate
    material_scanning = "materialScanning"
    authenticating = "authenticating"
    done = "done"
    failed = "failed"
    cancelled = "cancelled"


TERMINAL_PHASES = frozenset({"done", "failed", "cancelled"})


@dataclass
class Job:
    id: str
    phase: Phase = Phase.queued
    progress: float = 0.0
    frames: Optional[CaptureFrames] = None
    result: Optional[ScanResult] = None
    error: Optional[str] = None
    task: Optional[asyncio.Task] = None
    subscribers: list[asyncio.Queue] = field(default_factory=list)
    created_at: float = field(default_factory=time.time)

    def snapshot(self) -> dict:
        d = {"captureID": self.id, "phase": self.phase.value, "progress": self.progress}
        if self.error:
            d["error"] = self.error
        return d

    def publish(self) -> None:
        """Push the current snapshot to every WebSocket subscriber.

        Synchronous on purpose: the only work is a non-blocking put per
        subscriber, so there's nothing to await. Calling it directly (rather
        than via asyncio.create_task) keeps progress updates strictly ordered
        and avoids leaking fire-and-forget tasks that the GC could reclaim
        mid-flight.
        """
        snap = self.snapshot()
        for q in list(self.subscribers):
            # Non-blocking put — if a subscriber is too slow, drop the
            # update rather than stall the pipeline.
            try:
                q.put_nowait(snap)
            except asyncio.QueueFull:
                log.warning("dropping update for slow subscriber on %s", self.id)


jobs: dict[str, Job] = {}
pipeline: Pipeline = default_pipeline()

# Finished jobs linger so a slow client can still GET /result, but they're
# evicted after this long so the dict doesn't grow forever on a long-running
# Pi. In-flight jobs (not in a terminal phase) are never evicted.
JOB_TTL_SECONDS = 600


def _prune_jobs() -> None:
    """Drop terminal jobs older than the TTL. Called on each new capture."""
    cutoff = time.time() - JOB_TTL_SECONDS
    stale = [
        jid for jid, j in jobs.items()
        if j.phase.value in TERMINAL_PHASES and j.created_at < cutoff
    ]
    for jid in stale:
        jobs.pop(jid, None)
    if stale:
        log.info("pruned %d finished job(s)", len(stale))


# ---------- Capture pipeline ----------
#
# Capture fans out the three sensor reads. Image dominates the timeline so
# its progress drives the published value; spectral + weight run alongside.

async def run_capture(job: Job) -> None:
    try:
        job.phase = Phase.capturing
        job.publish()

        # Progress callbacks for each sensor. We weight image at 100% of
        # the bar because it's the long pole; spectral + weight finish
        # before the camera does anyway.
        def on_image(p: float) -> None:
            job.progress = p
            job.publish()

        def on_spectral(_p: float) -> None:
            # Don't move the bar — image already drives it.
            pass

        image_task = asyncio.create_task(
            pipeline.image.capture(job.id, on_image)
        )
        spectral_task = asyncio.create_task(
            pipeline.spectral.read(job.id, on_spectral)
        )
        weight_task = asyncio.create_task(
            pipeline.weight.read(job.id)
        )

        image_paths, spectral, weight = await asyncio.gather(
            image_task, spectral_task, weight_task
        )

        job.frames = CaptureFrames(
            image_paths=image_paths,
            spectral_readings=spectral,
            weight_grams=weight,
        )
        job.phase = Phase.captured
        job.progress = 1.0
        job.publish()
        log.info("capture %s done: %d images, %d bands, %.1fg",
                 job.id, len(image_paths), len(spectral), weight)

    except asyncio.CancelledError:
        job.phase = Phase.cancelled
        job.publish()
        raise
    except Exception as e:
        log.exception("capture %s failed", job.id)
        job.phase = Phase.failed
        job.error = f"captureFailed: {e}"
        job.publish()


async def run_authenticate(job: Job) -> None:
    try:
        if job.frames is None:
            raise RuntimeError("authenticate called before capture finished")

        job.phase = Phase.authenticating
        job.progress = 0.0
        job.publish()

        def on_auth(p: float) -> None:
            job.progress = p
            job.publish()

        result = await pipeline.authenticator.authenticate(job.frames, on_auth)
        job.result = result
        job.phase = Phase.done
        job.progress = 1.0
        job.publish()
        log.info("auth %s done: %s @ %.2f", job.id, result.verdict, result.confidence)

    except asyncio.CancelledError:
        job.phase = Phase.cancelled
        job.publish()
        raise
    except Exception as e:
        log.exception("authenticate %s failed", job.id)
        job.phase = Phase.failed
        job.error = f"authenticationFailed: {e}"
        job.publish()


# ---------- HTTP surface ----------

app = FastAPI(title="Pukka Pi", version="0.1.0")


@app.get("/ping")
async def ping():
    return {"ok": True, "service": "pukka", "version": app.version}


@app.post("/capture")
async def post_capture():
    _prune_jobs()
    job_id = str(uuid.uuid4())
    job = Job(id=job_id)
    jobs[job_id] = job
    job.task = asyncio.create_task(run_capture(job))
    return {"captureID": job_id}


def _require_job(capture_id: str) -> Job:
    job = jobs.get(capture_id)
    if not job:
        raise HTTPException(status_code=404, detail="unknown captureID")
    return job


@app.get("/capture/{capture_id}/status")
async def get_status(capture_id: str):
    return _require_job(capture_id).snapshot()


@app.post("/capture/{capture_id}/authenticate", status_code=202)
async def post_authenticate(capture_id: str):
    job = _require_job(capture_id)
    if job.phase != Phase.captured:
        raise HTTPException(
            status_code=409,
            detail=f"job is in phase {job.phase.value}; expected 'captured'",
        )
    job.task = asyncio.create_task(run_authenticate(job))
    return {"ok": True}


@app.post("/capture/{capture_id}/material/{material_label}")
async def post_material_capture(capture_id: str, material_label: str):
    job = _require_job(capture_id)
    if job.phase != Phase.captured or job.frames is None:
        raise HTTPException(
            status_code=409,
            detail=f"job is in phase {job.phase.value}; expected 'captured'",
        )

    material_label = material_label.strip().lower().replace("-", "_")
    if material_label not in config.MATERIAL_LABELS:
        allowed = ", ".join(config.MATERIAL_LABELS)
        raise HTTPException(status_code=400, detail=f"unknown material; expected one of: {allowed}")

    try:
        job.phase = Phase.material_scanning
        job.progress = 0.0
        job.publish()

        def on_spectral(p: float) -> None:
            job.progress = p
            job.publish()

        bands = await pipeline.spectral.read(f"{job.id}-{material_label}", on_spectral)
        rounded = [round(float(value), 4) for value in bands]
        job.frames.material_spectra[material_label] = rounded
        job.phase = Phase.captured
        job.progress = 1.0
        job.publish()
        log.info("capture %s material %s done: %s", job.id, material_label, rounded)
        return {
            "captureID": capture_id,
            "material": material_label,
            "displayName": config.MATERIAL_LABELS[material_label],
            "spectralBands": rounded,
        }
    except Exception as e:
        log.exception("capture %s material %s failed", job.id, material_label)
        job.phase = Phase.failed
        job.error = f"materialCaptureFailed: {e}"
        job.publish()
        raise HTTPException(status_code=500, detail=job.error)


@app.get("/capture/{capture_id}/result")
async def get_result(capture_id: str):
    job = _require_job(capture_id)
    if job.phase == Phase.failed:
        raise HTTPException(status_code=500, detail=job.error or "unknown failure")
    if job.phase != Phase.done or job.result is None:
        # Tell the client to keep polling (or use the WebSocket).
        return JSONResponse(status_code=202, content=job.snapshot())
    data = job.result.to_json()
    # Surface the raw sensor fingerprint alongside the verdict so the app can
    # prefill it when registering this pair into the catalog database.
    if job.frames is not None:
        data.setdefault("weightGrams", job.frames.weight_grams)
        data.setdefault("spectralBands", job.frames.spectral_readings)
        data.setdefault("materialSpectra", job.frames.material_spectra)
    return data


@app.post("/capture/{capture_id}/cancel", status_code=202)
async def post_cancel(capture_id: str):
    job = _require_job(capture_id)
    if job.task and not job.task.done():
        job.task.cancel()
    return {"ok": True}


# ---------- WebSocket: live progress ----------
#
# Connect right after POST /capture returns. You'll get one JSON message
# per state change (or per progress tick). When phase becomes "done",
# "failed", or "cancelled", the server closes the socket.

@app.websocket("/capture/{capture_id}/progress")
async def ws_progress(ws: WebSocket, capture_id: str):
    job = jobs.get(capture_id)
    if not job:
        await ws.close(code=4404)  # custom: not found
        return

    await ws.accept()
    queue: asyncio.Queue = asyncio.Queue(maxsize=64)
    job.subscribers.append(queue)

    # Send current state immediately so the client doesn't wait for the
    # next tick to render anything.
    await ws.send_json(job.snapshot())

    try:
        while True:
            snap = await queue.get()
            await ws.send_json(snap)
            if snap["phase"] in {"done", "failed", "cancelled"}:
                break
    except WebSocketDisconnect:
        pass
    finally:
        if queue in job.subscribers:
            job.subscribers.remove(queue)
        try:
            await ws.close()
        except RuntimeError:
            pass


# ---------- Entrypoint ----------

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("main:app", host="0.0.0.0", port=8080, reload=False)
