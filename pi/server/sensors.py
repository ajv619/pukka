"""
Sensor + authenticator abstractions.

The point of this file is to give your teammates a clean place to plug in
their real code without touching the FastAPI server. Each class below is a
protocol your teammates implement; the server only ever talks to these
protocols. Swap `MockImageCapture` for `PiCameraCapture` later and nothing
in main.py changes.

If a teammate's code raises, the server catches it and reports
captureFailed/authenticationFailed back to the app — see main.py.
"""

from __future__ import annotations

import asyncio
import base64
import json
import os
import random
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Protocol, Callable, Optional

import config


# ---------- Data types that match the iOS side ----------
#
# These dicts are serialized to JSON and consumed by ScanResult in
# Pukka/Core/Models.swift. Field names must match exactly (camelCase).

Verdict = str  # "genuine" | "counterfeit" | "inconclusive"


@dataclass
class CaptureFrames:
    """What the camera + sensor pass yields. Held in memory between
    capture() and authenticate(). For a real build you'd write images to
    /tmp/pukka/{capture_id}/ and pass paths around instead of bytes."""
    image_paths: list[str] = field(default_factory=list)   # paths on the Pi
    spectral_readings: list[float] = field(default_factory=list)
    material_spectra: dict[str, list[float]] = field(default_factory=dict)
    weight_grams: Optional[float] = None
    captured_at: float = field(default_factory=time.time)


@dataclass
class ScanResult:
    verdict: Verdict
    confidence: float                 # 0.0 ... 1.0
    notes: Optional[str] = None
    detectedBrand: Optional[str] = None
    detectedModel: Optional[str] = None

    def to_json(self) -> dict:
        return {
            "verdict": self.verdict,
            "confidence": self.confidence,
            "notes": self.notes,
            "detectedBrand": self.detectedBrand,
            "detectedModel": self.detectedModel,
        }


# ---------- Sensor protocols ----------
#
# ProgressCb is how the server hears "I'm 40% done" so it can push that to
# the iOS app. Sensors should call it monotonically from 0.0 to 1.0.

ProgressCb = Callable[[float], None]


