import json
import os
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

from tests.integration.test_inventory import balance
from tests.integration.test_sales_cash import counts, setup
from tests.integration.test_sync import client, command, device, real_settings, sale  # noqa: F401

pytestmark = pytest.mark.integration


def test_bounded_parallel_replays_have_one_financial_effect(client):  # noqa: F811
    _, cid, h, _, warehouses, products, accounts, _ = setup(client)
    device_id = device(client, h)
    operation = command(client, h, device_id, sale(warehouses, products, accounts))

    def send(_):
        started = time.monotonic()
        response = client.post(
            "/api/v1/sync/push", headers=h, json={"device_id": device_id, "commands": [operation]}
        )
        return response, (time.monotonic() - started) * 1000

    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(send, range(24)))
    assert all(r.status_code == 200 for r, _ in results)
    receipts = [r.json()["data"]["results"][0] for r, _ in results]
    assert all(r["status"] == "APPLIED" for r in receipts)
    assert sum(not r["replayed"] for r in receipts) == 1
    assert len({r["receipt"]["operation_id"] for r in receipts}) == 1
    assert balance(client, h, warehouses[0], products[0])["quantity"] == "9.000000"
    after = counts(cid)
    assert send(25)[0].status_code == 200 and counts(cid) == after
    latencies = sorted(ms for _, ms in results)
    metrics = {
        "workers": 8,
        "requests": 24,
        "successes": 24,
        "financial_effects": 1,
        "p50_ms": round(latencies[12], 2),
        "p95_ms": round(latencies[22], 2),
        "max_ms": round(latencies[-1], 2),
    }
    if path := os.environ.get("LOAD_REPORT_PATH"):
        Path(path).write_text(json.dumps(metrics, indent=2) + "\n")
