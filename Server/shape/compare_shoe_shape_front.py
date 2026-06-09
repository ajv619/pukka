#!/usr/bin/env python3
"""
Compare only the front/toe part of a real shoe against a fake shoe.

This reuses compare_shoe_shape.py for segmentation and pose alignment, then
masks off the lace/heel area so the score focuses on the more stable front
outline.
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from compare_shoe_shape import (
    DEFAULT_FAKE,
    DEFAULT_REAL,
    AlignmentResult,
    ShapeResult,
    add_title,
    align_by_pose,
    bbox_from_mask,
    contour,
    load_image,
    make_shape_overlay,
    overlay_contour,
    parse_roi,
    save_mask,
    segment_shoe,
)


DEFAULT_OUTPUT_DIR = Path("shape_comparison_front")


def choose_front_side(mask: np.ndarray, requested_side: str, end_fraction: float = 0.18) -> str:
    if requested_side in ("left", "right"):
        return requested_side

    left, top, right, bottom = bbox_from_mask(mask)
    width = right - left
    end_width = max(1, round(width * end_fraction))
    left_area = np.count_nonzero(mask[top:bottom, left : left + end_width])
    right_area = np.count_nonzero(mask[top:bottom, right - end_width : right])
    return "left" if left_area <= right_area else "right"


def make_front_region(mask: np.ndarray, side: str, fraction: float) -> tuple[np.ndarray, tuple[int, int, int, int]]:
    left, top, right, bottom = bbox_from_mask(mask)
    width = right - left
    front_width = max(1, round(width * fraction))

    region = np.zeros_like(mask, dtype=bool)
    if side == "left":
        crop_box = (left, top, left + front_width, bottom)
    else:
        crop_box = (right - front_width, top, right, bottom)

    crop_left, crop_top, crop_right, crop_bottom = crop_box
    region[crop_top:crop_bottom, crop_left:crop_right] = True
    return region, crop_box


def crop_image(image: Image.Image, box: tuple[int, int, int, int], padding: int = 24) -> Image.Image:
    left, top, right, bottom = box
    padded = (
        max(0, left - padding),
        max(0, top - padding),
        min(image.width, right + padding),
        min(image.height, bottom + padding),
    )
    return image.crop(padded)


def crop_mask(mask: np.ndarray, box: tuple[int, int, int, int], padding: int = 24) -> np.ndarray:
    left, top, right, bottom = box
    return mask[
        max(0, top - padding) : min(mask.shape[0], bottom + padding),
        max(0, left - padding) : min(mask.shape[1], right + padding),
    ]


def metrics_for(real_mask: np.ndarray, fake_mask: np.ndarray) -> dict[str, float]:
    intersection = np.count_nonzero(real_mask & fake_mask)
    union = np.count_nonzero(real_mask | fake_mask)
    real_only = np.count_nonzero(real_mask & ~fake_mask)
    fake_only = np.count_nonzero(fake_mask & ~real_mask)
    real_area = max(1, np.count_nonzero(real_mask))
    return {
        "iou": intersection / max(1, union),
        "real_only_pct": real_only / real_area * 100,
        "fake_only_pct": fake_only / real_area * 100,
    }


def make_front_shape_overlay(real_mask: np.ndarray, fake_mask: np.ndarray, region: np.ndarray) -> Image.Image:
    height, width = real_mask.shape
    canvas = np.full((height, width, 3), 245, dtype=np.uint8)
    real_front = real_mask & region
    fake_front = fake_mask & region
    both = real_front & fake_front
    real_only = real_front & ~fake_front
    fake_only = fake_front & ~real_front

    canvas[both] = (210, 210, 210)
    canvas[real_only] = (70, 130, 230)
    canvas[fake_only] = (230, 80, 70)
    canvas[contour(real_mask, 7) & region] = (25, 75, 210)
    canvas[contour(fake_mask, 7) & region] = (215, 35, 35)
    return Image.fromarray(canvas)


def make_front_report(
    real: ShapeResult,
    fake: ShapeResult,
    aligned: AlignmentResult,
    front_real: np.ndarray,
    front_fake: np.ndarray,
    front_region: np.ndarray,
    front_box: tuple[int, int, int, int],
    side: str,
    fraction: float,
    metrics: dict[str, float],
) -> Image.Image:
    width = 760

    real_panel = overlay_contour(real.image, real.mask, (30, 95, 230))
    fake_panel = overlay_contour(fake.image, fake.mask, (230, 55, 45))
    diff_panel = make_front_shape_overlay(aligned.real_mask, aligned.fake_mask, front_region)
    diff_panel = crop_image(diff_panel, front_box, padding=30)

    # Add a thin front-region outline to the normalized full mask preview.
    normalized_preview = make_shape_overlay(aligned.real_mask, aligned.fake_mask)
    preview_data = np.asarray(normalized_preview).copy()
    region = np.zeros_like(aligned.real_mask, dtype=bool)
    left, top, right, bottom = front_box
    region[top:bottom, left:right] = True
    preview_data[contour(region, 5)] = np.array((20, 20, 20), dtype=np.uint8)
    normalized_preview = Image.fromarray(preview_data)

    panels = [
        add_title(real_panel, "REAL shoe contour", "blue outline"),
        add_title(fake_panel, "FAKE shoe contour", "red outline"),
        add_title(
            normalized_preview,
            "Pose-aligned full shape",
            "black box = front section used below",
        ),
        add_title(
            diff_panel,
            "Front-only shape difference",
            "blue = real only, red = fake only, gray = overlap",
        ),
    ]

    resized_panels = []
    for panel in panels:
        ratio = width / panel.width
        resized_panels.append(panel.resize((width, round(panel.height * ratio)), Image.Resampling.LANCZOS))

    metric_lines = [
        f"Front side: {side}",
        f"Front fraction: {fraction:.2f}",
        f"Front IoU overlap: {metrics['iou']:.3f}",
        f"Real-only front area: {metrics['real_only_pct']:.1f}% of real front",
        f"Fake-only front area: {metrics['fake_only_pct']:.1f}% of real front",
        f"Alignment rotation: {aligned.fake_rotation_degrees:+.1f} deg",
    ]
    metric_panel = Image.new("RGB", (width, 150), "white")
    draw = ImageDraw.Draw(metric_panel)
    font = ImageFont.load_default()
    draw.text((14, 12), "Front shape metrics", fill=(20, 20, 20), font=font)
    for index, line in enumerate(metric_lines):
        draw.text((14, 34 + 18 * index), line, fill=(65, 65, 65), font=font)

    gap = 18
    top_h = max(resized_panels[0].height, resized_panels[1].height)
    bottom_h = max(resized_panels[2].height, resized_panels[3].height)
    report = Image.new("RGB", (width * 2 + gap, top_h + bottom_h + metric_panel.height + gap * 2), (235, 238, 242))
    report.paste(resized_panels[0], (0, 0))
    report.paste(resized_panels[1], (width + gap, 0))
    report.paste(resized_panels[2], (0, top_h + gap))
    report.paste(resized_panels[3], (width + gap, top_h + gap))
    report.paste(metric_panel, (width + gap, top_h + bottom_h + gap * 2))
    return report


def compare_front(args: argparse.Namespace) -> None:
    output_dir = Path(args.output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    real_image, real_scale = load_image(Path(args.real), args.max_side)
    fake_image, fake_scale = load_image(Path(args.fake), args.max_side)

    real_roi = parse_roi(args.real_roi or args.roi, real_image.width, real_image.height)
    fake_roi = parse_roi(args.fake_roi or args.roi, fake_image.width, fake_image.height)

    real_mask, real_bbox = segment_shoe(
        real_image, real_roi, args.dark_threshold, args.close_size, args.smooth_size, args.method
    )
    fake_mask, fake_bbox = segment_shoe(
        fake_image, fake_roi, args.dark_threshold, args.close_size, args.smooth_size, args.method
    )

    aligned = align_by_pose(
        real_mask,
        fake_mask,
        args.alignment_canvas,
        args.rotation_search_degrees,
        args.rotation_step_degrees,
    )

    union = aligned.real_mask | aligned.fake_mask
    front_side = choose_front_side(union, args.front_side)
    front_region, front_box = make_front_region(union, front_side, args.front_fraction)
    front_real = aligned.real_mask & front_region
    front_fake = aligned.fake_mask & front_region
    metrics = metrics_for(front_real, front_fake)

    real_result = ShapeResult(real_image, real_mask, real_bbox, real_scale)
    fake_result = ShapeResult(fake_image, fake_mask, fake_bbox, fake_scale)

    save_mask(real_mask, output_dir / "real_mask.png")
    save_mask(fake_mask, output_dir / "fake_mask.png")
    save_mask(aligned.real_mask, output_dir / "real_mask_pose_aligned.png")
    save_mask(aligned.fake_mask, output_dir / "fake_mask_pose_aligned.png")
    save_mask(front_real, output_dir / "real_front_mask.png")
    save_mask(front_fake, output_dir / "fake_front_mask.png")

    front_overlay = make_front_shape_overlay(aligned.real_mask, aligned.fake_mask, front_region)
    crop_image(front_overlay, front_box, padding=30).save(output_dir / "front_shape_difference_only.png")

    report = make_front_report(
        real_result,
        fake_result,
        aligned,
        front_real,
        front_fake,
        front_region,
        front_box,
        front_side,
        args.front_fraction,
        metrics,
    )
    report_path = output_dir / "shoe_front_shape_difference.png"
    report.save(report_path)

    print(f"Saved report: {report_path}")
    print(f"Saved front overlay: {output_dir / 'front_shape_difference_only.png'}")
    print(f"Front side: {front_side}")
    print(f"Front IoU overlap: {metrics['iou']:.3f}")
    print(f"Real-only front area: {metrics['real_only_pct']:.1f}%")
    print(f"Fake-only front area: {metrics['fake_only_pct']:.1f}%")
    print(f"Alignment rotation: {aligned.fake_rotation_degrees:+.1f} deg")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Compare the front/toe shape of real vs fake shoe photos.")
    parser.add_argument("--real", default=str(DEFAULT_REAL), help="Path to the real shoe image.")
    parser.add_argument("--fake", default=str(DEFAULT_FAKE), help="Path to the fake shoe image.")
    parser.add_argument("--output-dir", default=str(DEFAULT_OUTPUT_DIR), help="Directory for output images.")
    parser.add_argument("--max-side", type=int, default=1400, help="Resize largest image side before processing.")
    parser.add_argument("--dark-threshold", type=int, default=118, help="Threshold fallback for dark shoe mask seeding.")
    parser.add_argument("--close-size", type=int, default=25, help="Morphological closing size for joining shoe parts.")
    parser.add_argument("--smooth-size", type=int, default=17, help="Smoothing size for the final shoe mask.")
    parser.add_argument("--alignment-canvas", type=int, default=900, help="Square canvas size for pose-normalized masks.")
    parser.add_argument("--rotation-search-degrees", type=int, default=12, help="Search this many degrees around PCA alignment.")
    parser.add_argument("--rotation-step-degrees", type=int, default=2, help="Rotation search step in degrees.")
    parser.add_argument(
        "--method",
        choices=("auto", "grabcut", "threshold"),
        default="auto",
        help="Segmentation method. auto uses OpenCV GrabCut if installed, otherwise thresholding.",
    )
    parser.add_argument(
        "--front-fraction",
        type=float,
        default=0.42,
        help="Fraction of the aligned shoe length to compare from the front side.",
    )
    parser.add_argument(
        "--front-side",
        choices=("auto", "left", "right"),
        default="auto",
        help="Which aligned side is the front/toe. auto chooses the narrower end.",
    )
    parser.add_argument("--roi", help="Optional shared crop as left,top,right,bottom after resizing.")
    parser.add_argument("--real-roi", help="Optional real-image crop as left,top,right,bottom after resizing.")
    parser.add_argument("--fake-roi", help="Optional fake-image crop as left,top,right,bottom after resizing.")
    return parser


if __name__ == "__main__":
    compare_front(build_parser().parse_args())