class ImageCapture(Protocol):
    async def capture(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        """Trigger the camera modules. Return a list of image paths on disk."""
        ...


class SpectralReader(Protocol):
    async def read(self, capture_id: str, on_progress: ProgressCb) -> list[float]:
        """Trigger the spectral sensor sweep. Return raw readings."""
        ...


class WeightReader(Protocol):
    async def read(self, capture_id: str) -> float:
        """Single weight reading in grams."""
        ...


class Authenticator(Protocol):
    async def authenticate(
        self, frames: CaptureFrames, on_progress: ProgressCb
    ) -> ScanResult:
        """Run the genuine/counterfeit decision over the captured data."""
        ...


# ---------- Mock implementations for development ----------
#
# These let the server run end-to-end with no hardware. Replace one at a
# time as the real code lands.

class MockImageCapture:
    async def capture(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        # Simulate ~1.5s of camera work, emitting progress along the way.
        steps = 15
        for i in range(1, steps + 1):
            await asyncio.sleep(0.1)
            on_progress(i / steps)
        return [f"/tmp/pukka/{capture_id}/top.jpg",
                f"/tmp/pukka/{capture_id}/side.jpg",
                f"/tmp/pukka/{capture_id}/sole.jpg"]


class MockSpectralReader:
    async def read(self, capture_id: str, on_progress: ProgressCb) -> list[float]:
        # 8 bands, ~800ms total.
        bands = 8
        readings = []
        for i in range(1, bands + 1):
            await asyncio.sleep(0.1)
            readings.append(random.uniform(0.2, 0.9))
            on_progress(i / bands)
        return readings


class MockWeightReader:
    async def read(self, capture_id: str) -> float:
        await asyncio.sleep(0.05)
        # Typical sneaker mass band, with noise.
        return round(random.uniform(280.0, 460.0), 1)


class MockAuthenticator:
    """Weighted random verdict so demos look realistic without ML."""

    async def authenticate(
        self, frames: CaptureFrames, on_progress: ProgressCb
    ) -> ScanResult:
        steps = 25
        for i in range(1, steps + 1):
            await asyncio.sleep(0.1)
            on_progress(i / steps)

        roll = random.random()
        if roll < 0.65:
            return ScanResult(
                verdict="genuine",
                confidence=random.uniform(0.88, 0.99),
                notes="All features matched the reference library.",
                detectedBrand="Nike",
                detectedModel="Air Jordan 1 Retro High",
            )
        elif roll < 0.90:
            return ScanResult(
                verdict="counterfeit",
                confidence=random.uniform(0.78, 0.95),
                notes="Stitch pattern and toe box profile deviate from reference.",
                detectedBrand="Nike",
                detectedModel="Air Jordan 1 Retro High (claimed)",
            )
        else:
            return ScanResult(
                verdict="inconclusive",
                confidence=random.uniform(0.45, 0.65),
                notes="Low-light capture. Try rescanning with better lighting.",
            )


class WeightThresholdAuthenticator:
    """Temporary authenticator for weight-only app demos."""

    async def authenticate(
        self, frames: CaptureFrames, on_progress: ProgressCb
    ) -> ScanResult:
        steps = 12
        for i in range(1, steps + 1):
            await asyncio.sleep(0.05)
            on_progress(i / steps)

        weight = frames.weight_grams or 0.0
        threshold = config.WEIGHT_DEMO_GENUINE_MIN_GRAMS
        if weight >= threshold:
            return ScanResult(
                verdict="genuine",
                confidence=0.90,
                notes=(
                    f"Weight-only demo: measured {weight:.1f} g, "
                    f"above the {threshold:.0f} g threshold."
                ),
                detectedBrand="Weight Demo",
                detectedModel="Threshold Pass",
            )
        return ScanResult(
            verdict="counterfeit",
            confidence=0.86,
            notes=(
                f"Weight-only demo: measured {weight:.1f} g, "
                f"below the {threshold:.0f} g threshold."
            ),
            detectedBrand="Weight Demo",
            detectedModel="Threshold Fail",
        )


def _clamp(value: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, value))


def _similarity(distance: float, spread: float) -> float:
    if spread <= 0:
        return 0.0
    return _clamp(1.0 - (distance / spread), 0.0, 1.0)


def _spectral_similarity(measured: list[float], baseline: list[float]) -> Optional[float]:
    count = min(len(measured), len(baseline))
    if count == 0:
        return None

    ratios = []
    for m, b in zip(measured[:count], baseline[:count]):
        ratios.append(abs(float(m) - float(b)) / max(abs(float(b)), 1.0))
    mean_relative_distance = sum(ratios) / count
    return _similarity(mean_relative_distance, config.SPECTRAL_MATCH_SPREAD_RATIO)


def _normalized_curve(values: list[float]) -> list[float]:
    if not values:
        return []
    total = sum(abs(float(v)) for v in values)
    if total <= 0:
        return []
    return [float(v) / total for v in values]


def _material_similarity(measured: list[float], baseline: list[float]) -> Optional[float]:
    measured_curve = _normalized_curve(measured)
    baseline_curve = _normalized_curve(baseline)
    count = min(len(measured_curve), len(baseline_curve))
    if count == 0:
        return None

    mean_distance = sum(
        abs(measured_curve[i] - baseline_curve[i])
        for i in range(count)
    ) / count
    return _similarity(mean_distance, config.MATERIAL_MATCH_SPREAD_RATIO / max(count, 1))


def _spectral_bands_from_record(record) -> list[float]:
    if isinstance(record, dict):
        values = record.get("spectralBands") or []
    elif isinstance(record, list):
        values = record
    else:
        values = []
    return [float(value) for value in values]


def _material_baseline_similarity(measured: list[float], baseline: list[float]) -> Optional[float]:
    absolute_score = _spectral_similarity(measured, baseline)
    curve_score = _material_similarity(measured, baseline)
    if absolute_score is None and curve_score is None:
        return None
    if absolute_score is None:
        return round(float(curve_score), 4)
    if curve_score is None:
        return round(float(absolute_score), 4)
    return round((0.65 * absolute_score) + (0.35 * curve_score), 4)


def _format_score(value: Optional[float]) -> str:
    if value is None:
        return "skipped"
    return f"{float(value):.2f}"


class MaterialSpectralClassifier:
    """Classifies AS7263 readings against calibrated material baselines."""

    def __init__(self, path: Optional[Path] = None):
        self.path = Path(path or config.MATERIAL_BASELINES_PATH)

    def classify(self, spectral_bands: list[float]) -> Optional[dict]:
        baselines = self._load_materials()
        scored: list[dict] = []
        for label, record in baselines.items():
            bands = record.get("spectralBands") or []
            score = _material_similarity(spectral_bands, bands)
            if score is None:
                continue
            scored.append({
                "label": label,
                "displayName": record.get("displayName") or config.MATERIAL_LABELS.get(label, label),
                "score": round(score, 4),
            })

        if not scored:
            return None

        scored.sort(key=lambda item: item["score"], reverse=True)
        best = scored[0]
        next_score = scored[1]["score"] if len(scored) > 1 else 0.0
        return {
            "label": best["label"],
            "displayName": best["displayName"],
            "score": best["score"],
            "margin": round(best["score"] - next_score, 4),
            "candidates": scored,
        }

    def _load_materials(self) -> dict[str, dict]:
        if not self.path.exists():
            return {}
        try:
            with self.path.open("r", encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, json.JSONDecodeError):
            return {}

        materials = data.get("materials", data) if isinstance(data, dict) else {}
        if not isinstance(materials, dict):
            return {}
        return {
            label: record
            for label, record in materials.items()
            if isinstance(record, dict)
        }


def _default_baseline(label: str) -> dict:
    return {
        "label": label,
        "capturedAt": None,
        "weightGrams": config.DEMO_BASELINE_WEIGHTS_GRAMS.get(label),
        "spectralBands": [],
        "imagePath": None,
        "source": "built-in weight fallback",
    }


class BaselineAuthenticator:
    """Classifies a scan against fixed authentic/counterfeit demo baselines.

    The baseline file is generated by capture_baseline.py. If it is missing,
    the authenticator still uses the known demo weight separation so the app can
    prove the remote-weight path before spectral/image baselines are captured.
    """

    labels = ("authentic", "counterfeit")

    async def authenticate(
        self, frames: CaptureFrames, on_progress: ProgressCb
    ) -> ScanResult:
        on_progress(0.10)
        await asyncio.sleep(0.05)

        baselines = self._load_baselines()
        on_progress(0.25)

        shape_scores = await asyncio.to_thread(self._shape_scores, frames, baselines)
        on_progress(0.70)

        material_comparison = self._material_comparison(frames, baselines)
        scored = {
            label: self._score_against(
                label,
                frames,
                baselines[label],
                shape_scores.get(label),
                material_comparison,
            )
            for label in self.labels
        }
        on_progress(0.92)

        authentic_score, authentic_parts = scored["authentic"]
        counterfeit_score, counterfeit_parts = scored["counterfeit"]
        margin = authentic_score - counterfeit_score
        abs_margin = abs(margin)

        if abs_margin < config.BASELINE_INCONCLUSIVE_MARGIN:
            verdict = "inconclusive"
            confidence = round(_clamp(0.50 + abs_margin, 0.45, 0.65), 2)
            detected_model = "Baseline tie"
            best_parts = authentic_parts if authentic_score >= counterfeit_score else counterfeit_parts
        elif margin > 0:
            verdict = "genuine"
            confidence = round(_clamp(
                config.GENUINE_CONFIDENCE_BASE + abs_margin * config.GENUINE_CONFIDENCE_SLOPE,
                config.GENUINE_CONFIDENCE_BASE,
                config.GENUINE_CONFIDENCE_CEILING,
            ), 2)
            detected_model = "Closest to authentic baseline"
            best_parts = authentic_parts
        else:
            verdict = "counterfeit"
            confidence = round(_clamp(
                config.COUNTERFEIT_CONFIDENCE_BASE + abs_margin * config.COUNTERFEIT_CONFIDENCE_SLOPE,
                config.COUNTERFEIT_CONFIDENCE_BASE,
                config.COUNTERFEIT_CONFIDENCE_CEILING,
            ), 2)
            detected_model = "Closest to counterfeit baseline"
            best_parts = counterfeit_parts

        on_progress(1.0)
        if material_comparison:
            detected_model = f"{detected_model} - {material_comparison['displayName']}"
        return ScanResult(
            verdict=verdict,
            confidence=confidence,
            notes=self._notes(
                frames,
                authentic_score,
                counterfeit_score,
                best_parts,
                material_comparison,
            ),
            detectedBrand="Pukka Demo",
            detectedModel=detected_model,
        )

    def _load_baselines(self) -> dict[str, dict]:
        path = Path(config.BASELINES_PATH)
        data: dict = {}
        if path.exists():
            try:
                with path.open("r", encoding="utf-8") as f:
                    data = json.load(f)
            except (OSError, json.JSONDecodeError):
                data = {}

        raw_baselines = data.get("baselines", data) if isinstance(data, dict) else {}
        baselines: dict[str, dict] = {}
        for label in self.labels:
            record = raw_baselines.get(label) if isinstance(raw_baselines, dict) else None
            if not isinstance(record, dict):
                record = _default_baseline(label)
            baselines[label] = record
        return baselines

    def _score_against(
        self,
        label: str,
        frames: CaptureFrames,
        baseline: dict,
        shape_score: Optional[float],
        material_comparison: Optional[dict],
    ) -> tuple[float, dict[str, float]]:
        parts: dict[str, float] = {}
        weights: dict[str, float] = {}

        baseline_weight = baseline.get("weightGrams")
        if frames.weight_grams is not None and baseline_weight is not None:
            distance = abs(float(frames.weight_grams) - float(baseline_weight))
            parts["weight"] = _similarity(distance, config.WEIGHT_MATCH_SPREAD_GRAMS)
            weights["weight"] = config.BASELINE_SIGNAL_WEIGHTS["weight"]

        spectral_score = None
        if material_comparison:
            score = material_comparison.get("scores", {}).get(label)
            if score is not None:
                spectral_score = float(score)

        if spectral_score is None:
            baseline_spectral = baseline.get("spectralBands") or []
            spectral_score = _spectral_similarity(frames.spectral_readings, baseline_spectral)
        if spectral_score is not None:
            parts["spectral"] = spectral_score
            weights["spectral"] = config.BASELINE_SIGNAL_WEIGHTS["spectral"]

        if shape_score is not None:
            parts["toeShape"] = shape_score
            weights["toeShape"] = config.BASELINE_SIGNAL_WEIGHTS["toeShape"]

        if not parts:
            return 0.0, {}

        total_weight = sum(weights.values())
        total = sum(parts[name] * weights[name] for name in parts) / total_weight
        return round(total, 4), parts

    def _material_comparison(
        self,
        frames: CaptureFrames,
        baselines: dict[str, dict],
    ) -> Optional[dict]:
        material_labels: set[str] = set()
        for baseline in baselines.values():
            spectra = baseline.get("materialSpectra") or {}
            if isinstance(spectra, dict):
                material_labels.update(spectra.keys())

        live_materials = {
            label: bands
            for label, bands in frames.material_spectra.items()
            if bands
        }
        if live_materials:
            material_labels.intersection_update(live_materials.keys())
        elif not frames.spectral_readings:
            return None

        candidates: list[dict] = []
        for material_label in sorted(material_labels):
            measured = live_materials.get(material_label, frames.spectral_readings)
            if not measured:
                continue

            scores: dict[str, float] = {}
            for label in self.labels:
                spectra = baselines.get(label, {}).get("materialSpectra") or {}
                material_record = spectra.get(material_label) if isinstance(spectra, dict) else None
                bands = _spectral_bands_from_record(material_record)
                score = _material_baseline_similarity(measured, bands)
                if score is not None:
                    scores[label] = round(score, 4)

            if not scores:
                continue

            ranked = sorted(scores.items(), key=lambda item: item[1], reverse=True)
            winner, top_score = ranked[0]
            next_score = ranked[1][1] if len(ranked) > 1 else 0.0
            complete = all(label in scores for label in self.labels)
            candidates.append({
                "label": material_label,
                "displayName": config.MATERIAL_LABELS.get(material_label, material_label),
                "scores": scores,
                "winner": winner,
                "score": round(top_score, 4),
                "margin": round(top_score - next_score, 4),
                "complete": complete,
            })

        if not candidates:
            return None

        if live_materials:
            aggregate_scores: dict[str, float] = {}
            for label in self.labels:
                label_scores = [
                    candidate["scores"][label]
                    for candidate in candidates
                    if label in candidate["scores"]
                ]
                if label_scores:
                    aggregate_scores[label] = round(sum(label_scores) / len(label_scores), 4)

            if aggregate_scores:
                ranked = sorted(aggregate_scores.items(), key=lambda item: item[1], reverse=True)
                winner, top_score = ranked[0]
                next_score = ranked[1][1] if len(ranked) > 1 else 0.0
                return {
                    "label": "material_set",
                    "displayName": "Material set",
                    "scores": aggregate_scores,
                    "winner": winner,
                    "score": round(top_score, 4),
                    "margin": round(top_score - next_score, 4),
                    "complete": all(label in aggregate_scores for label in self.labels),
                    "candidates": candidates,
                }

        candidates.sort(
            key=lambda item: (item["complete"], item["score"], item["margin"]),
            reverse=True,
        )
        best = dict(candidates[0])
        best["candidates"] = candidates
        return best

    def _notes(
        self,
        frames: CaptureFrames,
        authentic_score: float,
        counterfeit_score: float,
        best_parts: dict[str, float],
        material_comparison: Optional[dict],
    ) -> str:
        weight = "unknown"
        if frames.weight_grams is not None:
            weight = f"{frames.weight_grams:.1f} g"

        signal_lines = [
            f"Weight: {_format_score(best_parts.get('weight'))}",
            f"Material spectra: {_format_score(best_parts.get('spectral'))}",
        ]
        if "toeShape" in best_parts:
            signal_lines.append(f"Toe shape: {best_parts['toeShape']:.2f} from top photo silhouette")
        else:
            signal_lines.append("Toe shape: skipped")

        material_lines = ["Material spectra: skipped"]
        if material_comparison:
            scores = material_comparison.get("scores", {})
            authentic_material = scores.get("authentic")
            counterfeit_material = scores.get("counterfeit")
            material_lines = ["Material spectra:"]
            if authentic_material is not None and counterfeit_material is not None:
                material_lines.append(
                    f"Overall: authentic {authentic_material:.2f}, "
                    f"counterfeit {counterfeit_material:.2f}, winner {material_comparison['winner']}"
                )
            else:
                available = ", ".join(
                    f"{label} {score:.2f}"
                    for label, score in sorted(scores.items())
                )
                material_lines.append(f"Overall: {available}")

            for candidate in material_comparison.get("candidates", [])[:3]:
                candidate_scores = candidate.get("scores", {})
                material_lines.append(
                    f"{candidate['displayName']}: authentic "
                    f"{_format_score(candidate_scores.get('authentic'))}, counterfeit "
                    f"{_format_score(candidate_scores.get('counterfeit'))}"
                )

        return "\n".join([
            f"Measured weight: {weight}",
            "",
            "Overall match, higher is closer:",
            f"Authentic: {authentic_score:.2f}",
            f"Counterfeit: {counterfeit_score:.2f}",
            "",
            "Signals used:",
            *signal_lines,
            "",
            *material_lines,
        ])

    def _shape_scores(self, frames: CaptureFrames, baselines: dict[str, dict]) -> dict[str, float]:
        live_path = next((p for p in frames.image_paths if p), None)
        if not live_path:
            return {}

        scores: dict[str, float] = {}
        for label, baseline in baselines.items():
            baseline_path = baseline.get("imagePath")
            if not baseline_path:
                continue
            score = _toe_shape_similarity(Path(live_path), Path(baseline_path))
            if score is not None:
                scores[label] = score
        return scores


def _toe_shape_similarity(live_path: Path, baseline_path: Path) -> Optional[float]:
    """Best-effort toe/front silhouette IoU.

    This is adapted from the offline Server/shape front-comparison workflow,
    but kept lightweight for the Pi. If Pillow/NumPy are not installed or
    segmentation fails, return None so the authenticator can continue from
    weight + spectral.
    """
    if not live_path.exists() or not baseline_path.exists():
        return None

    try:
        import numpy as np
        from PIL import Image, ImageFilter, ImageOps
    except Exception:
        return None

    try:
        live = _normalized_front_mask(live_path, np, Image, ImageFilter, ImageOps)
        baseline = _normalized_front_mask(baseline_path, np, Image, ImageFilter, ImageOps)
    except Exception:
        return None

    intersection = int(np.count_nonzero(live & baseline))
    union = int(np.count_nonzero(live | baseline))
    if union == 0:
        return None
    return round(intersection / union, 4)


def _normalized_front_mask(path: Path, np, Image, ImageFilter, ImageOps):
    image = ImageOps.exif_transpose(Image.open(path)).convert("L")
    scale = min(1.0, 900 / max(image.size))
    if scale < 1.0:
        image = image.resize((round(image.width * scale), round(image.height * scale)), Image.Resampling.LANCZOS)

    arr = np.asarray(image, dtype=np.float32)
    threshold = _mask_threshold(arr, np)
    mask = arr < threshold
    mask = _morph_mask(mask, np, Image, ImageFilter)

    ys, xs = np.where(mask)
    if len(xs) == 0:
        raise RuntimeError("empty image mask")
    mask = mask[int(ys.min()): int(ys.max()) + 1, int(xs.min()): int(xs.max()) + 1]

    norm = Image.fromarray((mask.astype("uint8") * 255), "L").resize((256, 128), Image.Resampling.NEAREST)
    norm_mask = np.asarray(norm) > 0

    side = _front_side(norm_mask, np)
    front_width = max(1, round(norm_mask.shape[1] * config.TOE_SHAPE_FRONT_FRACTION))
    if side == "left":
        return norm_mask[:, :front_width]
    return norm_mask[:, norm_mask.shape[1] - front_width:]


def _mask_threshold(arr, np) -> float:
    threshold = float(arr.mean() - 0.25 * arr.std())
    threshold = _clamp(threshold, 45.0, 220.0)
    mask = arr < threshold
    coverage = float(np.count_nonzero(mask)) / max(1, mask.size)
    if coverage < 0.03 or coverage > 0.75:
        threshold = float(np.percentile(arr, 45))
    return threshold


def _morph_mask(mask, np, Image, ImageFilter):
    image = Image.fromarray((mask.astype("uint8") * 255), "L")
    image = image.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9))
    image = image.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MaxFilter(3))
    return np.asarray(image) > 0


