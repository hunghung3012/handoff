"""J1: admin nạp công bố giá vật liệu (PDF) qua API. Xem trước (dry run, rollback) rồi mới ghi.

Quy tắc lấy giá, giá tạm, nhóm vật liệu C1: data/catalog/catalog.json (như lệnh catalog_import.run prices).
Mỗi lần nạp tạo / ghi đè bảng giá `<region>-<period>`; tài liệu mới id `<region>-<period>-<n>`.
"""

from __future__ import annotations

import base64
import binascii
import hashlib
import tempfile
from dataclasses import asdict
from datetime import date
from pathlib import Path

from pydantic import BaseModel, Field

from .catalog_import.prices import PriceDoc, pdf_rows, write_documents, write_price_table
from .catalog_import.tt38 import TABLE_IDS

MAX_PDF_BYTES = 30 * 1024 * 1024


class ImportError_(ValueError):
    """Dữ liệu nạp không hợp lệ (PDF hỏng, không đọc được dòng giá…). API trả 422."""


class PdfDoc(BaseModel):
    title: str = Field(min_length=1, max_length=300)
    pdf_b64: str = Field(min_length=1)
    url: str | None = Field(default=None, max_length=500)


class PriceImportRequest(BaseModel):
    region: str = Field(pattern=r"^[a-z0-9-]{2,40}$")
    period: str = Field(pattern=r"^\d{4}Q[1-4]$", description="vd. 2026Q4")
    as_of: date
    issuer: str = Field(min_length=1, max_length=200)
    doc_no: str | None = Field(default=None, max_length=100)
    issued_on: date | None = None
    documents: list[PdfDoc] = Field(min_length=1, max_length=10)
    apply: bool = False


def _decode(d: PdfDoc, i: int) -> bytes:
    try:
        data = base64.b64decode(d.pdf_b64, validate=True)
    except binascii.Error as e:
        raise ImportError_(f"Tài liệu {i + 1}: base64 hỏng") from e
    if len(data) > MAX_PDF_BYTES:
        raise ImportError_(f"Tài liệu {i + 1}: quá 30 MB")
    if not data.startswith(b"%PDF"):
        raise ImportError_(f"Tài liệu {i + 1}: không phải PDF")
    return data


def parse_docs(req: PriceImportRequest, parse=pdf_rows) -> list[PriceDoc]:
    base = f"{req.region}-{req.period.lower()}"
    docs = []
    for i, d in enumerate(req.documents):
        data = _decode(d, i)
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "doc.pdf"
            p.write_bytes(data)
            try:
                rows = list(parse(p))
            except Exception as e:  # pdfplumber ném nhiều loại lỗi với PDF hỏng
                raise ImportError_(f"Tài liệu {i + 1}: không đọc được PDF ({type(e).__name__})") from e
        if not any(r["price"] is not None for r in rows):
            raise ImportError_(f"Tài liệu {i + 1} ({d.title}): không đọc được dòng giá nào. PDF có phải bảng công bố giá?")
        docs.append(PriceDoc(
            id=f"{base}-{i + 1}", title=d.title, issuer=req.issuer, rows=rows, doc_no=req.doc_no,
            issued_on=req.issued_on.isoformat() if req.issued_on else None, url=d.url,
            file_sha256=hashlib.sha256(data).hexdigest(), note="Nạp qua màn quản trị", region=req.region,
        ))
    return docs


class _Rollback(Exception):
    pass


def run_import(conn, schema: str, cfg: dict, req: PriceImportRequest, parse=pdf_rows, rebuild_materials=None) -> dict:
    """C2 [1.3]: J1 ghi từng kỳ riêng, không thay bảng gốc TT38 bằng bảng PDF một phần."""
    docs = parse_docs(req, parse)
    table = {"id": f"{req.region}-{req.period.lower()}", "region": req.region, "period": req.period,
             "as_of": req.as_of.isoformat(), "note": f"{req.issuer} {req.doc_no or ''}".strip()}
    ids = {d.id for d in docs}
    out: dict = {}
    try:
        with conn.transaction(), conn.cursor() as cur:
            from .catalog_import.run import prepare_price_import

            if prepare_price_import(cur, schema, cfg):
                if table["id"] in TABLE_IDS.values():
                    raise ImportError_("Kỳ giá gốc TT38 đã có, hãy chọn kỳ công bố khác.")
                # Không đưa giá tạm TT12 vào kỳ mới che đơn giá TT38 đã có.
                cfg = {**cfg, "provisional_prices": []}
            written = write_documents(cur, schema, docs)
            published = {d.id: d.rows for d in docs}
            # Quy tắc của cấu hình ghi tài liệu cụ thể; nạp qua admin thì áp cho mọi tài liệu của lần nạp này.
            s = write_price_table(cur, schema, table, published, cfg, rule_documents=lambda _rule: sorted(ids))
            s.documents = written
            if req.apply and rebuild_materials:
                rebuild_materials(cur, schema, cfg)
            out = {**asdict(s), "applied": req.apply}
            if not req.apply:
                raise _Rollback
    except _Rollback:
        pass
    return out


def list_tables(conn, schema: str) -> list[dict]:
    rows = conn.execute(
        f"""SELECT t.id, t.region, t.period, t.as_of, t.note,
                   count(p.*) FILTER (WHERE p.basis = 'published'), count(p.*) FILTER (WHERE p.basis = 'provisional')
            FROM {schema}.price_tables t LEFT JOIN {schema}.prices p ON p.price_table_id = t.id
            GROUP BY t.id ORDER BY t.as_of DESC, t.id"""
    ).fetchall()
    return [{"id": r[0], "region": r[1], "period": r[2], "as_of": r[3].isoformat(), "note": r[4],
             "published": r[5], "provisional": r[6]} for r in rows]

