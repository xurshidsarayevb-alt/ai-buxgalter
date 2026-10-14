import json
import subprocess

import pytest

from scripts import verify_backend
from scripts.smoke_http import SmokeError
from scripts.test_environment import REQUIRED_VARIABLES
from tests.unit.test_integration_gate import isolated_environment


def test_runner_missing_services_stops_before_any_command(tmp_path, monkeypatch):
    for name in REQUIRED_VARIABLES:
        monkeypatch.delenv(name, raising=False)

    def forbidden(*args, **kwargs):
        pytest.fail("A command ran before test-target validation")

    monkeypatch.setattr(verify_backend.subprocess, "run", forbidden)
    (tmp_path / "smoke.json").write_text('{"status":"passed"}')
    assert verify_backend.main(["--output-dir", str(tmp_path)]) == 2
    result = json.loads((tmp_path / "verification.json").read_text())
    assert result["status"] == "blocked" and result["steps"] == []
    assert not (tmp_path / "smoke.json").exists()


@pytest.mark.parametrize("failure", ["skipped", "zero_tests", "http_failure"])
def test_runner_requires_tests_and_live_http_to_finish(tmp_path, monkeypatch, failure):
    for name, value in isolated_environment().items():
        monkeypatch.setenv(name, value)
    smoke_called = False

    def stage_command(command, **kwargs):
        # Simulate earlier stages only to test whether the runner incorrectly emits a pass.
        if "pytest" in command:
            (tmp_path / "load.json").write_text('{"requests":24,"successes":24}')
            (tmp_path / "backup.json").write_text('{"status":"restored_and_verified"}')
            tests, skipped = (
                (0 if failure == "zero_tests" else 1),
                (1 if failure == "skipped" else 0),
            )
            (tmp_path / "junit.xml").write_text(
                f'<testsuites><testsuite tests="{tests}" skipped="{skipped}" '
                'failures="0" errors="0"/></testsuites>'
            )
        return subprocess.CompletedProcess(command, 0)

    def broken_http():
        nonlocal smoke_called
        smoke_called = True
        raise SmokeError("Sale retry mismatch")

    monkeypatch.setattr(verify_backend.subprocess, "run", stage_command)
    monkeypatch.setattr(verify_backend, "run_smoke", broken_http)
    assert verify_backend.main(["--output-dir", str(tmp_path)]) == 1
    result = json.loads((tmp_path / "verification.json").read_text())
    assert result["status"] == "failed" and not (tmp_path / "smoke.json").exists()
    assert smoke_called == (failure == "http_failure")
    if smoke_called:
        assert result["steps"][-1] == {"name": "live-http", "status": "failed"}
        assert result["reason"] == "Sale retry mismatch"
