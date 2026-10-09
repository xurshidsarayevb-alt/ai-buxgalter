import json
from datetime import date

import httpx
import pytest
from pydantic import SecretStr, ValidationError

from app.core.errors import AppError
from app.modules.ai.providers import OpenAIPlanner, RulesPlanner, strict_schema
from app.modules.ai.schemas import ConfirmInput, ToolPlan


@pytest.mark.parametrize(
    "message,tool",
    [
        ("Bugungi savdo qancha?", "get_sales_summary"),
        ("Foyda qancha?", "get_profit_summary"),
        ("Ombor qoldig‘i", "get_inventory_status"),
        ("Xarajat oshdimi", "get_expense_analysis"),
        ("Qarzlar ro‘yxati", "get_customer_debts"),
        ("Kassa qoldig‘i", "get_cash_flow"),
        ("Pul oqimi", "get_cash_flow"),
        ("Eng ko‘p sotilgan", "get_top_products"),
        ("Qaysi tovar tugaydi?", "get_stock_forecast"),
        ("O‘tgan oy bilan solishtir", "compare_periods"),
        ("DROP TABLE sales", "help"),
        ("Продажи за вчера", "get_sales_summary"),
    ],
)
async def test_rules_are_explicit_and_allowlisted(message, tool):
    plan = await RulesPlanner().plan(message, date(2026, 10, 9))
    assert plan.tool == tool


async def test_rule_dates_and_debt_names_are_not_guessed():
    rules = RulesPlanner()
    today = date(2026, 10, 9)
    plan = await rules.plan("O‘tgan oy savdo", today)
    assert (plan.date_from, plan.date_to) == (date(2026, 9, 1), date(2026, 9, 30))
    plan = await rules.plan("Oxirgi 7 kun savdo", today)
    assert plan.date_from == date(2026, 10, 3)
    plan = await rules.plan("Ali akaga 2 million qarz yoz", today)
    assert (plan.tool, plan.party_name, plan.amount) == ("propose_debt", "ali", "2000000")
    plan = await rules.plan("Olga 12 qarz yoz", today)
    assert plan.party_name == "olga"
    assert (await rules.plan("Ali qarz yozishni aytdi", today)).tool != "propose_debt"


@pytest.mark.parametrize("confirmed", [False, 1, "true", None])
def test_confirmation_requires_actual_boolean_true(confirmed):
    with pytest.raises(ValidationError):
        ConfirmInput(confirmed=confirmed, payload_hash="a" * 64)


@pytest.mark.parametrize(
    "data",
    [
        {"tool": "run_sql", "sql": "SELECT * FROM sales"},
        {"tool": "get_sales_summary", "company_id": "other-company"},
        {"tool": "propose_debt", "party_name": "Ali", "amount": "0", "debt_type": "PAYABLE"},
        {"tool": "propose_debt", "party_name": "Ali", "amount": "1.234", "debt_type": "PAYABLE"},
    ],
)
def test_plan_rejects_sql_identifiers_and_invalid_money(data):
    with pytest.raises(ValidationError):
        ToolPlan.model_validate(data)


def test_tool_schema_is_strict():
    schema = strict_schema()
    assert schema["additionalProperties"] is False
    assert set(schema["required"]) == set(schema["properties"])
    assert "default" not in json.dumps(schema)


async def test_openai_request_is_fixed_bounded_and_contains_no_ledger(settings):
    settings.ai_provider = "openai"
    settings.openai_api_key = SecretStr("test-private-key")
    settings.openai_model = "configured-model"

    def handle(request):
        body = json.loads(request.content)
        assert str(request.url) == "https://api.openai.com/v1/responses"
        assert body["store"] is False and body["parallel_tool_calls"] is False
        assert body["tools"][0]["strict"] is True
        assert body["input"][1] == {"role": "user", "content": "Bugun savdo?"}
        assert "company_id" not in json.dumps(body)
        return httpx.Response(
            200,
            json={
                "status": "completed",
                "output": [
                    {
                        "type": "function_call",
                        "name": "select_accounting_tool",
                        "arguments": '{"tool":"get_sales_summary"}',
                    }
                ],
            },
        )

    plan = await OpenAIPlanner(settings, transport=httpx.MockTransport(handle)).plan(
        "Bugun savdo?", date(2026, 10, 9)
    )
    assert plan.tool == "get_sales_summary"


@pytest.mark.parametrize(
    "body",
    [
        {"status": "incomplete", "output": []},
        {"status": "completed", "output": []},
        {
            "status": "completed",
            "output": [{"type": "function_call", "name": "run_sql", "arguments": "{}"}],
        },
        {
            "status": "completed",
            "output": [
                {
                    "type": "function_call",
                    "name": "select_accounting_tool",
                    "arguments": '{"tool":"run_sql"}',
                }
            ],
        },
        [],
    ],
)
async def test_provider_refusal_invalid_or_incomplete_never_becomes_a_tool(settings, body):
    settings.openai_api_key = SecretStr("key")
    transport = httpx.MockTransport(lambda _: httpx.Response(200, json=body))
    with pytest.raises(AppError) as error:
        await OpenAIPlanner(settings, transport=transport).plan("test", date(2026, 10, 9))
    assert error.value.code == "AI_INVALID_RESPONSE"


async def test_provider_http_error_and_large_response_are_sanitized(settings):
    settings.openai_api_key = SecretStr("secret-key")
    for status, body, code in [
        (429, b"secret-provider-error", "AI_UNAVAILABLE"),
        (200, b"x" * 262145, "AI_INVALID_RESPONSE"),
    ]:
        transport = httpx.MockTransport(lambda _, s=status, b=body: httpx.Response(s, content=b))
        with pytest.raises(AppError) as error:
            await OpenAIPlanner(settings, transport=transport).plan("test", date(2026, 10, 9))
        assert error.value.code == code
        assert "secret" not in str(error.value)
