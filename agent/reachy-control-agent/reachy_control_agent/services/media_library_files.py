from __future__ import annotations

import base64
import binascii
import mimetypes
import os
import re
import tempfile
from datetime import datetime
from pathlib import Path
from typing import Any

from fastapi import HTTPException

MAX_CAPTURE_BYTES = 16 * 1024 * 1024
MIN_VALID_RECORDING_BYTES = 4096
MEDIA_LIBRARY_API_PREFIX = "/api/v2/media/library"
MEDIA_DIRS = {
    "capture": "captures",
    "recording": "recordings",
    "video": "videos",
}
IGNORED_DIRS = {"thumbnails", "tmp", ".tmp", ".cache"}
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".gif"}
VIDEO_EXTENSIONS = {".mp4", ".mov", ".mkv", ".webm", ".avi"}
AUDIO_EXTENSIONS = {".wav", ".mp3", ".m4a", ".ogg", ".flac"}
BLOCKED_PATH_MARKERS = {
    "/.ssh",
    "/etc/shadow",
    "/etc/sudoers",
    "/etc/smbcredentials",
    "id_rsa",
    "id_ed25519",
    "authorized_keys",
    "known_hosts",
}


def validate_root_path(value: str | Path) -> Path:
    text = str(value).strip()
    normalized = text.replace("\\", "/")
    lower = normalized.lower()
    if not text or "\n" in text or "\r" in text:
        raise HTTPException(status_code=400, detail="Media path cannot be empty or contain new lines")
    if not Path(text).is_absolute():
        raise HTTPException(status_code=400, detail="Media path must be an absolute robot path")
    if "/../" in normalized or normalized.endswith("/.."):
        raise HTTPException(status_code=400, detail="Media path cannot traverse parent directories")
    if any(marker in lower for marker in BLOCKED_PATH_MARKERS):
        raise HTTPException(status_code=400, detail="Media path is blocked because it may contain credentials or secrets")
    return Path(text).expanduser()


def root_status(root: Path, require_write: bool = True) -> dict[str, Any]:
    errors: list[dict[str, str]] = []
    exists = root.exists()
    is_directory = root.is_dir()
    readable = exists and is_directory and os.access(root, os.R_OK)
    writable = False
    if exists and is_directory:
        if os.access(root, os.W_OK):
            writable = True
        if require_write:
            try:
                fd, temp_path = tempfile.mkstemp(prefix=".reachy-write-test-", dir=str(root))
                os.close(fd)
                Path(temp_path).unlink(missing_ok=True)
                writable = True
            except Exception as exc:  # noqa: BLE001
                writable = False
                errors.append({"code": "not_writable", "message": str(exc)})
    if not exists:
        errors.append({"code": "missing", "message": f"{root} does not exist"})
    elif not is_directory:
        errors.append({"code": "not_directory", "message": f"{root} is not a directory"})
    elif not readable:
        errors.append({"code": "not_readable", "message": f"{root} is not readable"})
    return {
        "path": str(root),
        "exists": exists,
        "isDirectory": is_directory,
        "readable": readable,
        "writable": writable,
        "ready": exists and is_directory and readable and (writable if require_write else True),
        "errors": errors,
    }


def resolve_within(root: Path, path: Path) -> Path:
    root_resolved = root.resolve()
    resolved = path.resolve()
    try:
        resolved.relative_to(root_resolved)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Media path resolves outside the configured root") from exc
    return resolved


def resolve_relative(root: Path, relative_path: str) -> Path:
    if not relative_path or Path(relative_path).is_absolute() or "\n" in relative_path or "\r" in relative_path:
        raise HTTPException(status_code=400, detail="Invalid media file id")
    path = Path(relative_path.replace("\\", "/"))
    if ".." in path.parts:
        raise HTTPException(status_code=400, detail="Invalid media file id")
    return resolve_within(root, root / path)


def media_item(root: Path, nas_root: Path, path: Path, relative_path: str) -> dict[str, Any] | None:
    extension = path.suffix.lower()
    kind = media_kind(extension)
    if not kind:
        return None
    category = media_category(relative_path, kind)
    stat = path.stat()
    mime_type = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    file_id = encode_file_id(relative_path)
    archived = is_archived(relative_path)
    root_kind = "nas" if same_or_child(root, nas_root) or same_or_child(nas_root, root) else "media"
    return {
        "id": file_id,
        "name": path.name,
        "category": category,
        "kind": kind,
        "root": root_kind,
        "relativePath": relative_path,
        "sizeBytes": stat.st_size,
        "modifiedAt": datetime.fromtimestamp(stat.st_mtime).isoformat(),
        "mimeType": mime_type,
        "thumbnailUrl": media_library_file_url(file_id, "thumbnail"),
        "downloadUrl": media_library_file_url(file_id, "download"),
        "archived": archived,
        "errors": [],
    }


