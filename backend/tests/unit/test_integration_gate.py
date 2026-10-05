import os
from pathlib import Path

import pytest

from scripts.test_environment import (
    REQUIRED_VARIABLES,
    TestEnvironmentError,
    validate_test_environment,
)

pytest_plugins = ("pytester",)
BACKEND = Path(__file__).resolve().parents[2]


def isolated_environment():
    return {
        "TEST_DATABASE_URL": "postgresql+psycopg://test:test-only-password@localhost/erp_test",
        "TEST_OWNER_DATABASE_URL": (
            "postgresql+psycopg://ai_buxgalter_owner:owner-test-password@localhost:5432/erp_test"
        ),
        "TEST_APP_DATABASE_URL": (
            "postgresql+psycopg://ai_buxgalter_app:app-test-password@localhost/erp_test"
        ),
        "TEST_REDIS_URL": "redis://localhost:6379/15",
    }


def test_no_services_is_optional_only_outside_required_mode():
    assert validate_test_environment({}) is None
    with pytest.raises(TestEnvironmentError, match="Missing isolated"):
        validate_test_environment({}, required=True)
    with pytest.raises(TestEnvironmentError, match="TEST_OWNER_DATABASE_URL"):
        validate_test_environment(
            {"TEST_DATABASE_URL": isolated_environment()["TEST_DATABASE_URL"]}
        )


def test_equivalent_default_ports_are_valid_and_credentials_are_not_in_repr():
    result = validate_test_environment(isolated_environment(), required=True)
    assert result is not None
    assert "password" not in repr(result) and "postgresql" not in repr(result)


@pytest.mark.parametrize("variable", REQUIRED_VARIABLES[:3])
def test_each_database_url_rejects_a_business_database(variable):
    env = isolated_environment()
    env[variable] = env[variable].replace("erp_test", "erp_live")
    with pytest.raises(TestEnvironmentError) as error:
        validate_test_environment(env)
    assert variable in str(error.value)
    assert "password" not in str(error.value) and "erp_live" not in str(error.value)


@pytest.mark.parametrize(
    ("variable", "change"),
    [
        ("TEST_APP_DATABASE_URL", lambda url: url.replace("localhost", "other-host")),
        ("TEST_OWNER_DATABASE_URL", lambda url: url.replace(":5432/", ":5433/")),
        ("TEST_DATABASE_URL", lambda url: url.replace("erp_test", "other_test")),
        ("TEST_APP_DATABASE_URL", lambda url: url + "?host=another-server"),
        ("TEST_OWNER_DATABASE_URL", lambda url: url + "?dbname=erp_live"),
        ("TEST_DATABASE_URL", lambda url: url + "?service=production"),
        ("TEST_APP_DATABASE_URL", lambda url: url.replace("ai_buxgalter_app", "test")),
        ("TEST_REDIS_URL", lambda url: url.replace("/15", "/0")),
        ("TEST_REDIS_URL", lambda url: url + "?db=0"),
        ("TEST_REDIS_URL", lambda url: url.replace(":6379", ":invalid")),
    ],
)
def test_mismatched_or_overridden_targets_are_rejected(variable, change):
    env = isolated_environment()
    env[variable] = change(env[variable])
    with pytest.raises(TestEnvironmentError):
        validate_test_environment(env)


@pytest.fixture
def gate_probe(pytester, monkeypatch):
    for name in REQUIRED_VARIABLES:
        monkeypatch.setenv(name, "")
    monkeypatch.setenv("PYTHONPATH", str(BACKEND))
    monkeypatch.setenv("PYTEST_ADDOPTS", "")
    monkeypatch.setenv("PYTEST_DISABLE_PLUGIN_AUTOLOAD", "1")
    pytester.makeini("[pytest]\nmarkers = integration: synthetic test of the gate itself\n")
    return pytester


def run_gate(probe, source, *, configure=True, extra=()):
    probe.makepyfile(source)
    if configure:
        # These child tests only exercise the pytest plugin. They never connect to a service.
        os.environ.update(isolated_environment())
    return probe.runpytest_subprocess(
        "-p", "tests.integration_gate", "--require-integration", "-q", *extra, timeout=30
    )


def test_required_gate_fails_before_collection_without_services(gate_probe):
    result = run_gate(gate_probe, "raise RuntimeError('MUST_NOT_COLLECT')", configure=False)
    assert result.ret == pytest.ExitCode.USAGE_ERROR
    result.stderr.fnmatch_lines(["*Missing isolated integration configuration*"])
    assert "MUST_NOT_COLLECT" not in result.stdout.str()


@pytest.mark.parametrize("outcome", ["pytest.skip('unavailable')", "pytest.xfail('unfinished')"])
def test_required_gate_never_reports_skipped_tests_as_success(gate_probe, outcome):
    result = run_gate(
        gate_probe,
        f"import pytest\n@pytest.mark.integration\ndef test_probe():\n    {outcome}\n",
    )
    assert result.ret == pytest.ExitCode.TESTS_FAILED
    result.stdout.fnmatch_lines(["*Required integration gate failed*"])


def test_required_gate_rejects_unit_only_selection(gate_probe):
    result = run_gate(gate_probe, "def test_unit_probe():\n    assert True\n")
    assert result.ret == pytest.ExitCode.USAGE_ERROR
    result.stderr.fnmatch_lines(["*selected no integration tests*"])


def test_required_gate_accepts_a_completed_probe(gate_probe):
    result = run_gate(
        gate_probe, "import pytest\n@pytest.mark.integration\ndef test_probe():\n    assert True\n"
    )
    assert result.ret == pytest.ExitCode.OK
    result.assert_outcomes(passed=1)


def test_required_gate_rejects_collect_only(gate_probe):
    result = run_gate(gate_probe, "def test_probe():\n    assert True\n", extra=("--collect-only",))
    assert result.ret == pytest.ExitCode.USAGE_ERROR
