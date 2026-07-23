from __future__ import annotations

import math
from typing import Any

import numpy as np


def _dbfs(rms: float) -> float:
    return 20.0 * math.log10(max(float(rms), 1e-9))


def analyze_residual_echo(
    reference: np.ndarray,
    observed: np.ndarray,
    *,
    sample_rate: int = 16_000,
    noise_floor_seconds: float = 2.0,
    max_delay_ms: int = 500,
    correlation_threshold: float = 0.25,
    noise_margin_db: float = 6.0,
    consecutive_windows_required: int = 3,
) -> dict[str, Any]:
    """Measure residual echo from a known far-end reference.

    Both inputs are mono floating point PCM in [-1, 1].  This intentionally
    reports leakage/correlation rather than ERLE because the pre-XMOS near-end
    microphone signal is not available on the Windows bridge.
    """

    ref = np.asarray(reference, dtype=np.float32).reshape(-1)
    obs = np.asarray(observed, dtype=np.float32).reshape(-1)
    size = min(ref.size, obs.size)
    if size < sample_rate:
        return {
            "valid": False,
            "reason": "insufficient_audio",
            "estimatedEchoDelayMs": 0.0,
            "normalizedEchoCorrelation": 0.0,
            "echoLeakageDb": -180.0,
            "robotNoiseFloorDbfs": -180.0,
            "echoDetected": False,
            "consecutiveEchoWindows": 0,
            "windowCount": 0,
        }
    ref = ref[:size]
    obs = obs[:size]
    noise_samples = min(size, max(1, int(noise_floor_seconds * sample_rate)))
    noise_floor_dbfs = _dbfs(np.sqrt(np.mean(np.square(obs[:noise_samples]))))

    # FFT correlation keeps a 13-second probe inexpensive.  Only non-negative
    # delays are considered because the robot microphone cannot precede the
    # signal injected into its speaker path.
    fft_size = 1 << (int(ref.size + obs.size - 1).bit_length())
    cross = np.fft.rfft(obs, fft_size) * np.conj(np.fft.rfft(ref, fft_size))
    cross /= np.maximum(np.abs(cross), 1e-12)
    correlation = np.fft.irfft(cross, fft_size)
    max_shift = min(int(max_delay_ms * sample_rate / 1000), size - 1)
    delay_samples = int(np.argmax(np.abs(correlation[: max_shift + 1])))

    aligned_ref = ref[: size - delay_samples]
    aligned_obs = obs[delay_samples:size]
    window_size = sample_rate
    window_metrics: list[dict[str, float | bool]] = []
    consecutive = 0
    max_consecutive = 0
    correlations: list[float] = []
    leakage_values: list[float] = []
    for start in range(0, aligned_ref.size - window_size + 1, window_size):
        x = aligned_ref[start : start + window_size]
        y = aligned_obs[start : start + window_size]
        x_rms = float(np.sqrt(np.mean(np.square(x))))
        y_rms = float(np.sqrt(np.mean(np.square(y))))
        if _dbfs(x_rms) < -45.0:
            continue
        denominator = float(np.linalg.norm(x) * np.linalg.norm(y))
        normalized = abs(float(np.dot(x, y)) / denominator) if denominator else 0.0
        leakage_db = 20.0 * math.log10(max(y_rms, 1e-9) / max(x_rms, 1e-9))
        detected = (
            normalized >= correlation_threshold
            and _dbfs(y_rms) >= noise_floor_dbfs + noise_margin_db
        )
        consecutive = consecutive + 1 if detected else 0
        max_consecutive = max(max_consecutive, consecutive)
        correlations.append(normalized)
        leakage_values.append(leakage_db)
        window_metrics.append(
            {
                "normalizedEchoCorrelation": round(normalized, 6),
                "echoLeakageDb": round(leakage_db, 3),
                "observedDbfs": round(_dbfs(y_rms), 3),
                "echoCandidate": detected,
            }
        )

    return {
        "valid": bool(window_metrics),
        "reason": "" if window_metrics else "reference_below_threshold",
        "estimatedEchoDelayMs": round(delay_samples * 1000 / sample_rate, 3),
        "normalizedEchoCorrelation": round(max(correlations, default=0.0), 6),
        "echoLeakageDb": round(max(leakage_values, default=-180.0), 3),
        "robotNoiseFloorDbfs": round(noise_floor_dbfs, 3),
        "echoDetected": max_consecutive >= consecutive_windows_required,
        "consecutiveEchoWindows": max_consecutive,
        "windowCount": len(window_metrics),
        "thresholds": {
            "correlation": correlation_threshold,
            "noiseMarginDb": noise_margin_db,
            "consecutiveWindows": consecutive_windows_required,
        },
        "windows": window_metrics,
    }


