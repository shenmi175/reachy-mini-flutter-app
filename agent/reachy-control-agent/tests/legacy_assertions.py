from __future__ import annotations

import unittest

import reachy_control_agent.app as app_module


def assert_app_module_names_absent(testcase: unittest.TestCase, names: tuple[str, ...]) -> None:
    for name in names:
        with testcase.subTest(name=name):
            testcase.assertFalse(hasattr(app_module, name), f"app_module.{name} should not be exported")
