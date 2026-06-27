from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from fastapi import HTTPException

from .move_catalog_model import MoveCatalogSettings


def dataset_snapshot_dir(dataset_name: str, settings: MoveCatalogSettings) -> Path | None:
    cache_name = f"datasets--{dataset_name.replace('/', '--')}"
    for root in settings.dataset_roots:
        snapshots_dir = root / cache_name / "snapshots"
        if not snapshots_dir.exists():
            continue
        snapshots = [path for path in snapshots_dir.iterdir() if path.is_dir()]
        if snapshots:
            return sorted(snapshots, key=lambda path: path.stat().st_mtime, reverse=True)[0]
    return None


def load_move_simulation(move_type: str, name: str, settings: MoveCatalogSettings) -> dict[str, Any]:
    move_name = validate_move_name(name)
    sim_path = find_sim_motion_path(move_type, move_name, settings)
    if sim_path:
        data = read_json_object(sim_path)
        if data is None:
            raise HTTPException(status_code=500, detail=f"Failed to load sim motion: {move_name}")
        data.setdefault("name", move_name)
        data.setdefault("type", move_type)
        data.setdefault("source", "sim_motions")
        return data

    dataset_path = move_dataset_json_path(move_type, move_name, settings)
    if dataset_path:
        data = read_json_object(dataset_path)
        if data is not None:
            frames = []
            for target in data.get("set_target_data", []) if isinstance(data.get("set_target_data"), list) else []:
                if not isinstance(target, dict):
                    continue
                frames.append({
                    "head": target.get("head"),
                    "body_yaw": target.get("body_yaw", 0),
                    "antennas": target.get("antennas", [0, 0]),
                })
            if frames:
                return {
                    "name": move_name,
                    "type": move_type,
                    "source": "dataset",
                    "time": data.get("time", []),
                    "frames": frames,
                    "description": data.get("description", ""),
                }
    raise HTTPException(status_code=404, detail=f"Simulation preview not found: {move_name}")


def find_sim_motion_path(category: str, name: str, settings: MoveCatalogSettings) -> Path | None:
    move_name = validate_move_name(name)
    folder = "emotions" if category == "emotion" else "dances" if category == "dance" else category
    for root in settings.sim_motion_roots:
        candidate = root / folder / f"{move_name}.json"
        if candidate.exists() and candidate.is_file():
            return candidate
    return None


def move_audio_path(category: str, name: str, settings: MoveCatalogSettings) -> Path | None:
    if category != "emotion":
        return None
    move_name = validate_move_name(name)
    dataset_dir = dataset_snapshot_dir(settings.emotion_dataset, settings)
    if not dataset_dir:
        return None
    candidate = dataset_dir / f"{move_name}.wav"
    return candidate if candidate.exists() and candidate.is_file() else None


def move_dataset_json_path(category: str, name: str, settings: MoveCatalogSettings) -> Path | None:
    move_name = validate_move_name(name)
    dataset = dataset_for_category(category, settings)
    dataset_dir = dataset_snapshot_dir(dataset, settings) if dataset else None
    if not dataset_dir:
        return None
    candidate = dataset_dir / f"{move_name}.json"
    return candidate if candidate.exists() and candidate.is_file() else None


def model_urdf_root(settings: MoveCatalogSettings) -> Path | None:
    roots: list[Path] = []
    try:
        import reachy_mini  # type: ignore[import-not-found]

        roots.append(Path(reachy_mini.__file__).parent / "descriptions" / "reachy_mini" / "urdf")
    except ImportError:
        pass
    roots.extend(settings.urdf_roots)
    for root in roots:
        if root.exists() and root.is_dir():
            return root
    return None


def safe_child_path(root: Path, relative_path: str) -> Path:
    if not relative_path or Path(relative_path).is_absolute():
        raise ValueError("invalid relative path")
    root_resolved = root.resolve()
    candidate = (root_resolved / relative_path).resolve()
    try:
        candidate.relative_to(root_resolved)
    except ValueError as exc:
        raise ValueError("path escapes root") from exc
    return candidate


def validate_move_name(name: str) -> str:
    value = name.strip()
    if not value or "/" in value or "\\" in value or value.startswith(".") or ".." in value:
        raise HTTPException(status_code=400, detail="Invalid move name")
    return value


def read_json_object(path: Path) -> dict[str, Any] | None:
    try:
        data = json.loads(path.read_text())
    except Exception:
        return None
    return data if isinstance(data, dict) else None


def dataset_for_category(category: str, settings: MoveCatalogSettings) -> str:
    if category == "emotion":
        return settings.emotion_dataset
    if category == "dance":
        return settings.dance_dataset
    return ""
