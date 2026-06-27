from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from pydantic import BaseModel, Field

from .envelope import ApiError, ApiMeta, dump_model

MAX_CAPTURE_REQUEST_BYTES = 16 * 1024 * 1024


class MediaLibraryConfigRequest(BaseModel):
    mediaRoot: str = Field(min_length=1, max_length=512)
    nasRoot: str | None = Field(default=None, max_length=512)


class MediaCaptureRequest(BaseModel):
    imageDataUrl: str | None = Field(default=None, max_length=MAX_CAPTURE_REQUEST_BYTES * 2)
    imageBase64: str | None = Field(default=None, max_length=MAX_CAPTURE_REQUEST_BYTES * 2)
    mediaType: str | None = Field(default=None, max_length=64)
    filename: str | None = Field(default=None, max_length=128)
    capturedAt: str | None = Field(default=None, max_length=64)


class MediaLibraryConfigPayload(BaseModel):
    mediaRoot: str
    nasRoot: str | None = None
    mode: str | None = None
    categories: dict[str, str] | None = None

    class Config:
        extra = "allow"


class MediaLibraryRootStatus(BaseModel):
    path: str | None = None
    exists: bool | None = None
    isDirectory: bool | None = None
    readable: bool | None = None
    writable: bool | None = None
    ready: bool | None = None
    errors: list[dict[str, Any]] | None = None

    class Config:
        extra = "allow"


class MediaLibraryStatusPayload(BaseModel):
    ok: bool | None = None
    mode: str | None = None
    mediaRoot: MediaLibraryRootStatus | None = None
    nasRoot: MediaLibraryRootStatus | None = None
    errors: list[dict[str, Any]] | None = None

    class Config:
        extra = "allow"


class MediaLibraryFileItem(BaseModel):
    id: str
    name: str | None = None
    relativePath: str | None = None
    category: str | None = None
    kind: str | None = None
    mimeType: str | None = None
    sizeBytes: int | None = None
    modifiedAt: str | None = None
    capturedAt: str | None = None
    archived: bool | None = None
    thumbnailUrl: str | None = None
    downloadUrl: str | None = None

    class Config:
        extra = "allow"


class MediaLibraryFilesPayload(BaseModel):
    ok: bool | None = None
    mode: str | None = None
    root: str | None = None
    count: int | None = None
    category: str | None = None
    limit: int | None = None
    items: list[MediaLibraryFileItem] | None = None
    errors: list[dict[str, Any]] | None = None

    class Config:
        extra = "allow"


class MediaLibraryCapturePayload(BaseModel):
    ok: bool | None = None
    item: MediaLibraryFileItem | None = None

    class Config:
        extra = "allow"


class MediaLibraryArchivePayload(BaseModel):
    ok: bool | None = None
    archived: bool | None = None
    reason: str | None = None
    fileId: str | None = None
    item: MediaLibraryFileItem | None = None

    class Config:
        extra = "allow"


class MediaLibraryDeletePayload(BaseModel):
    ok: bool | None = None
    deleted: bool | None = None
    id: str | None = None
    fileId: str | None = None
    relativePath: str | None = None

    class Config:
        extra = "allow"


def media_library_config_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryConfigPayload(**dict(data)))


def media_library_status_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryStatusPayload(**dict(data)))


def media_library_files_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryFilesPayload(**dict(data)))


def media_library_capture_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryCapturePayload(**dict(data)))


def media_library_archive_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryArchivePayload(**dict(data)))


def media_library_delete_payload(data: Mapping[str, Any]) -> dict[str, Any]:
    return dump_model(MediaLibraryDeletePayload(**dict(data)))


class MediaLibraryConfigEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryConfigPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class MediaLibraryStatusEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryStatusPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class MediaLibraryFilesEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryFilesPayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class MediaLibraryCaptureEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryCapturePayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class MediaLibraryArchiveEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryArchivePayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"


class MediaLibraryDeleteEnvelope(BaseModel):
    ok: bool
    data: MediaLibraryDeletePayload | None = None
    error: ApiError | None = None
    meta: ApiMeta

    class Config:
        extra = "allow"
