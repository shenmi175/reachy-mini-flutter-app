from __future__ import annotations

from pydantic import BaseModel, Field


class MediaRecordingStartRequest(BaseModel):
    filename: str | None = Field(default=None, max_length=128)
    capturedAt: str | None = Field(default=None, max_length=64)
