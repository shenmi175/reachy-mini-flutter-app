from __future__ import annotations

import unittest

import numpy as np

from windows_edge_backend.echo_metrics import (
    analyze_delayed_self_echo,
    analyze_residual_echo,
)


class EchoMetricsTests(unittest.TestCase):
    def test_detects_correlated_delayed_residual_echo(self) -> None:
        sample_rate = 16_000
        rng = np.random.default_rng(7)
        reference = np.zeros(sample_rate * 6, dtype=np.float32)
        reference[sample_rate : sample_rate * 5] = (
            rng.standard_normal(sample_rate * 4).astype(np.float32) * 0.08
        )
        delay = int(sample_rate * 0.12)
        observed = np.zeros_like(reference)
        observed[delay:] = reference[:-delay] * 0.45

        report = analyze_residual_echo(
            reference,
            observed,
            noise_floor_seconds=0.5,
        )

        self.assertTrue(report["valid"])
        self.assertTrue(report["echoDetected"])
        self.assertAlmostEqual(report["estimatedEchoDelayMs"], 120.0, delta=2.0)
        self.assertGreaterEqual(report["normalizedEchoCorrelation"], 0.9)

    def test_uncorrelated_noise_does_not_report_echo(self) -> None:
        sample_rate = 16_000
        reference_rng = np.random.default_rng(11)
        observed_rng = np.random.default_rng(19)
        reference = reference_rng.standard_normal(sample_rate * 5).astype(np.float32) * 0.08
        observed = observed_rng.standard_normal(sample_rate * 5).astype(np.float32) * 0.003

        report = analyze_residual_echo(reference, observed)

        self.assertTrue(report["valid"])
        self.assertFalse(report["echoDetected"])
        self.assertLess(report["normalizedEchoCorrelation"], 0.1)

    def test_detects_delayed_copy_inside_operator_microphone(self) -> None:
        sample_rate = 16_000
        rng = np.random.default_rng(31)
        source = rng.standard_normal(sample_rate * 6).astype(np.float32) * 0.05
        delay = int(sample_rate * 0.32)
        microphone = source.copy()
        microphone[delay:] += source[:-delay] * 0.8

        report = analyze_delayed_self_echo(microphone)

        self.assertTrue(report["valid"])
        self.assertTrue(report["operatorLoopbackSuspected"])
        self.assertAlmostEqual(report["estimatedFeedbackDelayMs"], 320.0, delta=2.0)
        self.assertGreaterEqual(report["normalizedSelfCorrelation"], 0.25)

    def test_plain_operator_noise_does_not_report_loopback(self) -> None:
        rng = np.random.default_rng(37)
        microphone = rng.standard_normal(16_000 * 4).astype(np.float32) * 0.05

        report = analyze_delayed_self_echo(microphone)

        self.assertTrue(report["valid"])
        self.assertFalse(report["operatorLoopbackSuspected"])


if __name__ == "__main__":
    unittest.main()
