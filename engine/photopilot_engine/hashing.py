"""Content hashing.

Two independent signals:

* **SHA-256 of the raw bytes** — identifies *exact* duplicates (same file copied
  around). Fast, streamed in chunks so we never load a whole file into memory.
* **Perceptual hash (dHash)** — a 64-bit fingerprint of what the image *looks
  like*. Robust to re-compression and small edits, so it powers "similar photo"
  grouping. Compared with Hamming distance.

Neither value is ever shown to the user.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

import numpy as np
from PIL import Image

_CHUNK = 1 << 20  # 1 MiB


def sha256_file(path: str | Path) -> str:
    """Streamed SHA-256 of a file's bytes."""

    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(_CHUNK), b""):
            h.update(chunk)
    return h.hexdigest()


def dhash(img: Image.Image, hash_size: int = 8) -> int:
    """64-bit difference hash.

    Resize to (hash_size+1 x hash_size) grayscale, then encode whether each
    pixel is brighter than its right neighbour. Returns the bits packed into an
    integer for cheap XOR/Hamming comparisons.
    """

    small = img.convert("L").resize((hash_size + 1, hash_size), Image.BILINEAR)
    pixels = np.asarray(small, dtype=np.int16)
    diff = pixels[:, 1:] > pixels[:, :-1]
    bits = 0
    for value in diff.flatten():
        bits = (bits << 1) | int(value)
    return bits


def hamming(a: int, b: int) -> int:
    """Number of differing bits between two hashes."""

    return int(bin(a ^ b).count("1"))
