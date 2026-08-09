"""Per-video quality analysis: blur classification and a perceptual signature.

Two outputs, both computed from the frames we already extracted:

* **Blur** — we score each sampled frame's sharpness (variance-of-Laplacian,
  reusing :func:`blur.sharpness_score`) and aggregate *robustly*. A single motion
  blurred or fade-to-black frame must not condemn an otherwise good clip, so we:

  1. drop near-black frames (fades/transitions) from the aggregate,
  2. take a high percentile of the remaining frames — i.e. judge a video by the
     *sharpest moments it is capable of*. A video whose best frames are still
     soft is genuinely low quality; one that is mostly sharp with occasional
     motion blur scores well.

* **Signature** — the ordered list of per-frame dHashes
  (:func:`hashing.dhash`). Two videos of the same moment produce similar frame
  fingerprints in a similar order, which powers similar-video grouping.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from PIL import Image

from ..blur import sharpness_score
from ..hashing import dhash
from ..imageio import to_grayscale_array

# Frames dimmer than this mean luminance (0..255) are treated as fades/black and
# excluded from the blur aggregate so dark scenes aren't mislabelled as blurry.
DARK_LUMA = 18.0

# Percentile of sharpness used as the video's score (judge by the best moments).
SCORE_PERCENTILE = 80


@dataclass
class BlurThresholds:
    """Score cut-offs for the four blur classes (higher score = sharper)."""

    very: float = 40.0
    blurry: float = 80.0
    possibly: float = 140.0

    def scaled(self, factor: float) -> "BlurThresholds":
        """Sensitivity control: >1 flags more aggressively, <1 more leniently."""

        return BlurThresholds(
            very=self.very * factor,
            blurry=self.blurry * factor,
            possibly=self.possibly * factor,
        )


DEFAULT_THRESHOLDS = BlurThresholds()


@dataclass
class BlurResult:
    score: float
    cls: str  # ok | possibly_blurry | blurry | very_blurry


def classify_blur(score: float, thresholds: BlurThresholds = DEFAULT_THRESHOLDS) -> str:
    if score < thresholds.very:
        return "very_blurry"
    if score < thresholds.blurry:
        return "blurry"
    if score < thresholds.possibly:
        return "possibly_blurry"
    return "ok"


def aggregate_blur(sharpness: list[float], luminance: list[float], thresholds: BlurThresholds = DEFAULT_THRESHOLDS) -> BlurResult:
    """Pure aggregation of per-frame sharpness → one score + class."""

    if not sharpness:
        return BlurResult(0.0, "ok")
    # Prefer non-dark frames; fall back to all frames if everything is dark.
    bright = [s for s, l in zip(sharpness, luminance) if l >= DARK_LUMA]
    used = bright if bright else sharpness
    score = float(np.percentile(np.asarray(used, dtype=np.float64), SCORE_PERCENTILE))
    return BlurResult(score, classify_blur(score, thresholds))


def analyze_frames(
    frames: list[Image.Image], thresholds: BlurThresholds = DEFAULT_THRESHOLDS
) -> tuple[BlurResult, list[int]]:
    """Compute the blur result and perceptual signature for a set of frames."""

    if not frames:
        return BlurResult(0.0, "ok"), []
    sharpness: list[float] = []
    luminance: list[float] = []
    signature: list[int] = []
    for f in frames:
        gray = to_grayscale_array(f)
        sharpness.append(sharpness_score(gray))
        luminance.append(float(gray.mean()) if gray.size else 0.0)
        signature.append(dhash(f))
    return aggregate_blur(sharpness, luminance, thresholds), signature
