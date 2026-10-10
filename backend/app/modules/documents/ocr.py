"""Conservative OCR extraction. Document text is data, never an instruction."""

import asyncio
import csv
import io
import os
import re
import tempfile
import warnings
from datetime import date
from decimal import Decimal, InvalidOperation, localcontext
from pathlib import Path
from typing import Protocol

from PIL import Image, ImageOps, UnidentifiedImageError

from app.core.errors import AppError
from app.modules.documents.storage import MAX_STORED

MAX_PIXELS = 12_000_000
MAX_TSV = 2 * 1024 * 1024


def normalize_image(data, content_type):
    """Decode and re-encode only a bounded, single-frame raster; strip all metadata."""
    formats = {"PNG": "image/png", "JPEG": "image/jpeg", "WEBP": "image/webp"}
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(data)) as original:
                if original.format not in formats or formats[original.format] != content_type:
                    raise AppError("UNSUPPORTED_IMAGE", "PNG, JPEG yoki WEBP rasm yuklang", 415)
                if (
                    getattr(original, "n_frames", 1) != 1
                    or original.width * original.height > MAX_PIXELS
                ):
                    raise AppError("IMAGE_TOO_LARGE", "Bitta rasm, ko‘pi bilan 12 megapiksel", 413)
                if original.width < 10 or original.height < 10:
                    raise AppError("INVALID_IMAGE", "Rasm o‘lchami juda kichik", 422)
                original.load()
                oriented = ImageOps.exif_transpose(original).convert("RGBA")
                canvas = Image.new("RGB", oriented.size, "white")
                canvas.paste(oriented, mask=oriented.getchannel("A"))
                output = io.BytesIO()
                canvas.save(output, format="PNG")
                clean = output.getvalue()
                if len(clean) > MAX_STORED:
                    raise AppError("IMAGE_TOO_LARGE", "Rasmni kichraytirib qayta yuklang", 413)
                return clean
    except (
        UnidentifiedImageError,
        OSError,
        ValueError,
        Image.DecompressionBombError,
        Image.DecompressionBombWarning,
    ):
        raise AppError("INVALID_IMAGE", "Rasm tekshiruvdan o‘tmadi", 422) from None


def decimal_money(text):
    text = re.sub(r"[\s\u00a0]", "", text)
    if len(text) > 32 or not re.fullmatch(r"[0-9][0-9.,]*", text):
        return None
    # Explicit decimal and grouped-thousand forms only; no exponents or rounding.
    if re.fullmatch(r"\d+(?:[.,]\d{1,2})?", text):
        value = text.replace(",", ".")
    elif re.fullmatch(r"[1-9]\d{0,2}(?:,\d{3})+(?:\.\d{1,2})?", text):
        value = text.replace(",", "")
    elif re.fullmatch(r"[1-9]\d{0,2}(?:\.\d{3})+(?:,\d{1,2})?", text):
        value = text.replace(".", "").replace(",", ".")
    else:
        return None
    parsed = Decimal(value)
    return (
        format(parsed.quantize(Decimal("0.01")), "f")
        if parsed <= Decimal("9999999999999999.99")
        else None
    )


def score(value):
    try:
        result = Decimal(str(value)) / 100
        if not result.is_finite():
            return "0.000"
        return str(max(Decimal(0), min(result, Decimal(1))).quantize(Decimal("0.001")))
    except InvalidOperation:
        return "0.000"


def read_tsv(tsv):
    grouped = {}
    reader = csv.DictReader(io.StringIO(tsv), delimiter="\t", quoting=csv.QUOTE_NONE)
    for row in reader:
        if row.get("level") != "5" or not (row.get("text") or "").strip():
            continue
        key = tuple(row.get(k, "") for k in ("page_num", "block_num", "par_num", "line_num"))
        line = grouped.setdefault(key, [])
        line.append((row["text"][:200], Decimal(score(row.get("conf", "0")))))
        if len(grouped) > 500 or sum(len(words) for words in grouped.values()) > 5000:
            raise AppError("OCR_TOO_COMPLEX", "Hujjat juda uzun; alohida qismlarga ajrating", 422)
    return [
        dict(text=" ".join(w[0] for w in words)[:1000], confidence=str(min(w[1] for w in words)))
        for words in grouped.values()
    ]


def field(value=None, confidence="0.000", source_line=None):
    return dict(
        value=value,
        confidence=confidence if value is not None else "0.000",
        source_line=source_line,
    )


