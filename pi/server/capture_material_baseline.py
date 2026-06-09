#!/usr/bin/env python3
"""Capture optional spectral baselines for material-type debugging.

The main real-vs-fake demo stores material spectra in baselines.json via
capture_baseline.py. This script only writes material_baselines.json for
checking whether the AS7263 can distinguish material types under the current
lighting and sensor distance.

Run this on the camera/spectral Pi 4. Place the named material under the
AS7263 sensor, keep lighting/distance the same as scanning, then capture:

    python capture_material_baseline.py black_leather
    python capture_material_baseline.py white_leather
    python capture_material_baseline.py suede

Aliases are accepted: black, white, leather_black, leather_white, suedue.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import time
import uuid
from pathlib import Path

import config
from sensors import AS726xSpectralReader


LABEL_ALIASES = {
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
    label = LABEL_ALIASES.get(value.strip().lower().replace("-", "_").replace(" ", "_"))
    if not label:
        allowed = ", ".join(sorted(config.MATERIAL_LABELS))
        raise argparse.ArgumentTypeError(f"material must be one of: {allowed}")
    return label


def load_file(path: Path) -> dict:
    if not path.exists():
        return {"version": 1, "updatedAt": now_iso(), "materials": {}}
    with path.open("r", encoding="utf-8") as f:
        data = json.load(f)
    if "materials" not in data or not isinstance(data["materials"], dict):
        data = {"version": 1, "updatedAt": now_iso(), "materials": data}
    return data


def save_file(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data["updatedAt"] = now_iso()
    with path.open("w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def average(samples: list[list[float]]) -> list[float]:
    if not samples:
        return []
    count = min(len(sample) for sample in samples)
    return [
        round(sum(float(sample[index]) for sample in samples) / len(samples), 4)
        for index in range(count)
    ]


async def capture(label: str, sample_count: int) -> dict:
    reader = AS726xSpectralReader()
    samples: list[list[float]] = []
    for index in range(sample_count):
        capture_id = f"material-{label}-{uuid.uuid4()}"
        print(f"Reading {config.MATERIAL_LABELS[label]} sample {index + 1}/{sample_count}...")
        bands = await reader.read(capture_id, lambda _p: None)
        rounded = [round(float(v), 4) for v in bands]
        samples.append(rounded)
        print(f"  {rounded}")
        await asyncio.sleep(0.15)

    return {
        "label": label,
        "displayName": config.MATERIAL_LABELS[label],
        "capturedAt": now_iso(),
        "sampleCount": sample_count,
        "spectralBands": average(samples),
        "samples": samples,
    }


async def main() -> None:
    parser = argparse.ArgumentParser(description="Capture one material spectral baseline.")
    parser.add_argument("label", type=normalize_label, help="black_leather, white_leather, or suede")
    parser.add_argument(
        "--samples",
        type=int,
        default=config.MATERIAL_BASELINE_SAMPLES,
        help="Number of spectral reads to average.",
    )
    parser.add_argument(
        "--output",
        default=str(config.MATERIAL_BASELINES_PATH),
        help="Path to write material baselines JSON.",
    )
    args = parser.parse_args()

    data = load_file(Path(args.output).expanduser())
    record = await capture(args.label, max(1, args.samples))
    data["materials"][args.label] = record
    save_file(Path(args.output).expanduser(), data)

    print(f"Saved {record['displayName']} material baseline to {args.output}")
    print(f"Average spectral bands: {record['spectralBands']}")


if __name__ == "__main__":
    asyncio.run(main())
