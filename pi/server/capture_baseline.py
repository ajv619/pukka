#!/usr/bin/env python3
"""Capture fixed demo baselines for the app-facing scanner Pi.

Run this on the camera/spectral Pi 4 while the weight Pi is running
PUKKA_ROLE=weight_worker:

    export PUKKA_WEIGHT_WORKER_URL=http://<weight-pi>:8080
    python capture_baseline.py authentic
    python capture_baseline.py counterfeit

The script writes pi/server/baselines.json by default and copies baseline
camera images into pi/server/baseline_images/. It also records real-vs-fake
spectral baselines for each material area used by the demo.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import shutil
import time
import uuid
from pathlib import Path

import config
from sensors import AS726xSpectralReader, PiCameraCapture, RemoteWeightReader


LABEL_ALIASES = {
    "authentic": "authentic",
    "real": "authentic",
    "genuine": "authentic",
    "counterfeit": "counterfeit",
    "fake": "counterfeit",
}

MATERIAL_ALIASES = {
    "black": "black_leather",
    "black_leather": "black_leather",
    "leather_black": "black_leather",
    "white": "white_leather",
    "white_leather": "white_leather",
    "leather_white": "white_leather",
    "suede": "suede",
    "suedue": "suede",
}


def now_iso() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def normalize_label(value: str) -> str:
    label = LABEL_ALIASES.get(value.strip().lower())
    if not label:
        allowed = ", ".join(sorted(LABEL_ALIASES))
        raise argparse.ArgumentTypeError(f"label must be one of: {allowed}")
    return label


def normalize_material(value: str) -> str:
    label = MATERIAL_ALIASES.get(value.strip().lower().replace("-", "_").replace(" ", "_"))
    if not label:
        allowed = ", ".join(sorted(config.MATERIAL_LABELS))
        raise argparse.ArgumentTypeError(f"material must be one of: {allowed}")
    return label


def load_baseline_file(path: Path) -> dict:
    if not path.exists():
        return {"version": 1, "updatedAt": now_iso(), "baselines": {}}
    with path.open("r", encoding="utf-8") as f:
        data = json.load(f)
    if "baselines" not in data or not isinstance(data["baselines"], dict):
        data = {"version": 1, "updatedAt": now_iso(), "baselines": data}
    return data


def save_baseline_file(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data["updatedAt"] = now_iso()
    with path.open("w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def copy_images(label: str, image_paths: list[str]) -> tuple[str | None, list[str]]:
    config.BASELINE_IMAGE_DIR.mkdir(parents=True, exist_ok=True)
    saved: list[str] = []
    for index, raw_path in enumerate(image_paths):
        source = Path(raw_path)
        suffix = source.suffix or ".jpg"
        shot = config.CAMERA_SHOTS[index] if index < len(config.CAMERA_SHOTS) else f"shot{index + 1}"
        dest = config.BASELINE_IMAGE_DIR / f"{label}_{shot}{suffix}"
        shutil.copyfile(source, dest)
        saved.append(str(dest))
    return (saved[0] if saved else None), saved


def average(samples: list[list[float]]) -> list[float]:
    if not samples:
        return []
    count = min(len(sample) for sample in samples)
    return [
        round(sum(float(sample[index]) for sample in samples) / len(samples), 4)
        for index in range(count)
    ]


async def capture_material_spectrum(
    shoe_label: str,
    material_label: str,
    sample_count: int,
) -> dict:
    reader = AS726xSpectralReader()
    samples: list[list[float]] = []
    display = config.MATERIAL_LABELS[material_label]
    for index in range(sample_count):
        capture_id = f"baseline-{shoe_label}-{material_label}-{uuid.uuid4()}"
        print(f"Reading {shoe_label} {display} sample {index + 1}/{sample_count}...")
        bands = await reader.read(capture_id, lambda _p: None)
        rounded = [round(float(v), 4) for v in bands]
        samples.append(rounded)
        print(f"  {rounded}")
        await asyncio.sleep(0.15)

    return {
        "label": material_label,
        "displayName": display,
        "capturedAt": now_iso(),
        "sampleCount": sample_count,
        "spectralBands": average(samples),
        "samples": samples,
    }


async def capture_material_spectra(
    shoe_label: str,
    material_labels: list[str],
    sample_count: int,
) -> dict[str, dict]:
    material_spectra: dict[str, dict] = {}
    print()
    print("Now capture material spectra for real-vs-fake comparison.")
    print("Keep the sensor covered the same way and use the built-in LED.")
    for material_label in material_labels:
        display = config.MATERIAL_LABELS[material_label]
        input(f"Place the sensor on {display} for the {shoe_label} shoe, then press Enter...")
        material_spectra[material_label] = await capture_material_spectrum(
            shoe_label,
            material_label,
            sample_count,
        )
    return material_spectra


async def capture(
    label: str,
    material_labels: list[str],
    material_samples: int,
    skip_materials: bool,
) -> dict:
    capture_id = f"baseline-{label}-{uuid.uuid4()}"
    camera = PiCameraCapture(prefix=label)
    spectral = AS726xSpectralReader()
    weight = RemoteWeightReader(config.WEIGHT_WORKER_URL)

    print(f"Capturing {label} baseline...")
    print(f"Weight worker: {config.WEIGHT_WORKER_URL}")

    image_task = asyncio.create_task(camera.capture(capture_id, lambda _p: None))
    spectral_task = asyncio.create_task(spectral.read(capture_id, lambda _p: None))
    weight_task = asyncio.create_task(weight.read(capture_id))
    image_paths, spectral_bands, weight_grams = await asyncio.gather(
        image_task,
        spectral_task,
        weight_task,
    )

    image_path, image_paths = copy_images(label, image_paths)
    record = {
        "label": label,
        "capturedAt": now_iso(),
        "captureID": capture_id,
        "weightGrams": round(float(weight_grams), 1),
        "spectralBands": [round(float(v), 4) for v in spectral_bands],
        "imagePath": image_path,
        "imagePaths": image_paths,
        "weightWorkerUrl": config.WEIGHT_WORKER_URL,
        "cameraShots": list(config.CAMERA_SHOTS),
    }
    if not skip_materials:
        record["materialSpectra"] = await capture_material_spectra(
            label,
            material_labels,
            material_samples,
        )
    return record


async def main() -> None:
    parser = argparse.ArgumentParser(description="Capture a Pukka demo baseline.")
    parser.add_argument("label", type=normalize_label, help="authentic/real/genuine or counterfeit/fake")
    parser.add_argument(
        "--output",
        default=str(config.BASELINES_PATH),
        help="Path to write baselines JSON. Defaults to PUKKA_BASELINES_PATH.",
    )
    parser.add_argument(
        "--materials",
        nargs="+",
        type=normalize_material,
        default=list(config.MATERIAL_LABELS),
        help="Material areas to capture for real-vs-fake spectral comparison.",
    )
    parser.add_argument(
        "--samples",
        type=int,
        default=config.MATERIAL_BASELINE_SAMPLES,
        help="Number of spectral reads to average for each material area.",
    )
    parser.add_argument(
        "--skip-materials",
        action="store_true",
        help="Only capture the top image, total weight, and generic spectral reading.",
    )
    args = parser.parse_args()

    path = Path(args.output).expanduser()
    data = load_baseline_file(path)
    record = await capture(
        args.label,
        list(dict.fromkeys(args.materials)),
        max(1, args.samples),
        args.skip_materials,
    )
    data["baselines"][args.label] = record
    save_baseline_file(path, data)

    print(f"Saved {args.label} baseline to {path}")
    print(f"Weight: {record['weightGrams']:.1f} g")
    print(f"Spectral bands: {record['spectralBands']}")
    if record.get("materialSpectra"):
        for material_label, material in record["materialSpectra"].items():
            print(f"{material['displayName']}: {material['spectralBands']}")
    print(f"Image: {record['imagePath']}")


if __name__ == "__main__":
    asyncio.run(main())
