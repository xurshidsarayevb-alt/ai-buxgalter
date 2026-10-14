"""Run the complete gate in an isolated Docker Compose project; Python 3.10+."""

import argparse
import json
import os
import shutil
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir", type=Path, default=ROOT / "artifacts/verification"
    )
    output = parser.parse_args().output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    project = "ai-buxgalter-verify-" + uuid4().hex[:12]
    report = {
        "started_at": datetime.now(timezone.utc).isoformat(),
        "project": project,
        "status": "running",
    }

    def save():
        (output / "launcher.json").write_text(
            json.dumps(report, indent=2) + "\n", encoding="utf-8"
        )

    save()
    # Clear only the known generated results, so a failed build cannot reuse an old pass.
    for name in ("verification.json", "junit.xml", "coverage.xml", "smoke.json", "load.json", "backup.json"):
        (output / name).unlink(missing_ok=True)
    docker = shutil.which("docker")
    if not docker:
        report.update(
            status="blocked",
            reason="Docker Compose v2 is required; no integration tests ran",
        )
        save()
        print(report["reason"])
        return 2
    compose = [
        docker,
        "compose",
        "--project-name",
        project,
        "--file",
        str(ROOT / "infra/compose.test.yaml"),
    ]
    env = dict(os.environ, VERIFY_OUTPUT_DIR=str(output), COMPOSE_MENU="false")
    result = 1
    try:
        subprocess.run([docker, "compose", "version"], check=True, timeout=20)
        with (output / "compose.log").open("w", encoding="utf-8") as log:
            process = subprocess.Popen(
                [
                    *compose,
                    "up",
                    "--build",
                    "--abort-on-container-exit",
                    "--exit-code-from",
                    "tests",
                    "--no-color",
                ],
                cwd=ROOT,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            try:
                for line in process.stdout:
                    print(line, end="", flush=True)
                    log.write(line)
                result = process.wait()
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=20)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(timeout=10)
        gate = json.loads((output / "verification.json").read_text(encoding="utf-8"))
        # Compose may return zero after interruption. Only a finished backend gate can pass.
        if result == 0 and gate.get("status") == "passed":
            report["status"] = "passed"
        else:
            result = result or 1
            report.update(
                status="failed", reason="The complete backend gate did not pass"
            )
    except KeyboardInterrupt:
        report.update(status="interrupted", reason="Verification interrupted")
        result = 130
    except (OSError, ValueError, subprocess.SubprocessError):
        report.update(
            status="failed",
            reason="Docker verification did not complete; inspect compose.log",
        )
        result = 1
    finally:
        with (output / "cleanup.log").open("w", encoding="utf-8") as log:
            try:
                cleanup = subprocess.run(
                    [*compose, "down", "--volumes", "--remove-orphans"],
                    cwd=ROOT,
                    env=env,
                    stdout=log,
                    stderr=subprocess.STDOUT,
                    timeout=60,
                    check=False,
                )
                report["cleanup"] = "passed" if cleanup.returncode == 0 else "failed"
            except (OSError, subprocess.SubprocessError):
                report["cleanup"] = "failed"
        if report["cleanup"] != "passed":
            report.update(
                status="failed",
                reason="Test-container cleanup failed; inspect cleanup.log",
            )
            result = result or 1
        report["finished_at"] = datetime.now(timezone.utc).isoformat()
        save()
    print("Verification: " + report["status"])
    print("Reports: " + str(output))
    return result


if __name__ == "__main__":
    raise SystemExit(main())