def extract(lines):
    fields = {
        name: field() for name in ("seller", "date", "document_number", "total_amount", "tax")
    }
    candidates = {name: [] for name in fields}
    items, notices = [], []
    currency = r"(?:\s*(?:UZS|so['‘’ʻʼ]?m|сум|сўм))?"
    for index, line in enumerate(lines):
        text, confidence = line["text"], line["confidence"]
        if index == 0:
            candidates["seller"].append(
                field(text[:160], str(min(Decimal(confidence), Decimal("0.700"))), index)
            )
        for name, prefix in (
            ("total_amount", r"(?:GRAND\s+TOTAL|TOTAL|JAMI|ИТОГО|ВСЕГО)"),
            ("tax", r"(?:TAX|VAT|QQS|SOLIQ|НДС)"),
        ):
            match = re.fullmatch(
                prefix + r"\s*[:=\-]?\s*(?:\d{1,2}%\s*:?\s*)?([\d\s.,]+)" + currency,
                text,
                flags=re.I,
            )
            if match and (value := decimal_money(match[1])) is not None:
                candidates[name].append(field(value, confidence, index))
        match = re.search(
            r"\b(20\d{2})-(\d{2})-(\d{2})\b|\b(\d{2})[./](\d{2})[./](20\d{2})\b", text
        )
        if match:
            try:
                value = (
                    date(*map(int, match.group(1, 2, 3)))
                    if match[1]
                    else date(*map(int, match.group(6, 5, 4)))
                )
                candidates["date"].append(field(value.isoformat(), confidence, index))
            except ValueError:
                notices.append("INVALID_DATE")
        match = re.fullmatch(
            r"(?:CHEK|CHECK|INVOICE|HUJJAT|НАКЛАДНАЯ|ЧЕК)\s*(?:NO\.?|№|#|:)?\s*([\w/\-]{1,80})",
            text,
            flags=re.I,
        )
        if match:
            candidates["document_number"].append(field(match[1], confidence, index))
        match = re.fullmatch(
            r"(.{1,160}?)\s+(\d+(?:[.,]\d{1,6})?)\s*[xх×*]\s*([\d\s.,]+?)\s*=\s*([\d\s.,]+)"
            + currency,
            text,
            flags=re.I,
        )
        if match:
            price, total = decimal_money(match[3]), decimal_money(match[4])
            quantity = Decimal(match[2].replace(",", "."))
            if price and total and 0 < quantity <= Decimal("999999999999.999999"):
                with localcontext() as ctx:
                    ctx.prec = 60
                    consistent = (quantity * Decimal(price)).quantize(Decimal("0.01")) == Decimal(
                        total
                    )
                if not consistent:
                    notices.append("ITEM_ARITHMETIC_MISMATCH")
                items.append(
                    dict(
                        name=field(match[1], confidence, index),
                        quantity=field(str(quantity), confidence, index),
                        price=field(price, confidence, index),
                        amount=field(total, confidence, index),
                        arithmetic_matches=consistent,
                    )
                )
    for name, values in candidates.items():
        if values and len({v["value"] for v in values}) == 1:
            fields[name] = min(values, key=lambda v: Decimal(v["confidence"]))
        elif values:
            notices.append("AMBIGUOUS_" + name.upper())
    if not fields["total_amount"]["value"]:
        notices.append("TOTAL_NOT_RELIABLY_FOUND")
    return dict(
        fields=fields,
        items=items,
        lines=lines,
        requires_human_review=True,
        notices=sorted(set(notices)),
        confidence_kind="WORD_SCORE_NOT_PROBABILITY",
    )


class OCRProvider(Protocol):
    async def recognize(self, image_bytes: bytes) -> dict: ...


class TesseractProvider:
    def __init__(self, languages="uzb+rus+eng"):
        self.languages = languages

    async def recognize(self, image_bytes):
        with tempfile.TemporaryDirectory(prefix="buxgalter-ocr-") as folder:
            path = Path(folder) / "input.png"
            await asyncio.to_thread(path.write_bytes, image_bytes)
            process = None
            try:
                process = await asyncio.create_subprocess_exec(
                    "tesseract",
                    str(path),
                    "stdout",
                    "-l",
                    self.languages,
                    "--psm",
                    "6",
                    "tsv",
                    stdin=asyncio.subprocess.DEVNULL,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL,
                    env={"PATH": os.defpath, "LANG": "C.UTF-8", "OMP_THREAD_LIMIT": "1"},
                )
                async with asyncio.timeout(25):
                    output = bytearray()
                    while chunk := await process.stdout.read(65536):
                        output.extend(chunk)
                        if len(output) > MAX_TSV:
                            raise AppError("OCR_TOO_COMPLEX", "Hujjat juda uzun", 422)
                    if await process.wait() != 0:
                        raise AppError("OCR_UNAVAILABLE", "OCR xizmati ishlamadi", 503)
                return extract(read_tsv(output.decode("utf-8", errors="replace")))
            except TimeoutError:
                raise AppError("OCR_TIMEOUT", "Rasmni o‘qish vaqti tugadi", 503) from None
            except OSError:
                raise AppError("OCR_UNAVAILABLE", "OCR xizmati mavjud emas", 503) from None
            finally:
                if process and process.returncode is None:
                    process.kill()
                    await process.wait()
