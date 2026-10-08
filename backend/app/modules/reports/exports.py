"""Bounded, formula-safe XLSX and Unicode PDF exports of authorized report data."""

from io import BytesIO
from pathlib import Path
from xml.sax.saxutils import escape

from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import LongTable, Paragraph, SimpleDocTemplate, Spacer, TableStyle

from app.core.errors import AppError

LABELS = {
    "sales": "Savdo hisoboti",
    "expenses": "Xarajatlar",
    "profit-loss": "Foyda va zarar",
    "cashflow": "Pul oqimi",
    "debts": "Qarzdorlik",
    "inventory": "Ombor qoldig‘i",
    "product-sales": "Mahsulot savdosi",
    "product-profitability": "Mahsulot foydaliligi",
    "revenue": "Savdo daromadi",
    "cogs": "Sotilgan tovar tannarxi",
    "gross_profit": "Yalpi foyda",
    "operating_result": "Operatsion natija",
    "inventory_adjustment_result": "Ombor tuzatishi natijasi",
    "amount": "Summa",
    "receivable": "Debitor",
    "payable": "Kreditor",
    "sale_count": "Savdolar soni",
    "expense_count": "Xarajatlar soni",
    "period": "Davr",
    "category": "Toifa",
    "opening": "Davr boshidagi qoldiq",
    "closing": "Davr oxiridagi qoldiq",
    "opening_entries": "Boshlang‘ich kiritish",
    "inflow": "Kirim",
    "outflow": "Chiqim",
    "transfer_in": "Ichki kirim",
    "transfer_out": "Ichki chiqim",
    "account": "Hisob",
    "type": "Turi",
    "party": "Kontragent",
    "due_date": "To‘lov muddati",
    "remaining": "Qolgan qarz",
    "age_bucket": "Qarz yoshi",
    "product": "Mahsulot",
    "sku": "Artikul",
    "unit": "Birlik",
    "quantity": "Miqdor",
    "low_stock": "Kam qoldiq",
    "minimum_stock": "Minimal qoldiq",
    "inventory_value": "Ombor qiymati",
    "margin_percent": "Marja, %",
    "metric": "Ko‘rsatkich",
    "id": "ID",
    "paid_at_sale": "Savdoda to‘langan",
    "credit_at_sale": "Savdoda nasiya",
    "overdue_receivable": "Muddati o‘tgan debitor",
    "overdue_payable": "Muddati o‘tgan kreditor",
    "debt_count": "Ochiq qarzlar",
    "product_count": "Mahsulotlar soni",
    "low_stock_count": "Kam qoldiqli mahsulotlar",
    "net_operating_cash": "Sof operatsion pul",
}


VALUE_LABELS = {
    "AS_OF_DATE_TO": "Davr oxiridagi qoldiq",
    "PERIOD": "Tanlangan davr harakatlari",
    "NO_DUE_DATE": "Muddat belgilanmagan",
    "NOT_DUE": "Muddati kelmagan",
    "1_30": "1–30 kun",
    "31_60": "31–60 kun",
    "61_90": "61–90 kun",
    "OVER_90": "90 kundan ortiq",
    "RECEIVABLE": "Debitor",
    "PAYABLE": "Kreditor",
    "CASH": "Naqd pul",
    "BANK": "Bank",
    "CARD": "Karta",
    "OTHER": "Boshqa",
}


def display_cell(key, value):
    if key == "metric":
        return title(value)
    if key in {"type", "age_bucket", "bucket"}:
        return VALUE_LABELS.get(value, value)
    return value


def title(value):
    return LABELS.get(value, value)


def text_value(value):
    if value is None:
        return ""
    if isinstance(value, bool):
        return "Ha" if value else "Yo‘q"
    # Remove XML-illegal controls; untrusted names are never formulas or PDF markup.
    return "".join(c for c in str(value) if ord(c) >= 32 or c in "\n\t")


def metadata(data):
    return [
        ("Hisobot", title(data["report"])),
        ("Kompaniya", data["company"]),
        ("Davr", data["date_from"] + " — " + data["date_to"]),
        ("Valyuta", data["currency"]),
        ("Vaqt zonasi", data["timezone"]),
        ("Filial", data["branch_id"] or "Vakolatdagi filiallar"),
        ("Hisoblash", VALUE_LABELS[data["basis"]]),
        ("Yaratilgan", data["generated_at"]),
        ("Aniqlik", "Pul va miqdorlar aniq decimal matn sifatida saqlanadi."),
    ]


