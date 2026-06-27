from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class MoveCatalogSettings:
    emotion_dataset: str
    dance_dataset: str
    reference_move_counts: dict[str, int]
    dataset_roots: list[Path]
    sim_motion_roots: list[Path]
    urdf_roots: list[Path]
