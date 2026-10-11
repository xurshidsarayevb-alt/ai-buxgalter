"""Create a fresh local development environment; never overwrite existing secrets."""

import secrets
from pathlib import Path

root = Path(__file__).resolve().parents[1]
target = root / ".env"
if target.exists():
    raise SystemExit(
        ".env already exists. Preserve it; see README for Phase 1 upgrade steps."
    )
admin, owner, app, jwt = (secrets.token_urlsafe(36) for _ in range(4))
content = (root / ".env.example").read_text()
for name, value in [
    ("GENERATE_ADMIN_PASSWORD", admin),
    ("GENERATE_OWNER_PASSWORD", owner),
    ("GENERATE_APP_PASSWORD", app),
    ("GENERATE_JWT_KEY", jwt),
    ("GENERATE_BFF_SESSION_KEY", secrets.token_hex(32)),
]:
    content = content.replace(name, value)
with target.open("x") as output:
    output.write(content)
target.chmod(0o600)
print("Local .env created with independent generated secrets. No secrets printed.")
