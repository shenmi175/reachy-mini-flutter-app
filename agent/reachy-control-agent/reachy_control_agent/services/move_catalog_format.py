from __future__ import annotations

from typing import Any

from .move_catalog_model import MoveCatalogSettings


def motion_duration_seconds(data: dict[str, Any]) -> float | None:
    times = data.get("time")
    if isinstance(times, list) and times:
        try:
            return round(float(times[-1]), 2)
        except (TypeError, ValueError):
            return None
    return None


def categorize_move(name: str, category: str) -> str:
    if category == "dance":
        return "dance"
    patterns = {
        "happy": ["cheerful", "enthusiastic", "laugh", "proud", "success", "loving", "grateful", "relief", "electric", "serenity", "calming"],
        "sad": ["sad", "downcast", "lonely", "dying", "tired", "exhausted", "resigned"],
        "curious": ["curious", "inquiring", "attentive", "thoughtful"],
        "surprised": ["surprised", "amazed"],
        "angry": ["rage", "furious", "irritated", "frustrated", "contempt", "reprimand", "displeased", "disgusted"],
        "fear": ["fear", "scared", "anxiety", "uncomfortable"],
        "confused": ["confused", "uncertain", "lost", "incomprehensible"],
        "response": ["yes", "no", "oops", "come", "welcoming", "understanding", "helpful", "go_away"],
        "mood": ["boredom", "indifferent", "shy", "impatient", "sleep"],
    }
    lowered = name.lower()
    for label, keywords in patterns.items():
        if any(keyword in lowered for keyword in keywords):
            return label
    return "other"


def move_tags(category: str, classification: str, has_audio: bool, has_preview: bool) -> list[str]:
    tags = {category, classification}
    if has_audio:
        tags.add("audio")
    if has_preview:
        tags.add("3d-preview")
    return sorted(tag for tag in tags if tag)


def move_catalog_stats(items: list[dict[str, Any]], settings: MoveCatalogSettings) -> dict[str, Any]:
    emotion_count = sum(1 for item in items if item.get("category") == "emotion")
    dance_count = sum(1 for item in items if item.get("category") == "dance")
    return {
        "total": len(items),
        "total_emotions": emotion_count,
        "total_dances": dance_count,
        "total_audio": sum(1 for item in items if item.get("audio_available")),
        "total_sim_previews": sum(1 for item in items if item.get("sim_preview_available")),
        "reference_emotions": settings.reference_move_counts["emotion"],
        "reference_dances": settings.reference_move_counts["dance"],
    }


def move_catalog_notes(stats: dict[str, Any]) -> list[str]:
    notes: list[str] = []
    if stats["total_emotions"] and stats["total_emotions"] != stats["reference_emotions"]:
        notes.append(f"Live emotion count is {stats['total_emotions']}; Hello World reference says {stats['reference_emotions']}.")
    if stats["total_dances"] and stats["total_dances"] != stats["reference_dances"]:
        notes.append(f"Live dance count is {stats['total_dances']}; Hello World reference says {stats['reference_dances']}.")
    return notes


def humanize_move_name(value: str) -> str:
    return value.replace("_", " ").replace("-", " ").title()


def move_category_rank(category: str) -> int:
    return {"emotion": 0, "dance": 1, "custom": 2, "system": 3}.get(category, 4)
