from datetime import timedelta
from uuid import uuid4

import jwt
import pytest
from pydantic import ValidationError

from app.core.errors import AppError
from app.core.security import access_token, decode_token, now
from app.modules.sync.pull import decode_cursor, encode_cursor
from app.modules.sync.schemas import SyncCommand, canonical_json, payload_digest


def command(**changes):
    return dict(
        client_operation_id=str(uuid4()),
        company_id=str(uuid4()),
        actor_id=str(uuid4()),
        device_id=str(uuid4()),
        schema_version=1,
        kind="SALE",
        payload={"amount": "10.00"},
        payload_hash=payload_digest({"amount": "10.00"}),
        client_created_at="2026-10-12T09:00:00Z",
        **changes,
    )


def test_canonical_wire_contract_preserves_decimal_strings():
    data = {"z": [True, None, 2], "amount": "9007199254740991.99", "name": "O‘zbekiston"}
    expected = '{"amount":"9007199254740991.99","name":"O‘zbekiston","z":[true,null,2]}'
    assert canonical_json(data) == expected.encode()
    assert payload_digest(data) == payload_digest(dict(reversed(list(data.items()))))
    assert payload_digest({"amount": "10.00"}) != payload_digest({"amount": "10"})


@pytest.mark.parametrize("value", [1.1, float("nan"), 9007199254740992, {1: "key"}])
def test_unsafe_json_numbers_and_keys_rejected(value):
    with pytest.raises(ValueError):
        canonical_json({"value": value})


def test_command_bounds_and_aware_time():
    data = command()
    assert SyncCommand.model_validate(data).schema_version == 1
    for patch in (
        {"payload": {"text": "x" * 32769}},
        {"client_created_at": "2026-10-12T09:00:00"},
        {"depends_on": [data["client_operation_id"]]},
        {"payload": {"amount": 1.2}},
    ):
        with pytest.raises(ValidationError):
            SyncCommand.model_validate({**data, **patch})


def test_cursor_roundtrip_expiry_tamper_and_token_separation(settings):
    state = dict(
        company=str(uuid4()),
        user=str(uuid4()),
        device=str(uuid4()),
        scope="scope",
        sequence=1,
        mode="SNAPSHOT",
        resource=0,
        after=None,
    )
    token = encode_cursor(settings, state)
    decoded = decode_cursor(settings, token)
    assert all(decoded[k] == v for k, v in state.items())
    with pytest.raises(AppError):
        decode_token(settings, token, "access")
    expired = jwt.encode(
        {**decoded, "exp": now() - timedelta(seconds=1)},
        settings.jwt_signing_key.get_secret_value(),
        algorithm="HS256",
    )
    for bad in (expired, token[:-12] + "AAAAAAAAAAAA", access_token(settings, uuid4(), uuid4())):
        with pytest.raises(AppError) as exc:
            decode_cursor(settings, bad)
        assert exc.value.code == "RESYNC_REQUIRED"
