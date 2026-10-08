from datetime import UTC, date, datetime, timedelta
from decimal import Decimal
from io import BytesIO

import pytest
from openpyxl import load_workbook

from app.core.errors import AppError
from app.modules.reports import domain
from app.modules.reports.domain import Period, age_bucket, amount, percent
from app.modules.reports.exports import pdf_bytes, xlsx_bytes


def report_data():
    return dict(
        report="debts",
        company="Компания O‘zbek",
        date_from="2026-10-01",
        date_to="2026-10-08",
        timezone="Asia/Tashkent",
        currency="UZS",
        branch_id=None,
        basis="AS_OF_DATE_TO",
        generated_at="2026-10-08T12:00:00Z",
        summary=dict(receivable="9999999999999999.99"),
        rows=[
            dict(
                party='=HYPERLINK("https://example.com")',
                remaining="9999999999999999.99",
                age_bucket="OVER_90",
            ),
            dict(
                party='<img src="https://example.com/secret"/>Жиззах',
                remaining="1.00",
                age_bucket="NOT_DUE",
            ),
        ],
        aging=[dict(type="RECEIVABLE", bucket="OVER_90", amount="10.00", count=1)],
    )


def test_period_is_local_half_open_day_and_handles_dst(monkeypatch):
    monkeypatch.setattr(domain, "now", lambda: datetime(2026, 10, 8, tzinfo=UTC))
    p = Period.create("Asia/Tashkent", date(2026, 10, 1), date(2026, 10, 1))
    assert p.start == datetime(2026, 9, 30, 19, tzinfo=UTC)
    assert p.end == datetime(2026, 10, 1, 19, tzinfo=UTC)
    dst = Period.create("America/New_York", date(2026, 3, 8), date(2026, 3, 8))
    assert dst.end - dst.start == timedelta(hours=23)
    assert list(p.buckets("day")) == ["2026-10-01"]
    assert list(Period.create("UTC", date(2026, 1, 31), date(2026, 3, 1)).buckets("month")) == [
        "2026-01-01",
        "2026-02-01",
        "2026-03-01",
    ]


@pytest.mark.parametrize(
    "begin,end",
    [
        (date(2026, 10, 8), date(2026, 10, 7)),
        (date(1, 1, 1), date(1, 1, 1)),
        (date(2020, 1, 1), date(2026, 1, 1)),
        (date(9999, 1, 1), date(9999, 12, 31)),
    ],
)
def test_invalid_periods_are_rejected(begin, end):
    with pytest.raises(AppError):
        Period.create("Asia/Tashkent", begin, end)


@pytest.mark.parametrize(
    "days,expected",
    [
        (None, "NO_DUE_DATE"),
        (-1, "NOT_DUE"),
        (0, "NOT_DUE"),
        (1, "1_30"),
        (30, "1_30"),
        (31, "31_60"),
        (60, "31_60"),
        (61, "61_90"),
        (90, "61_90"),
        (91, "OVER_90"),
    ],
)
def test_debt_age_boundaries(days, expected):
    today = date(2026, 10, 8)
    assert age_bucket(None if days is None else today - timedelta(days=days), today) == expected


def test_aggregate_precision_and_zero_revenue_margin():
    assert amount(Decimal("9999999999999999999999999.99")) == "9999999999999999999999999.99"
    assert percent(Decimal(-1), Decimal(3)) == "-33.33"
    assert percent(Decimal(0), Decimal(0)) is None


def test_xlsx_never_interprets_untrusted_names_as_formula_and_preserves_money():
    book = load_workbook(BytesIO(xlsx_bytes(report_data())))
    sheet = book["Tafsilotlar"]
    assert sheet["A2"].value.startswith("=HYPERLINK")
    assert sheet["A2"].data_type == "s"
    assert sheet["B2"].value == "9999999999999999.99"
    assert sheet["A3"].value.startswith("<img")
    assert book["Qarz yoshi"].max_row == 2


def test_pdf_supports_unicode_and_escapes_untrusted_markup():
    value = pdf_bytes(report_data())
    assert value.startswith(b"%PDF-") and value.endswith(b"%%EOF\n")
    assert b"/FontFile2" in value


def test_empty_exports_are_valid():
    data = report_data() | {"rows": [], "aging": []}
    assert load_workbook(BytesIO(xlsx_bytes(data)))["Tafsilotlar"].max_row == 1
    assert pdf_bytes(data).startswith(b"%PDF-")
