"""Blur detection via variance of the Laplacian.

A sharp image has strong, high-frequency edges, which produce a high-variance
Laplacian response. A blurry image is smooth, so the response variance is low.
We compute this on a downscaled grayscale array so the score is comparable
across resolutions and cheap for large libraries.

OpenCV is used when available (it is faster); otherwise a pure-NumPy
convolution produces the same result. The absolute number is never shown to the
user — the UI only ever says "Looks blurry".
"""

from __future__ import annotations

import numpy as np

try:  # pragma: no cover - optional acceleration
    import cv2  # type: ignore

    _HAVE_CV2 = True
except Exception:  # noqa: BLE001
    _HAVE_CV2 = False

# 3x3 Laplacian kernel (same as cv2.Laplacian default).
_LAPLACIAN = np.array([[0, 1, 0], [1, -4, 1], [0, 1, 0]], dtype=np.float32)

# Default threshold, tuned for downscaled (max side 1024) grayscale input.
# Exposed as "sensitivity" in the UI, not as a raw number.
DEFAULT_THRESHOLD = 100.0


def _convolve2d_valid(arr: np.ndarray, kernel: np.ndarray) -> np.ndarray:
    """Minimal 'valid' 2-D convolution using stride tricks (no SciPy dep)."""

    kh, kw = kernel.shape
    sh, sw = arr.shape
    out_h, out_w = sh - kh + 1, sw - kw + 1
    if out_h <= 0 or out_w <= 0:
        return np.zeros((0, 0), dtype=np.float32)
    windows = np.lib.stride_tricks.sliding_window_view(arr, (kh, kw))
    return np.einsum("ijkl,kl->ij", windows, kernel).astype(np.float32)


def sharpness_score(gray: np.ndarray) -> float:
    """Variance of the Laplacian. Higher = sharper. 0.0 on tiny/empty input."""

    if gray.size == 0 or min(gray.shape) < 3:
        return 0.0
    if _HAVE_CV2:  # pragma: no cover - depends on optional dependency
        lap = cv2.Laplacian(gray, cv2.CV_32F)
        return float(lap.var())
    lap = _convolve2d_valid(gray, _LAPLACIAN)
    if lap.size == 0:
        return 0.0
    return float(lap.var())


def is_blurry(score: float, threshold: float = DEFAULT_THRESHOLD) -> bool:
    return score < threshold
