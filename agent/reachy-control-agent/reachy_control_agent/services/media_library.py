from __future__ import annotations

import html
import json
import os
import shutil
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path
from typing import Any

from fastapi import HTTPException
from fastapi.responses import FileResponse, Response

from ..schemas.media_library import MediaCaptureRequest, MediaLibraryConfigRequest
from .media_library_files import (
    IGNORED_DIRS,
    MEDIA_DIRS,
    capture_timestamp,
    decode_capture_payload,
    decode_file_id,
    extension_for_media_type,
    invalid_recording_item,
    media_item,
    normalize_category_filter,
    resolve_relative,
    resolve_within,
    root_status,
    sanitize_filename,
    unique_child_path,
    validate_root_path,
)

DEFAULT_MEDIA_LIBRARY_ROOT = "/mnt/reachy-media"
DEFAULT_CONFIG_PATH = Path.home() / ".config" / "reachy-control-agent" / "media-library.json"


class MediaLibraryConfigStore:
    def __init__(self, config_path: Path | None = None, default_root: str | None = None) -> None:
        self.config_path = config_path or Path(os.getenv("REACHY_MEDIA_LIBRARY_CONFIG", str(DEFAULT_CONFIG_PATH))).expanduser()
        self.default_root = default_root or os.getenv("REACHY_MEDIA_LIBRARY_PATH", DEFAULT_MEDIA_LIBRARY_ROOT)

    def get_config(self) -> dict[str, Any]:
        data = self._read_config()
        media_root = data.get("mediaRoot") or self.default_root
        nas_root = data.get("nasRoot") or media_root
        return {
            "mediaRoot": str(validate_root_path(media_root)),
            "nasRoot": str(validate_root_path(nas_root)),
            "mode": "direct-nas",
            "categories": MEDIA_DIRS,
        }

    def update_config(self, request: MediaLibraryConfigRequest) -> dict[str, Any]:
        media_root = validate_root_path(request.mediaRoot)
        nas_root = validate_root_path(request.nasRoot or request.mediaRoot)
        payload = {"mediaRoot": str(media_root), "nasRoot": str(nas_root)}
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        self.config_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        return self.get_config()

    def _read_config(self) -> dict[str, Any]:
        try:
            if self.config_path.exists():
                data = json.loads(self.config_path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    return data
        except Exception:
            return {}
        return {}


class MediaLibraryService:
    def __init__(
        self,
        config_path: Path | None = None,
        default_root: str | None = None,
        config_store: MediaLibraryConfigStore | None = None,
    ) -> None:
        self.config_store = config_store or MediaLibraryConfigStore(config_path=config_path, default_root=default_root)

    def get_config(self) -> dict[str, Any]:
        return self.config_store.get_config()

    def update_config(self, request: MediaLibraryConfigRequest) -> dict[str, Any]:
        return self.config_store.update_config(request)

    def status(self) -> dict[str, Any]:
        config = self.get_config()
        media = self._root_status_without_automount(Path(config["mediaRoot"]))
        nas = self._root_status_without_automount(Path(config["nasRoot"]))
        errors = [*media["errors"], *nas["errors"]]
        return {
            "ok": media["ready"] and nas["ready"],
            "mode": "direct-nas",
            "mediaRoot": media,
            "nasRoot": nas,
            "errors": errors,
        }

    def list_files(self, category: str | None = None, limit: int = 500) -> dict[str, Any]:
        normalized_category = normalize_category_filter(category)
        config = self.get_config()
        root_candidate = Path(config["mediaRoot"])
        root_check = self._root_status_without_automount(root_candidate, require_write=False)
        if not root_check["ready"]:
            return {
                "ok": False,
                "mode": "direct-nas",
                "root": str(root_candidate),
                "count": 0,
                "items": [],
                "errors": root_check["errors"],
                "rootStatus": root_check,
            }
        root = self._require_root_ready(root_candidate, require_write=False)
        nas_root = validate_root_path(config["nasRoot"])
        items: list[dict[str, Any]] = []
        errors: list[dict[str, str]] = []
        hidden_invalid_count = 0
        for candidate in sorted(root.rglob("*"), key=lambda path: path.stat().st_mtime if path.exists() else 0, reverse=True):
            if len(items) >= max(1, min(limit, 2000)):
                break
            try:
                if not candidate.is_file():
                    continue
                resolved = resolve_within(root, candidate)
                relative_path = resolved.relative_to(root.resolve()).as_posix()
                if any(part in IGNORED_DIRS for part in Path(relative_path).parts):
                    continue
                item = media_item(root, nas_root, resolved, relative_path)
                if not item:
                    continue
                if invalid_recording_item(item):
                    hidden_invalid_count += 1
                    continue
                if normalized_category and item["category"] != normalized_category:
                    continue
                items.append(item)
            except Exception as exc:  # noqa: BLE001
                errors.append({"path": str(candidate), "error": str(exc)})
        return {
            "ok": True,
            "mode": "direct-nas",
            "root": str(root),
            "count": len(items),
            "hiddenInvalidCount": hidden_invalid_count,
            "items": items,
            "errors": errors,
        }

    def save_capture(self, request: MediaCaptureRequest) -> dict[str, Any]:
        config = self.get_config()
        root = self._require_root_ready(Path(config["mediaRoot"]), require_write=True)
        nas_root = validate_root_path(config["nasRoot"])
        payload, media_type = decode_capture_payload(request)
        extension = extension_for_media_type(media_type)
        timestamp = capture_timestamp(request.capturedAt)
        filename = sanitize_filename(request.filename or f"reachy-capture-{timestamp:%Y%m%d-%H%M%S}{extension}", extension)
        target_dir = root / MEDIA_DIRS["capture"] / timestamp.strftime("%Y-%m-%d")
        target_dir.mkdir(parents=True, exist_ok=True)
        target = unique_child_path(target_dir, filename)
        resolved_target = resolve_within(root, target)
        fd, temp_path = tempfile.mkstemp(prefix=".capture-", suffix=extension, dir=str(target_dir))
        try:
            with os.fdopen(fd, "wb") as handle:
                handle.write(payload)
            Path(temp_path).replace(resolved_target)
        finally:
            Path(temp_path).unlink(missing_ok=True)
        item = media_item(root, nas_root, resolved_target, resolved_target.relative_to(root.resolve()).as_posix())
        return {"ok": True, "item": item}

    def allocate_recording_path(self, filename: str | None = None, captured_at: str | None = None) -> Path:
        config = self.get_config()
        root = self._require_root_ready(Path(config["mediaRoot"]), require_write=True)
        timestamp = capture_timestamp(captured_at)
        target_dir = root / MEDIA_DIRS["recording"] / timestamp.strftime("%Y-%m-%d")
        target_dir.mkdir(parents=True, exist_ok=True)
        name = sanitize_filename(filename or f"reachy-recording-{timestamp:%Y%m%d-%H%M%S}.mp4", ".mp4")
        return resolve_within(root, unique_child_path(target_dir, name))

    def item_for_recording_path(self, recording_path: str | Path) -> dict[str, Any] | None:
        config = self.get_config()
        root = self._require_root_ready(Path(config["mediaRoot"]), require_write=False)
        nas_root = validate_root_path(config["nasRoot"])
        path = resolve_within(root, Path(recording_path))
        if not path.exists() or not path.is_file():
            return None
        return media_item(root, nas_root, path, path.relative_to(root.resolve()).as_posix())

    def thumbnail_response(self, file_id: str) -> Response | FileResponse:
        root, nas_root, file_path, relative_path = self._file_from_id(file_id)
        item = media_item(root, nas_root, file_path, relative_path)
        if not item:
            raise HTTPException(status_code=404, detail="Media file not found")
        if item["kind"] == "image":
            return FileResponse(file_path, media_type=item["mimeType"])
        label = html.escape(item["kind"].upper())
        name = html.escape(item["name"][:48])
        svg = (
            "<svg xmlns='http://www.w3.org/2000/svg' width='320' height='180' viewBox='0 0 320 180'>"
            "<rect width='320' height='180' rx='10' fill='#10231e'/>"
            "<rect x='18' y='18' width='284' height='144' rx='8' fill='#17372f'/>"
            f"<text x='160' y='80' text-anchor='middle' fill='#e9f5ef' font-family='Arial' font-size='28' font-weight='700'>{label}</text>"
            f"<text x='160' y='112' text-anchor='middle' fill='#b7cbc3' font-family='Arial' font-size='16'>{name}</text>"
            "</svg>"
        )
        return Response(svg, media_type="image/svg+xml")

    def download_response(self, file_id: str) -> FileResponse:
        root, nas_root, file_path, relative_path = self._file_from_id(file_id)
        item = media_item(root, nas_root, file_path, relative_path)
        if not item:
            raise HTTPException(status_code=404, detail="Media file not found")
        return FileResponse(file_path, media_type=item["mimeType"], filename=item["name"])

    def delete_file(self, file_id: str) -> dict[str, Any]:
        _, _, file_path, relative_path = self._file_from_id(file_id)
        file_path.unlink()
        return {"ok": True, "deleted": True, "id": file_id, "relativePath": relative_path}

    def archive_file(self, file_id: str) -> dict[str, Any]:
        root, nas_root, file_path, relative_path = self._file_from_id(file_id)
        item = media_item(root, nas_root, file_path, relative_path)
        if not item:
            raise HTTPException(status_code=404, detail="Media file not found")
        if item["archived"]:
            return {"ok": True, "archived": False, "reason": "already_archived", "item": item}
        category_dir = MEDIA_DIRS.get(item["category"])
        if not category_dir:
            raise HTTPException(status_code=400, detail="Only captures, recordings, and videos can be archived")
        self._require_root_ready(root, require_write=True)
        date_dir = datetime.fromtimestamp(file_path.stat().st_mtime).strftime("%Y-%m-%d")
        target_dir = root / category_dir / date_dir
        target_dir.mkdir(parents=True, exist_ok=True)
        target = unique_child_path(target_dir, file_path.name)
        resolved_target = resolve_within(root, target)
        shutil.move(str(file_path), str(resolved_target))
        next_item = media_item(root, nas_root, resolved_target, resolved_target.relative_to(root.resolve()).as_posix())
        return {"ok": True, "archived": True, "item": next_item}

    def _media_root(self) -> Path:
        return validate_root_path(self.get_config()["mediaRoot"])

    def require_media_root_ready(self, require_write: bool = True) -> Path:
        return self._require_root_ready(self._media_root(), require_write=require_write)

    def _root_status_without_automount(self, root: Path, require_write: bool = True) -> dict[str, Any]:
        automount = _automount_placeholder_status(root)
        if automount is not None:
            return automount
        return root_status(root, require_write=require_write)

    def _root_status_with_automount(self, root: Path, require_write: bool = True) -> dict[str, Any]:
        status = self._root_status_without_automount(root, require_write=require_write)
        if not _has_status_error(status, "media_root_automount_not_ready"):
            return status
        return root_status(root, require_write=require_write)

    def _require_root_ready(self, root: Path, require_write: bool) -> Path:
        status = self._root_status_with_automount(root, require_write=require_write)
        if not status["exists"]:
            detail = _first_status_error(status, "media_root_missing", f"Media root does not exist: {root}")
            raise HTTPException(status_code=503, detail=detail)
        if not status["isDirectory"]:
            detail = _first_status_error(status, "media_root_not_directory", f"Media root is not a directory: {root}")
            raise HTTPException(status_code=503, detail=detail)
        if require_write and not status["writable"]:
            detail = _first_status_error(status, "media_root_not_writable", f"Media root is not writable: {root}")
            raise HTTPException(status_code=503, detail=detail)
        return root.resolve()

    def _file_from_id(self, file_id: str) -> tuple[Path, Path, Path, str]:
        root = self._require_root_ready(self._media_root(), require_write=False)
        nas_root = validate_root_path(self.get_config()["nasRoot"])
        relative_path = decode_file_id(file_id)
        file_path = resolve_relative(root, relative_path)
        if not file_path.exists() or not file_path.is_file():
            raise HTTPException(status_code=404, detail="Media file not found")
        return root, nas_root, file_path, relative_path


def _automount_placeholder_status(root: Path) -> dict[str, Any] | None:
    if os.name != "posix" or shutil.which("systemctl") is None:
        return None
    automount_unit = _systemd_unit_name(root, "automount")
    mount_unit = _systemd_unit_name(root, "mount")
    if not automount_unit or not mount_unit:
        return None
    automount = _systemctl_show(automount_unit)
    if automount.get("LoadState") not in {"loaded", "masked"}:
        return None
    mount = _systemctl_show(mount_unit)
    mount_active = mount.get("ActiveState") == "active" and mount.get("SubState") == "mounted"
    if mount_active:
        return None
    source = mount.get("What") or "systemd-1"
    fstype = mount.get("Type") or "autofs"
    message = f"Media root is an automount placeholder and is not mounted: {root}"
    return {
        "path": str(root),
        "exists": True,
        "isDirectory": False,
        "readable": False,
        "writable": False,
        "ready": False,
        "errors": [
            {
                "code": "media_root_automount_not_ready",
                "message": message,
                "severity": "warn",
            }
        ],
        "mount": {
            "target": str(root),
            "source": source,
            "fstype": fstype,
            "options": mount.get("Options"),
            "automountUnit": automount_unit,
            "mountUnit": mount_unit,
            "automountState": automount.get("ActiveState"),
            "mountState": mount.get("ActiveState"),
            "mountSubState": mount.get("SubState"),
            "result": mount.get("Result"),
        },
    }


def _has_status_error(status: dict[str, Any], code: str) -> bool:
    return any(
        isinstance(error, dict) and error.get("code") == code
        for error in status.get("errors", [])
    )


def _systemd_unit_name(root: Path, suffix: str) -> str | None:
    if shutil.which("systemd-escape") is None:
        return None
    try:
        completed = subprocess.run(
            ["systemd-escape", "--path", f"--suffix={suffix}", str(root)],
            check=False,
            capture_output=True,
            text=True,
            timeout=0.25,
        )
    except Exception:  # noqa: BLE001
        return None
    if completed.returncode != 0:
        return None
    unit = completed.stdout.strip()
    return unit or None


def _systemctl_show(unit: str) -> dict[str, str]:
    try:
        completed = subprocess.run(
            [
                "systemctl",
                "show",
                unit,
                "--no-pager",
                "-p",
                "LoadState",
                "-p",
                "ActiveState",
                "-p",
                "SubState",
                "-p",
                "Where",
                "-p",
                "What",
                "-p",
                "Type",
                "-p",
                "Options",
                "-p",
                "Result",
            ],
            check=False,
            capture_output=True,
            text=True,
            timeout=0.5,
        )
    except Exception:  # noqa: BLE001
        return {}
    values: dict[str, str] = {}
    for line in completed.stdout.splitlines():
        key, sep, value = line.partition("=")
        if sep:
            values[key] = value
    return values


def _first_status_error(status: dict[str, Any], fallback_code: str, fallback_message: str) -> dict[str, Any]:
    errors = status.get("errors")
    if isinstance(errors, list) and errors:
        first = errors[0]
        if isinstance(first, dict):
            return {
                "code": first.get("code") or fallback_code,
                "message": first.get("message") or fallback_message,
                "rootStatus": status,
            }
    return {"code": fallback_code, "message": fallback_message, "rootStatus": status}