def analyze_delayed_self_echo(
    signal: np.ndarray,
    *,
    sample_rate: int = 16_000,
    min_delay_ms: int = 80,
    max_delay_ms: int = 1_000,
    correlation_threshold: float = 0.25,
    consecutive_windows_required: int = 2,
) -> dict[str, Any]:
    """Detect a delayed copy already present in the operator microphone.

    This is intentionally reported as suspected acoustic feedback, not proof:
    the bridge has no Windows pre-acoustic microphone reference.  It is useful
    for the co-located PTT failure where Reachy's speaker is picked up again by
    the still-open computer microphone and returned to Reachy within one second.
    """

    samples = np.asarray(signal, dtype=np.float32).reshape(-1)
    minimum_size = 2 * sample_rate
    if samples.size < minimum_size:
        return {
            "valid": False,
            "reason": "insufficient_audio",
            "estimatedFeedbackDelayMs": 0.0,
            "normalizedSelfCorrelation": 0.0,
            "operatorLoopbackSuspected": False,
            "consecutiveFeedbackWindows": 0,
            "windowCount": 0,
        }
    samples = samples - float(np.mean(samples))
    min_lag = max(1, int(min_delay_ms * sample_rate / 1000))
    max_lag = min(int(max_delay_ms * sample_rate / 1000), samples.size // 2)
    fft_size = 1 << int((samples.size * 2 - 1).bit_length())
    spectrum = np.fft.rfft(samples, fft_size)
    autocorrelation = np.fft.irfft(spectrum * np.conj(spectrum), fft_size)
    energy_prefix = np.concatenate(
        (np.zeros(1, dtype=np.float64), np.cumsum(np.square(samples), dtype=np.float64))
    )
    correlations = np.zeros(max_lag - min_lag + 1, dtype=np.float64)
    for index, lag in enumerate(range(min_lag, max_lag + 1)):
        left_energy = energy_prefix[samples.size - lag]
        right_energy = energy_prefix[samples.size] - energy_prefix[lag]
        denominator = math.sqrt(max(left_energy * right_energy, 1e-18))
        correlations[index] = abs(float(autocorrelation[lag])) / denominator
    best_index = int(np.argmax(correlations))
    delay_samples = min_lag + best_index
    best_correlation = float(correlations[best_index])

    window_size = sample_rate
    consecutive = 0
    max_consecutive = 0
    window_count = 0
    for start in range(0, samples.size - delay_samples - window_size + 1, window_size):
        earlier = samples[start : start + window_size]
        later = samples[start + delay_samples : start + delay_samples + window_size]
        if _dbfs(np.sqrt(np.mean(np.square(earlier)))) < -45.0:
            continue
        denominator = float(np.linalg.norm(earlier) * np.linalg.norm(later))
        normalized = abs(float(np.dot(earlier, later)) / denominator) if denominator else 0.0
        window_count += 1
        if normalized >= correlation_threshold:
            consecutive += 1
            max_consecutive = max(max_consecutive, consecutive)
        else:
            consecutive = 0
    suspected = (
        best_correlation >= correlation_threshold
        and max_consecutive >= consecutive_windows_required
    )
    return {
        "valid": True,
        "estimatedFeedbackDelayMs": round(delay_samples * 1000.0 / sample_rate, 3),
        "normalizedSelfCorrelation": round(best_correlation, 6),
        "operatorLoopbackSuspected": suspected,
        "consecutiveFeedbackWindows": max_consecutive,
        "windowCount": window_count,
    }
