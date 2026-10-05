import subprocess
import sys
from pathlib import Path


def test_baseline_generates_offline_upgrade_and_downgrade_sql():
    cwd = Path(__file__).resolve().parents[2]
    upgrade = subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", "head", "--sql"],
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True,
    )
    assert "CREATE TABLE alembic_version" in upgrade.stdout
    assert "0001_foundation" in upgrade.stdout
    downgrade = subprocess.run(
        [sys.executable, "-m", "alembic", "downgrade", "0004_sales_cash:base", "--sql"],
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True,
    )
    assert "DELETE FROM alembic_version" in downgrade.stdout