def invalid_recording_item(item: dict[str, Any]) -> bool:
    return (
        item.get("category") == "recording"
        and item.get("kind") == "video"
        and int(item.get("sizeBytes") or 0) <= MIN_VALID_RECORDING_BYTES
    )


def media_library_file_url(file_id: str, action: str) -> str:
    return f"{MEDIA_LIBRARY_API_PREFIX}/files/{file_id}/{action}"


def media_kind(extension: str) -> str | None:
    if extension in IMAGE_EXTENSIONS:
        return "image"
    if extension in VIDEO_EXTENSIONS:
        return "video"
    if extension in AUDIO_EXTENSIONS:
        return "audio"
    return None


def media_category(relative_path: str, kind: str) -> str:
    first_part = relative_path.split("/", 1)[0]
    if first_part == MEDIA_DIRS["capture"]:
        return "capture"
    if first_part == MEDIA_DIRS["recording"]:
        return "recording"
    if first_part == MEDIA_DIRS["video"]:
        return "video"
    if kind == "image":
        return "capture"
    if kind == "audio":
        return "recording"
    return "video"


def is_archived(relative_path: str) -> bool:
    parts = relative_path.split("/")
    return len(parts) >= 3 and parts[0] in MEDIA_DIRS.values() and re.fullmatch(r"\d{4}-\d{2}-\d{2}", parts[1]) is not None


def same_or_child(left: Path, right: Path) -> bool:
    try:
        left.resolve().relative_to(right.resolve())
        return True
    except ValueError:
        return False


def encode_file_id(relative_path: str) -> str:
    return base64.urlsafe_b64encode(relative_path.encode("utf-8")).decode("ascii").rstrip("=")


def decode_file_id(file_id: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,512}", file_id):
        raise HTTPException(status_code=400, detail="Invalid media file id")
    try:
        padding = "=" * (-len(file_id) % 4)
        return base64.urlsafe_b64decode(f"{file_id}{padding}").decode("utf-8")
    except (binascii.Error, UnicodeDecodeError) as exc:
        raise HTTPException(status_code=400, detail="Invalid media file id") from exc


def normalize_category_filter(category: str | None) -> str | None:
    if category in (None, "", "all"):
        return None
    if category not in MEDIA_DIRS:
        raise HTTPException(status_code=400, detail="category must be capture, recording, video, or all")
    return category


def decode_capture_payload(request: Any) -> tuple[bytes, str]:
    media_type = request.mediaType or "image/jpeg"
    raw = request.imageBase64
    if request.imageDataUrl:
        prefix, separator, payload = request.imageDataUrl.partition(",")
        if not separator or ";base64" not in prefix:
            raise HTTPException(status_code=400, detail="imageDataUrl must be a base64 data URL")
        media_type = prefix.removeprefix("data:").split(";", 1)[0] or media_type
        raw = payload
    if media_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise HTTPException(status_code=400, detail="Only JPEG, PNG, and WebP captures are supported")
    if not raw:
        raise HTTPException(status_code=400, detail="Capture image payload is required")
    try:
        payload = base64.b64decode(raw, validate=True)
    except binascii.Error as exc:
        raise HTTPException(status_code=400, detail="Capture image payload is not valid base64") from exc
    if not payload or len(payload) > MAX_CAPTURE_BYTES:
        raise HTTPException(status_code=413, detail="Capture image payload is empty or too large")
    return payload, media_type


def extension_for_media_type(media_type: str) -> str:
    if media_type == "image/png":
        return ".png"
    if media_type == "image/webp":
        return ".webp"
    return ".jpg"


def capture_timestamp(value: str | None) -> datetime:
    if value:
        try:
            return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone().replace(tzinfo=None)
        except ValueError:
            pass
    return datetime.now()


def sanitize_filename(value: str, fallback_extension: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "-", Path(value).name).strip(".-")
    if not cleaned:
        cleaned = f"reachy-capture{fallback_extension}"
    if Path(cleaned).suffix.lower() not in IMAGE_EXTENSIONS | VIDEO_EXTENSIONS | AUDIO_EXTENSIONS:
        cleaned = f"{cleaned}{fallback_extension}"
    return cleaned[:128]


def unique_child_path(directory: Path, filename: str) -> Path:
    candidate = directory / filename
    if not candidate.exists():
        return candidate
    stem = candidate.stem
    suffix = candidate.suffix
    for index in range(1, 1000):
        next_candidate = directory / f"{stem}-{index}{suffix}"
        if not next_candidate.exists():
            return next_candidate
    raise HTTPException(status_code=409, detail="Could not allocate a unique media filename")
