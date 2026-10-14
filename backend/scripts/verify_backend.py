"""The complete backend gate, executed inside the disposable test container."""

import argparse
import json
import os
import subprocess
import sys
import time
import tomllib
import xml.etree.ElementTree as ET
from datetime import UTC, datetime
from pathlib import Path

from sqlalchemy.engine import make_url

from scripts.smoke_http import SmokeError, run_smoke
from scripts.test_environment import TestEnvironmentError, validate_test_environment

BACKEND = Path(__file__).resolve().parents[1]


def write_json(path, value):
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def junit_totals(path):
    suites = ET.parse(path).getroot()
    suites = [suites] if suites.tag == "testsuite" else list(suites.iter("testsuite"))
    return {
        key: sum(int(suite.attrib.get(key, 0)) for suite in suites)
        for key in ("tests", "failures", "errors", "skipped")
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir", type=Path, default=BACKEND.parent / "artifacts/verification"
    )
    args = parser.parse_args(argv)
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    report = {
        "version": tomllib.loads((BACKEND / "pyproject.toml").read_text())["project"]["version"],
        "started_at": datetime.now(UTC).isoformat(),
        "status": "running",
        "steps": [],
    }
    report_path = output / "verification.json"
    write_json(report_path, report)
    # A failed attempt must not leave successful results from an earlier run beside it.
    for name in ("junit.xml", "coverage.xml", "smoke.json", "load.json", "backup.json"):
        (output / name).unlink(missing_ok=True)

    def run(name, command, *, env=None):
        print(f"[{name}]", flush=True)
        stage = {"name": name, "status": "running"}
        report["steps"].append(stage)
        write_json(report_path, report)
        with (output / (name + ".log")).open("w", encoding="utf-8") as log:
            process = subprocess.run(
                command,
                cwd=BACKEND,
                env=env,
                stdout=log,
                stderr=subprocess.STDOUT,
                timeout=600,
                text=True,
            )
        stage.update(
            status="passed" if process.returncode == 0 else "failed", exit_code=process.returncode
        )
        write_json(report_path, report)
        if process.returncode:
            raise RuntimeError(name + " failed; inspect its log")

    try:
        targets = validate_test_environment(os.environ, required=True)
        bootstrap_env = dict(
            os.environ,
            ADMIN_DATABASE_URL=targets.admin_url,
            DB_OWNER_PASSWORD=make_url(targets.owner_url).password,
            DB_APP_PASSWORD=make_url(targets.app_url).password,
        )
        run("lock", ["uv", "lock", "--check", "--offline"])
        run(
            "lint", [sys.executable, "-m", "ruff", "check", "app", "tests", "migrations", "scripts"]
        )
        run(
            "format",
            [
                sys.executable,
                "-m",
                "ruff",
                "format",
                "--check",
                "app",
                "tests",
                "migrations",
                "scripts",
            ],
        )
        run("bootstrap", [sys.executable, "-m", "scripts.bootstrap_db"], env=bootstrap_env)
        run(
            "pytest",
            [
                sys.executable,
                "-m",
                "pytest",
                "--require-integration",
                "-q",
                "--tb=short",
                "--cov=app",
                "--cov-report=term-missing",
                "--cov-report=xml:" + str(output / "coverage.xml"),
                "--junitxml=" + str(output / "junit.xml"),
            ],
            env=dict(
                os.environ,
                LOAD_REPORT_PATH=str(output / "load.json"),
                BACKUP_REPORT_PATH=str(output / "backup.json"),
            ),
        )
        report["pytest"] = junit_totals(output / "junit.xml")
        report["bounded_load"] = json.loads((output / "load.json").read_text())
        report["backup_restore"] = json.loads((output / "backup.json").read_text())
        if report["pytest"]["tests"] == 0 or any(
            report["pytest"][key] for key in ("failures", "errors", "skipped")
        ):
            raise RuntimeError("The test report contains missing, failed or skipped tests")
        print("[live-http]", flush=True)
        report["steps"].append({"name": "live-http", "status": "running"})
        write_json(report_path, report)
        smoke = run_smoke()
        write_json(output / "smoke.json", smoke)
        report["steps"][-1]["status"] = "passed"
        report["status"] = "passed"
        result = 0
    except TestEnvironmentError as error:
        report.update(status="blocked", reason=str(error))
        result = 2
    except KeyboardInterrupt:
        report.update(status="interrupted", reason="Verification was interrupted")
        result = 130
    except SmokeError as error:
        report.update(status="failed", reason=str(error))
        result = 1
    except Exception as error:
        # Exception details may contain dependency URLs. Keep the durable summary credential-free.
        report.update(
            status="failed",
            reason=f"{type(error).__name__}: verification did not complete; inspect stage logs",
        )
        result = 1
    for stage in report["steps"]:
        if stage["status"] == "running":
            stage["status"] = report["status"]
    report["duration_seconds"] = round(time.monotonic() - started, 2)
    report["finished_at"] = datetime.now(UTC).isoformat()
    write_json(report_path, report)
    print("Verification: " + report["status"], flush=True)
    # Evidence stays inspectable through the Actions logs when artifact download is unavailable.
    print("VERIFICATION_JSON=" + json.dumps(report), flush=True)
    if (output / "smoke.json").is_file():
        print(
            "SMOKE_JSON=" + json.dumps(json.loads((output / "smoke.json").read_text())), flush=True
        )
    if (output / "coverage.xml").is_file():
        coverage = ET.parse(output / "coverage.xml").getroot().attrib
        print("COVERAGE_JSON=" + json.dumps(coverage), flush=True)
    if report["status"] != "passed" and (output / "pytest.log").is_file():
        print((output / "pytest.log").read_text()[-20000:], flush=True)
    return result


if __name__ == "__main__":
    raise SystemExit(main())
