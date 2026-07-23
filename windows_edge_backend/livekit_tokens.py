from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
from typing import Any
from uuid import uuid4


def create_livekit_room_token(
    *,
    api_key: str,
    api_secret: str,
    room: str,
    identity: str,
    name: str = "",
    ttl_seconds: int = 3600,
    can_publish: bool = True,
    can_subscribe: bool = True,
    can_publish_data: bool = True,
    can_publish_sources: list[str] | None = None,
) -> str:
    now = int(time.time())
    payload: dict[str, Any] = {
        "jti": uuid4().hex,
        "iss": api_key,
        "sub": identity,
        "nbf": now - 5,
        "exp": now + ttl_seconds,
        "video": {
            "room": room,
            "roomJoin": True,
            "canPublish": can_publish,
            "canSubscribe": can_subscribe,
            "canPublishData": can_publish_data,
        },
    }
    if can_publish_sources is not None:
        payload["video"]["canPublishSources"] = list(can_publish_sources)
    if name:
        payload["name"] = name
    return _sign_hs256({"alg": "HS256", "typ": "JWT"}, payload, api_secret)


def create_livekit_room_record_token(
    *,
    api_key: str,
    api_secret: str,
    ttl_seconds: int = 600,
) -> str:
    now = int(time.time())
    payload: dict[str, Any] = {
        "jti": uuid4().hex,
        "iss": api_key,
        "nbf": now - 5,
        "exp": now + ttl_seconds,
        "video": {"roomRecord": True},
    }
    return _sign_hs256({"alg": "HS256", "typ": "JWT"}, payload, api_secret)


def _sign_hs256(header: dict[str, Any], payload: dict[str, Any], secret: str) -> str:
    encoded_header = _b64url_json(header)
    encoded_payload = _b64url_json(payload)
    signing_input = f"{encoded_header}.{encoded_payload}".encode("ascii")
    signature = hmac.new(secret.encode("utf-8"), signing_input, hashlib.sha256).digest()
    return f"{encoded_header}.{encoded_payload}.{_b64url(signature)}"


def _b64url_json(value: dict[str, Any]) -> str:
    raw = json.dumps(value, separators=(",", ":"), sort_keys=True).encode("utf-8")
    return _b64url(raw)


def _b64url(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).decode("ascii").rstrip("=")
