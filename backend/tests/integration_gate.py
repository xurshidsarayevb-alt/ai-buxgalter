"""Opt-in release gate: missing services, skipped tests and empty selection fail."""

import os

import pytest

from scripts.test_environment import TestEnvironmentError, validate_test_environment


def pytest_addoption(parser):
    parser.getgroup("integration").addoption(
        "--require-integration",
        action="store_true",
        help="Require isolated services and execution of all selected integration tests",
    )


def pytest_configure(config):
    required = config.getoption("--require-integration")
    try:
        validate_test_environment(os.environ, required=required)
    except TestEnvironmentError as exc:
        raise pytest.UsageError(str(exc)) from None
    if required:
        if config.option.collectonly:
            raise pytest.UsageError("--require-integration requires execution, not --collect-only")
        config.pluginmanager.register(IntegrationGate(), "required-integration-gate")


class IntegrationGate:
    def __init__(self):
        self.selected = set()
        self.passed = set()
        self.incomplete = False

    def pytest_collection_finish(self, session):
        self.selected = {
            item.nodeid for item in session.items if item.get_closest_marker("integration")
        }
        if not self.selected:
            raise pytest.UsageError("--require-integration selected no integration tests")

    def pytest_collectreport(self, report):
        if report.skipped:
            self.incomplete = True

    def pytest_runtest_logreport(self, report):
        if report.skipped or hasattr(report, "wasxfail"):
            self.incomplete = True
        if report.when == "call" and report.passed and not hasattr(report, "wasxfail"):
            self.passed.add(report.nodeid)

    def pytest_sessionfinish(self, session, exitstatus):
        if exitstatus == 0 and (self.incomplete or not self.selected.issubset(self.passed)):
            session.exitstatus = pytest.ExitCode.TESTS_FAILED
            reporter = session.config.pluginmanager.get_plugin("terminalreporter")
            if reporter:
                reporter.write_sep(
                    "=", "Required integration gate failed: skipped or incomplete tests"
                )