def xlsx_bytes(data):
    book = Workbook()
    info = book.active
    info.title = "Hisobot"

    def append(sheet, values, *, heading=False):
        sheet.append([text_value(v) for v in values])
        for cell in sheet[sheet.max_row]:
            cell.data_type = "s"
            if heading:
                cell.font = Font(color="FFFFFF", bold=True)
                cell.fill = PatternFill("solid", fgColor="153F3A")

    for key, value in metadata(data):
        append(info, [key, value])
    append(info, ["Ko‘rsatkich", "Qiymat"], heading=True)
    for key, value in data["summary"].items():
        append(info, [title(key), value])
    info.column_dimensions["A"].width = 35
    info.column_dimensions["B"].width = 65
    rows = book.create_sheet("Tafsilotlar")
    columns = list(data["rows"][0]) if data["rows"] else ["Natija"]
    append(rows, [title(c) for c in columns], heading=True)
    for row in data["rows"]:
        append(rows, [display_cell(c, row.get(c)) for c in columns])
    rows.freeze_panes = "A2"
    rows.auto_filter.ref = rows.dimensions
    for cell in rows[1]:
        rows.column_dimensions[cell.column_letter].width = 24
    if "aging" in data:
        aging = book.create_sheet("Qarz yoshi")
        append(aging, ["Turi", "Davr", "Summa", "Soni"], heading=True)
        for row in data["aging"]:
            append(aging, [display_cell(k, row[k]) for k in ("type", "bucket", "amount", "count")])
    stream = BytesIO()
    book.save(stream)
    return stream.getvalue()


def pdf_bytes(data):
    font = Path("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    if not font.is_file():
        raise AppError("PDF_FONT_UNAVAILABLE", "PDF shrifti serverga o‘rnatilmagan", 503)
    if "ReportUnicode" not in pdfmetrics.getRegisteredFontNames():
        pdfmetrics.registerFont(TTFont("ReportUnicode", str(font)))
    style = ParagraphStyle("body", fontName="ReportUnicode", fontSize=7, leading=10, wordWrap="CJK")
    heading = ParagraphStyle("title", parent=style, fontSize=16, leading=22, spaceAfter=12)

    def paragraph(value, sty=style):
        return Paragraph(escape(text_value(value)).replace("\n", "<br/>"), sty)

    story = [paragraph(title(data["report"]), heading)]
    for key, value in metadata(data):
        story.append(paragraph(key + ": " + text_value(value)))
    story.append(Spacer(1, 12))
    for key, value in data["summary"].items():
        story.append(paragraph(title(key) + ": " + text_value(value)))
    story.append(Spacer(1, 12))
    # UUIDs are in XLSX/JSON; omit them from the printed table for legibility.
    columns = [k for k in data["rows"][0] if k != "id"] if data["rows"] else []
    if columns:
        grid = [[paragraph(title(k)) for k in columns]]
        for row in data["rows"]:
            grid.append([paragraph(display_cell(k, row.get(k))) for k in columns])
        table = LongTable(
            grid,
            colWidths=[(landscape(A4)[0] - 56) / len(columns)] * len(columns),
            repeatRows=1,
            hAlign="LEFT",
        )
        table.setStyle(
            TableStyle(
                [
                    ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#DCECE7")),
                    (
                        "ROWBACKGROUNDS",
                        (0, 1),
                        (-1, -1),
                        [colors.white, colors.HexColor("#F3F6F5")],
                    ),
                    ("VALIGN", (0, 0), (-1, -1), "TOP"),
                    ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
                    ("TOPPADDING", (0, 0), (-1, -1), 6),
                ]
            )
        )
        story.append(table)
    else:
        story.append(paragraph("Tanlangan davrda yozuvlar yo‘q."))
    if "aging" in data:
        story.extend([Spacer(1, 12), paragraph("Qarz yoshi", heading)])
        for r in data["aging"]:
            label = display_cell("type", r["type"]) + " / " + display_cell("bucket", r["bucket"])
            story.append(paragraph(f"{label}: {r['amount']} ({r['count']})"))
    stream = BytesIO()
    doc = SimpleDocTemplate(
        stream,
        pagesize=landscape(A4),
        leftMargin=28,
        rightMargin=28,
        topMargin=28,
        bottomMargin=28,
        title=title(data["report"]),
        author="AI Buxgalter",
    )

    def footer(canvas, document):
        canvas.setFont("ReportUnicode", 7)
        canvas.drawRightString(landscape(A4)[0] - 28, 14, f"AI Buxgalter · {document.page}")

    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return stream.getvalue()
