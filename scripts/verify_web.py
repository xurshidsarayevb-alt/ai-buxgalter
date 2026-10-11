"""Isolated CI-only real PostgreSQL/Redis/API/Next/Chromium verification."""

import json
import os
import secrets
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BACKEND, WEB = ROOT / "backend", ROOT / "web"
OUT = ROOT / "artifacts/web-verification"


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("Run this isolated database bootstrap in GitHub Actions only.")
    OUT.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    owner, app, jwt = (secrets.token_urlsafe(36) for _ in range(3))
    env.update(
        APP_ENV="test",
        ADMIN_DATABASE_URL="postgresql+psycopg://web_e2e_admin:isolated-web-test-only-password@127.0.0.1:5432/web_e2e_test",
        DB_OWNER_PASSWORD=owner,
        DB_APP_PASSWORD=app,
        DATABASE_URL=f"postgresql+psycopg://ai_buxgalter_app:{app}@127.0.0.1:5432/web_e2e_test",
        REDIS_URL="redis://127.0.0.1:6379/15",
        JWT_SIGNING_KEY=jwt,
        ALLOWED_HOSTS='["localhost","127.0.0.1"]',
        CORS_ORIGINS='["http://127.0.0.1:3000"]',
        AUTH_IP_LIMIT="300",
        AUTH_IDENTIFIER_LIMIT="100",
        OCR_REQUESTS_PER_MINUTE="30",
        FILE_STORAGE_PATH=str(OUT / "documents"),
        OCR_LANGUAGES="eng",
        APP_ORIGIN="http://127.0.0.1:3000",
        BACKEND_URL="http://127.0.0.1:8000",
        WEB_REDIS_URL="redis://127.0.0.1:6379/14",
        BFF_SESSION_KEY=secrets.token_hex(32),
        NEXT_TELEMETRY_DISABLED="1",
        PLAYWRIGHT_JSON_OUTPUT_FILE=str(OUT / "playwright.json"),
        CI="true",
    )
    python = str(BACKEND / ".venv/bin/python")
    subprocess.run([python, "scripts/bootstrap_db.py"], cwd=BACKEND, env=env, check=True)
    migration_env = {**env, "DATABASE_URL": f"postgresql+psycopg://ai_buxgalter_owner:{owner}@127.0.0.1:5432/web_e2e_test"}
    subprocess.run([python, "-m", "alembic", "upgrade", "head"], cwd=BACKEND, env=migration_env, check=True)
    for command in (["npm", "run", "typecheck"], ["npm", "test"], ["npm", "run", "build"]):
        subprocess.run(command, cwd=WEB, env=env, check=True)
    # Synthetic OCR fixture; no customer documents or credentials are used.
    subprocess.run([python, "-c", "from PIL import Image,ImageDraw,ImageFont; from pathlib import Path; p=Path('../web/tests/fixtures'); p.mkdir(exist_ok=True); im=Image.new('RGB',(900,420),'white'); d=ImageDraw.Draw(im); f=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',36); d.multiline_text((40,35),'SYNTHETIC STORE\\nCHECK 901\\nPaper 2 x 10.00 = 20.00\\nTOTAL 20.00',font=f,fill='black',spacing=18); im.save(p/'receipt.png')"], cwd=BACKEND, env=env, check=True)
    processes = []
    logs = []
    try:
        for name, command, cwd in (
            ("api", [python, "-m", "uvicorn", "app.main:create_app", "--factory", "--host", "127.0.0.1", "--port", "8000", "--no-access-log"], BACKEND),
            ("web", ["node", "scripts/start.mjs"], WEB),
        ):
            output = (OUT / f"{name}.log").open("w")
            logs.append(output)
            processes.append(subprocess.Popen(command, cwd=cwd, env=env, stdout=output, stderr=subprocess.STDOUT, start_new_session=True))
        ready = False
        for _ in range(60):
            try:
                with urllib.request.urlopen(env["APP_ORIGIN"] + "/api/health", timeout=2) as response:
                    ready = response.status == 200
                if ready:
                    break
            except (OSError, urllib.error.URLError):
                pass
            if any(p.poll() is not None for p in processes):
                break
            time.sleep(1)
        if not ready:
            raise RuntimeError("API/BFF readiness failed")
        result = subprocess.run(["npm", "run", "test:e2e"], cwd=WEB, env=env)
        report = json.loads((OUT / "playwright.json").read_text())
        stats = report["stats"]
        unhandled = "unhandledRejection" in (OUT / "web.log").read_text()
        summary = {"expected": stats["expected"], "unexpected": stats["unexpected"], "flaky": stats["flaky"], "skipped": stats["skipped"], "duration_ms": stats["duration"], "unhandled_server_error": unhandled}
        (OUT / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
        print("WEB_VERIFICATION_JSON=" + json.dumps(summary), flush=True)
        if result.returncode or summary["unexpected"] or summary["flaky"] or summary["skipped"] or unhandled:
            raise RuntimeError("Browser verification failed")
    finally:
        for process in reversed(processes):
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
        for process in processes:
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
        for output in logs:
            output.close()


if __name__ == "__main__":
    main()