def _front_side(mask, np) -> str:
    width = mask.shape[1]
    end_width = max(1, round(width * 0.18))
    left_area = int(np.count_nonzero(mask[:, :end_width]))
    right_area = int(np.count_nonzero(mask[:, width - end_width:]))
    return "left" if left_area <= right_area else "right"


# ---------- Real hardware drivers ----------
#
# These run on the Pis. Hardware libraries (picamera2, RPi.GPIO, hx711,
# adafruit_as726x) are imported LAZILY inside the methods so this module
# still imports cleanly on a laptop with no hardware — that keeps the all-mock
# dev path (default_pipeline with PUKKA_ROLE unset) working.
#
# Blocking hardware calls run in a worker thread via asyncio.to_thread so the
# FastAPI event loop keeps serving the WebSocket. Progress callbacks are
# marshalled back onto the loop with call_soon_threadsafe because the server's
# publish() touches an asyncio.Queue, which is not thread-safe.


def _threadsafe_progress(on_progress: ProgressCb) -> ProgressCb:
    loop = asyncio.get_running_loop()

    def cb(p: float) -> None:
        loop.call_soon_threadsafe(on_progress, p)

    return cb


class PiCameraCapture:
    """Pi Camera Module v2 via picamera2. Saves stills to /tmp/pukka/{id}/."""

    def __init__(self, prefix: str = "cam1"):
        self.prefix = prefix

    async def capture(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        cb = _threadsafe_progress(on_progress)
        return await asyncio.to_thread(self._capture_sync, capture_id, cb)

    def _capture_sync(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        from picamera2 import Picamera2

        outdir = f"/tmp/pukka/{capture_id}"
        os.makedirs(outdir, exist_ok=True)

        picam = Picamera2()
        picam.configure(
            picam.create_still_configuration(main={"size": config.CAMERA_RESOLUTION})
        )
        picam.start()
        try:
            time.sleep(config.CAMERA_WARMUP_S)  # let AE/AWB settle
            paths: list[str] = []
            shots = config.CAMERA_SHOTS
            for i, name in enumerate(shots, 1):
                path = f"{outdir}/{self.prefix}_{name}.jpg"
                picam.capture_file(path)
                paths.append(path)
                on_progress(i / len(shots))
            return paths
        finally:
            picam.stop()
            picam.close()


class AS726xSpectralReader:
    """AS7263 NIR spectral sensor over I2C. Returns 6 calibrated bands."""

    async def read(self, capture_id: str, on_progress: ProgressCb) -> list[float]:
        cb = _threadsafe_progress(on_progress)
        return await asyncio.to_thread(self._read_sync, cb)

    def _read_sync(self, on_progress: ProgressCb) -> list[float]:
        import board
        import busio
        from adafruit_as726x import AS726x_I2C

        i2c = busio.I2C(board.SCL, board.SDA)
        sensor = AS726x_I2C(i2c)
        sensor.conversion_mode = sensor.MODE_2          # continuous, all channels
        sensor.gain = config.SPECTRAL_GAIN
        sensor.integration_time = config.SPECTRAL_INTEGRATION_MS
        if config.SPECTRAL_USE_DRIVER_LED:
            sensor.driver_led_current = config.SPECTRAL_DRIVER_LED_CURRENT_MA
            sensor.driver_led = True
            time.sleep(config.SPECTRAL_LED_SETTLE_S)

        try:
            on_progress(0.2)

            while not sensor.data_ready:
                time.sleep(0.05)

            # AS7263 exposes 6 NIR bands (610/680/730/760/810/860 nm). The Adafruit
            # library surfaces them under these property names regardless of band;
            # verify against your installed lib version and reorder if needed.
            readings = [
                float(sensor.violet),
                float(sensor.blue),
                float(sensor.green),
                float(sensor.yellow),
                float(sensor.orange),
                float(sensor.red),
            ]
            on_progress(1.0)
            return readings
        finally:
            if config.SPECTRAL_USE_DRIVER_LED:
                sensor.driver_led = False


_LB_TO_GRAMS = 453.59237


class HX711WeightReader:
    """3x load cell, one HX711 per cell. Reads each cell individually so we can
    see the per-cell breakdown and check balance, then sums for the total.

    Uses raw counts minus a per-cell baseline (tare) divided by SCALE to get
    pounds, converted to grams — matching the tested weight rig code. Tares once
    on the first read with the platform empty, so start the server empty.

    read() returns the summed grams (the pipeline + iOS contract need one
    number). read_cells() returns the per-cell grams for balance checks; the
    weight worker surfaces those on GET /sensor/weight.
    """

    def __init__(self):
        self._cells: Optional[dict] = None
        self._baselines: dict[str, float] = {}

    async def read(self, capture_id: str) -> float:
        cells = await self.read_cells(capture_id)
        return round(sum(cells.values()), 1)

    async def read_cells(self, capture_id: str) -> dict[str, float]:
        return await asyncio.to_thread(self._read_cells_sync)

    def _ensure_cells(self) -> dict:
        if self._cells is not None:
            return self._cells

        import RPi.GPIO as GPIO
        from hx711 import HX711

        GPIO.setmode(GPIO.BCM)
        cells = {}
        for name, pins in config.LOAD_CELLS.items():
            hx = HX711(dout_pin=pins["dout_pin"], pd_sck_pin=pins["pd_sck_pin"])
            hx.reset()
            cells[name] = hx
        self._cells = cells
        # Tare every cell with the platform empty.
        for name, hx in cells.items():
            self._baselines[name] = self._tare(hx)
        return cells

    def _tare(self, hx, samples: Optional[int] = None) -> float:
        samples = samples or config.WEIGHT_TARE_SAMPLES
        values = []
        for _ in range(samples):
            values.append(hx.get_raw_data()[0])
            time.sleep(0.1)
        return sum(values) / len(values)

    def _read_cells_sync(self) -> dict[str, float]:
        cells = self._ensure_cells()
        grams: dict[str, float] = {}
        for name, hx in cells.items():
            raw = hx.get_raw_data()[0] - self._baselines[name]
            pounds = raw / config.WEIGHT_SCALE
            sign = config.LOAD_CELL_SIGNS.get(name, 1)
            value = sign * pounds * _LB_TO_GRAMS
            if value < config.WEIGHT_ZERO_THRESHOLD_GRAMS:
                value = 0.0
            grams[name] = round(value, 1)
        return grams


# ---------- Remote clients (run on the MAIN Pi) ----------
#
# The main Pi can gather sensor data from worker Pis over HTTP. These conform
# to the same Protocols as the local drivers, so run_capture() in main.py
# doesn't change — it just sees a sensor that happens to live on another box.


class RemoteImageCapture:
    """Pulls stills from the camera-only Pi and saves them locally."""

    def __init__(self, base_url: str, prefix: str = "cam2"):
        self.base_url = base_url.rstrip("/")
        self.prefix = prefix

    async def capture(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        import httpx

        outdir = f"/tmp/pukka/{capture_id}"
        os.makedirs(outdir, exist_ok=True)

        async with httpx.AsyncClient(timeout=config.WORKER_HTTP_TIMEOUT) as client:
            resp = await client.post(f"{self.base_url}/sensor/image/{capture_id}")
            resp.raise_for_status()
            images = resp.json()["images"]

        paths: list[str] = []
        for i, b64 in enumerate(images, 1):
            path = f"{outdir}/{self.prefix}_{i}.jpg"
            with open(path, "wb") as f:
                f.write(base64.b64decode(b64))
            paths.append(path)
            on_progress(i / max(len(images), 1))
        return paths


class RemoteWeightReader:
    """Reads the total weight from the load-cell Pi."""

    def __init__(self, base_url: str):
        self.base_url = base_url.rstrip("/")

    async def read(self, capture_id: str) -> float:
        import httpx

        async with httpx.AsyncClient(timeout=config.WORKER_HTTP_TIMEOUT) as client:
            resp = await client.get(f"{self.base_url}/sensor/weight")
            resp.raise_for_status()
            return float(resp.json()["grams"])


class CompositeImageCapture:
    """Runs several ImageCapture sources concurrently and merges their paths.

    The first member drives the progress bar (the local camera); the rest run
    alongside with a no-op progress callback so the bar stays monotonic.
    """

    def __init__(self, members: list):
        self.members = members

    async def capture(self, capture_id: str, on_progress: ProgressCb) -> list[str]:
        def noop(_p: float) -> None:
            pass

        tasks = [
            asyncio.create_task(
                m.capture(capture_id, on_progress if i == 0 else noop)
            )
            for i, m in enumerate(self.members)
        ]
        results = await asyncio.gather(*tasks)
        paths: list[str] = []
        for r in results:
            paths.extend(r)
        return paths


# ---------- Wiring ----------
#
# main.py imports `default_pipeline()` and never references the concrete
# classes. The role (PUKKA_ROLE env var, see config.py) decides what gets
# wired in. main.py is unchanged across all roles.

@dataclass
class Pipeline:
    image: ImageCapture
    spectral: SpectralReader
    weight: WeightReader
    authenticator: Authenticator


def default_pipeline() -> Pipeline:
    if config.ROLE == "weight_demo":
        # App-facing demo mode for bench testing the HX711 rig before the
        # camera/spectral hardware is online. The iOS flow is real, but only
        # the weight sensor touches hardware.
        return Pipeline(
            image=MockImageCapture(),
            spectral=MockSpectralReader(),
            weight=HX711WeightReader(),
            authenticator=WeightThresholdAuthenticator(),
        )

    if config.ROLE == "main":
        # The app-facing Pi 4 owns the top camera + spectral sensor. Weight
        # lives on a separate HX711 Pi and is fetched over HTTP.
        return Pipeline(
            image=PiCameraCapture(prefix="top"),
            spectral=AS726xSpectralReader(),
            weight=RemoteWeightReader(config.WEIGHT_WORKER_URL),
            authenticator=BaselineAuthenticator(),
        )

    # Default ("mock" / unset): all mocks, for laptop dev and the smoke test.
    return Pipeline(
        image=MockImageCapture(),
        spectral=MockSpectralReader(),
        weight=MockWeightReader(),
        authenticator=MockAuthenticator(),
    )
