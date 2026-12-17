"""Smoke test: the package installs and imports cleanly."""

import f1pit


def test_package_imports_and_exposes_main():
    assert callable(f1pit.main)
