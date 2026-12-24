"""E6, H2, G4: xuất PDF báo giá, hợp đồng, biên bản nghiệm thu, biên nhận thanh toán (reportlab, font Be Vietnam Pro - OFL).

Gateway gom dữ liệu (đã kiểm quyền) rồi gửi sang đây; ở đây chỉ trình bày, không tính tiền mới:
mọi số tiền đã do estimator tính từ trước và gateway lưu snapshot.
"""

from __future__ import annotations

import io
import logging
import urllib.request
from datetime import date, datetime, timedelta, timezone
from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import BaseModel
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_RIGHT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import Image, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

log = logging.getLogger(__name__)
FONT_DIR = Path(__file__).resolve().parents[2] / "assets" / "fonts"
# Nhãn đơn vị con của dự án trên giấy tờ (model: room). Đổi từ ngữ ở đây, khớp apps/mobile/lib/src/core/i18n/labels.dart.
AREA_LABEL = "Khu vực"
SURFACE = {"floor": "Sàn", "wall": "Tường", "ceiling": "Trần"}
TIER = {"min": "thấp", "median": "trung bình", "max": "cao"}
MILESTONE = {
    "upcoming": "Chưa tới mốc",
    "due": "Đến hạn",
    "overdue": "Quá hạn",
    "waived": "Miễn (trừ phát sinh giảm)",
    "client_paid": "Khách báo đã trả",
    "confirmed": "Đã nhận",
}
PUNCH = {"open": "Chưa sửa", "fixed": "Thợ báo đã sửa", "closed": "Đạt"}


# ----------------------------------------------------------------------------- dữ liệu vào
class Party(BaseModel):
    name: str
    phone: str | None = None
    email: str | None = None
    representative: str | None = None
    address: str | None = None
    tax_code: str | None = None
    logo_url: str | None = None


class ProjectInfo(BaseModel):
    name: str
    address: str


class Money3(BaseModel):
    min: int
    median: int
    max: int


class LineMaterial(BaseModel):
    """C1: sản phẩm đã chọn cho hạng mục (in tên + nguồn giá, không in đơn giá nhập)."""

    name: str
    brand: str | None = None
    spec: str | None = None
    size_label: str | None = None
    source: str
    custom: bool = False
    verified: bool = True


class QuoteLine(BaseModel):
    room: str
    surface: str
    work: str
    norm_code: str
    norm_name: str
    label: str | None = None
    quantity: str
    unit: str
    materials: list[LineMaterial] = []


class PlanItem(BaseModel):
    name: str
    percent: float


class Terms(BaseModel):
    payment_plan: list[PlanItem]
    warranty_months: int
    valid_days: int
    exclusions: str = ""
    notes: str = ""
    # Như Proposal của app cũ: tên báo giá, lời giới thiệu gửi khách, thời gian thi công dự kiến (YYYY-MM-DD).
    title: str = ""
    intro: str = ""
    start_date: str = ""
    end_date: str = ""


class OnBehalf(BaseModel):
    """F1 [3]: ngày khách đồng ý, độc lập với ngày ghi nhận trên hệ thống."""

    confirmed_on: date


class QuoteInfo(BaseModel):
    version: int
    status: str
    price_tier: Literal["min", "median", "max"]
    amount_vnd: int
    totals: dict[str, Money3]
    lines: list[QuoteLine]
    terms: Terms
    warnings: list[str] = []
    sent_at: str | None = None
    valid_until: str | None = None
    approved_at: str | None = None
    on_behalf: OnBehalf | None = None
    snapshot_hash: str | None = None


class QuoteDoc(BaseModel):
    project: ProjectInfo
    contractor: Party
    client: Party
    quote: QuoteInfo


class MilestoneRow(BaseModel):
    on_behalf: OnBehalf | None = None
    seq: int
    name: str
    percent: float | None = None
    amount_vnd: int
    status: str
    due_at: str | None = None


class ChangeOrderRow(BaseModel):
    on_behalf: OnBehalf | None = None
    seq: int
    reason: str
    delta_vnd: int


class ContractInfo(BaseModel):
    signed_at: str
    amount_vnd: int
    change_orders_vnd: int | None = None
    total_vnd: int | None = None


class ContractDoc(QuoteDoc):
    contract: ContractInfo
    milestones: list[MilestoneRow]
    change_orders: list[ChangeOrderRow] = []


class PunchRow(BaseModel):
    seq: int
    note: str
    location: str | None = None
    status: str
    fix_note: str | None = None


class AcceptanceDoc(BaseModel):
    handover_on_behalf: OnBehalf | None = None
    project: ProjectInfo
    contractor: Party
    client: Party
    status: str
    progress_pct: str | None = None
    handed_over_at: str | None = None
    warranty_until: str | None = None
    contract_total_vnd: int | None = None
    punch_items: list[PunchRow]


class ReceiptTx(BaseModel):
    """G4 [6], [2]: tiền mặt có thể kèm địa điểm, dữ liệu cũ thiếu hình thức là chuyển khoản."""

    method: Literal["transfer", "cash"] = "transfer"
    transaction_at: str
    gateway: str
    provider: str
    provider_tx_id: str
    reference_code: str | None = None
    content: str
    location_text: str | None = None
    amount_vnd: int


class ReceiptDoc(BaseModel):
    """G4: biên nhận thanh toán. Số tiền đã do estimator đối soát (/payments/reconcile), ở đây chỉ in."""

    code: str
    description: str
    requested_vnd: int
    received_vnd: int
    remaining_vnd: int = 0
    over_vnd: int = 0
    over_status: str | None = None
    over_note: str | None = None
    paid_at: str | None = None
    issued_at: str
    payee_name: str
    bank_name: str
    account_no: str
    contractor: Party | None = None
    transactions: list[ReceiptTx]
    fingerprint: str


# ----------------------------------------------------------------------------- trình bày
@lru_cache
def _fonts() -> str:
    pdfmetrics.registerFont(TTFont("BVP", FONT_DIR / "BeVietnamPro-Regular.ttf"))
    pdfmetrics.registerFont(TTFont("BVP-B", FONT_DIR / "BeVietnamPro-Bold.ttf"))
    pdfmetrics.registerFont(TTFont("BVP-I", FONT_DIR / "BeVietnamPro-Italic.ttf"))
    pdfmetrics.registerFontFamily("BVP", normal="BVP", bold="BVP-B", italic="BVP-I", boldItalic="BVP-B")
    return "BVP"


def _styles():
    f = _fonts()
    return {
        "title": ParagraphStyle("t", fontName="BVP-B", fontSize=15, leading=19, alignment=TA_CENTER, spaceAfter=4),
        "sub": ParagraphStyle("s", fontName=f, fontSize=9, leading=12, alignment=TA_CENTER, textColor=colors.grey),
        "h": ParagraphStyle("h", fontName="BVP-B", fontSize=11, leading=15, spaceBefore=8, spaceAfter=3),
        "p": ParagraphStyle("p", fontName=f, fontSize=9.5, leading=13),
        "small": ParagraphStyle("sm", fontName="BVP-I", fontSize=8, leading=10.5, textColor=colors.HexColor("#555555")),
        "cell": ParagraphStyle("c", fontName=f, fontSize=8.5, leading=11),
        "cellr": ParagraphStyle("cr", fontName=f, fontSize=8.5, leading=11, alignment=TA_RIGHT),
        "cellb": ParagraphStyle("cb", fontName="BVP-B", fontSize=8.5, leading=11),
        "sign": ParagraphStyle("sg", fontName="BVP-B", fontSize=10, leading=14, alignment=TA_CENTER),
    }


def vnd(v: int | None) -> str:
    return "–" if v is None else f"{v:,}".replace(",", ".") + " đ"


def day(iso: str | None) -> str:
    if not iso:
        return "–"
    return datetime.fromisoformat(iso).strftime("%d/%m/%Y")


VN_TZ = timezone(timedelta(hours=7))


def moment(iso: str | None) -> str:
    """ISO (UTC) → giờ Việt Nam dd/mm/yyyy HH:MM:SS."""
    if not iso:
        return "–"
    return datetime.fromisoformat(iso).astimezone(VN_TZ).strftime("%d/%m/%Y %H:%M:%S")


_DIGITS = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]
_GROUPS = ["", "nghìn", "triệu", "tỷ", "nghìn tỷ", "triệu tỷ"]


def _read3(n: int, full: bool) -> str:
    """Đọc 1 nhóm 3 chữ số. full: đã có nhóm lớn hơn phía trước → đọc đủ "không trăm", "linh"."""
    h, t, u = n // 100, n // 10 % 10, n % 10
    out: list[str] = []
    if full or h:
        out += [_DIGITS[h], "trăm"]
    if t == 0:
        if u and out:
            out.append("linh")
        if u:
            out.append(_DIGITS[u])
    elif t == 1:
        out.append("mười")
        if u:
            out.append("lăm" if u == 5 else _DIGITS[u])
    else:
        out += [_DIGITS[t], "mươi"]
        if u:
            out.append({1: "mốt", 5: "lăm"}.get(u, _DIGITS[u]))
    return " ".join(out)


def vnd_words(v: int) -> str:
    """Số tiền bằng chữ, vd. 1.500.000 → "Một triệu năm trăm nghìn đồng"."""
    if v < 0:
        return "Âm " + vnd_words(-v)[0].lower() + vnd_words(-v)[1:]
    if v == 0:
        return "Không đồng"
    groups: list[int] = []
    while v:
        groups.append(v % 1000)
        v //= 1000
    if len(groups) > len(_GROUPS):
        raise ValueError("Số tiền quá lớn")
    words: list[str] = []
    for i in range(len(groups) - 1, -1, -1):
        g = groups[i]
        if g == 0:
            continue
        words.append(_read3(g, full=bool(words)))
        if _GROUPS[i]:
            words.append(_GROUPS[i])
    text = " ".join(words) + " đồng"
    return text[0].upper() + text[1:]


def _esc(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _table(rows: list[list], widths: list[float], header: bool = True) -> Table:
    t = Table(rows, colWidths=widths, repeatRows=1 if header else 0)
    style = [
        ("GRID", (0, 0), (-1, -1), 0.4, colors.HexColor("#BBBBBB")),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LEFTPADDING", (0, 0), (-1, -1), 4),
        ("RIGHTPADDING", (0, 0), (-1, -1), 4),
    ]
    if header:
        style.append(("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#E8EEF9")))
    t.setStyle(TableStyle(style))
    return t


def _logo(url: str | None) -> list:
    """Logo thợ (Cloudinary, URL ký ngắn hạn). Không tải được thì bỏ logo, ghi log, PDF vẫn xuất."""
    if not url:
        return []
    try:
        with urllib.request.urlopen(url, timeout=10) as r:  # gateway đưa URL https ký
            data = r.read(5 * 1024 * 1024)
        img = Image(io.BytesIO(data))
        ratio = img.imageWidth / img.imageHeight
        img.drawHeight = 14 * mm
        img.drawWidth = min(14 * mm * ratio, 60 * mm)
        img.hAlign = "LEFT"
        return [img, Spacer(1, 2 * mm)]
    except Exception as e:  # noqa: BLE001  (mạng/định dạng ảnh: không chặn việc xuất hợp đồng)
        log.warning("Bỏ logo trong PDF: %s", e)
        return []


def _parties(st, doc: QuoteDoc | AcceptanceDoc) -> list:
    def who(label: str, p: Party) -> Paragraph:
        extra = " · ".join(x for x in (p.phone, p.email) if x)
        return Paragraph(f"<b>{label}:</b> {_esc(p.name)}" + (f" ({_esc(extra)})" if extra else ""), st["p"])

    c = doc.contractor
    detail = " · ".join(
        x for x in (
            f"Đại diện: {_esc(c.representative)}" if c.representative else None,
            f"MST: {_esc(c.tax_code)}" if c.tax_code else None,
            f"Địa chỉ: {_esc(c.address)}" if c.address else None,
        ) if x
    )
    return [
        who("Bên nhận thi công (thợ)", c),
        *([Paragraph(detail, st["small"])] if detail else []),
        who("Chủ nhà (khách)", doc.client),
        Paragraph(f"<b>Công trình:</b> {_esc(doc.project.name)}, {_esc(doc.project.address)}", st["p"]),
    ]


def _material(m: LineMaterial) -> str:
    """'Vật liệu: Gạch ceramic 60x60 (NPG, 600x600 mm) – nguồn giá: Công bố giá …, tr. 66'."""
    extra = ", ".join(_esc(x) for x in (m.brand, m.size_label or m.spec) if x)
    flag = "" if m.verified or m.custom else " (giá chưa kiểm chứng)"
    return (f"Vật liệu: {_esc(m.name)}" + (f" ({extra})" if extra else "")
            + f" – nguồn giá: {_esc(m.source)}{flag}")


def _lines_table(st, lines: list[QuoteLine]) -> Table:
    rows = [[Paragraph(h, st["cellb"]) for h in ("#", AREA_LABEL, "Hạng mục", "Mã định mức", "Khối lượng")]]
    for i, ln in enumerate(lines, start=1):
        rows.append([
            Paragraph(str(i), st["cell"]),
            Paragraph(_esc(ln.room), st["cell"]),
            Paragraph(f"{SURFACE.get(ln.surface, ln.surface)}: {_esc(ln.label or ln.norm_name)}"
                      + "".join(f"<br/><font size=7>{_material(m)}</font>" for m in ln.materials), st["cell"]),
            Paragraph(ln.norm_code, st["cell"]),
            Paragraph(f"{ln.quantity} {ln.unit}", st["cellr"]),
        ])
    return _table(rows, [8 * mm, 32 * mm, 80 * mm, 25 * mm, 25 * mm])


def _totals_table(st, q: QuoteInfo) -> Table:
    tier = q.price_tier
    rows = [
        [Paragraph("Trước thuế", st["cell"]), Paragraph(vnd(q.totals["pre_tax"].model_dump()[tier]), st["cellr"])],
        [Paragraph("VAT", st["cell"]), Paragraph(vnd(q.totals["vat"].model_dump()[tier]), st["cellr"])],
        [Paragraph(f"<b>Tổng cộng (mức giá {TIER[tier]})</b>", st["cell"]),
         Paragraph(f"<b>{vnd(q.amount_vnd)}</b>", st["cellr"])],
    ]
    t = _table(rows, [120 * mm, 50 * mm], header=False)
    return t


def _schedule(t: Terms) -> str | None:
    """'Thi công dự kiến: 05/01/2027 – 20/01/2027' (ngày ISO → dd/mm/yyyy)."""
    def vn(d: str) -> str:
        y, m, dd = d[:10].split("-")
        return f"{dd}/{m}/{y}"
    if t.start_date and t.end_date:
        return f"Thi công dự kiến: {vn(t.start_date)} – {vn(t.end_date)}"
    if t.start_date:
        return f"Dự kiến khởi công: {vn(t.start_date)}"
    return None


def _terms(st, t: Terms) -> list:
    out = [Paragraph("Thanh toán theo đợt: " + "; ".join(f"{_esc(p.name)} {p.percent:g}%" for p in t.payment_plan),
                     st["p"]),
           Paragraph(f"Bảo hành: {t.warranty_months} tháng kể từ ngày bàn giao.", st["p"])]
    if sched := _schedule(t):
        out.append(Paragraph(sched, st["p"]))
    if t.exclusions:
        out.append(Paragraph(f"Không bao gồm: {_esc(t.exclusions)}", st["p"]))
    if t.notes:
        out.append(Paragraph(f"Ghi chú: {_esc(t.notes)}", st["p"]))
    return out


def _warnings(st, warnings: list[str]) -> list:
    if not warnings:
        return []
    return [Paragraph("Lưu ý về nguồn giá và định mức", st["h"])] + [
        Paragraph(f"• {_esc(w)}", st["small"]) for w in warnings
    ]


def _signatures(st, left: str, right: str) -> Table:
    t = Table([[Paragraph(left, st["sign"]), Paragraph(right, st["sign"])],
               [Paragraph("(ký, ghi rõ họ tên)", st["small"]), Paragraph("(ký, ghi rõ họ tên)", st["small"])]],
              colWidths=[85 * mm, 85 * mm], rowHeights=[8 * mm, 25 * mm])
    t.setStyle(TableStyle([("ALIGN", (0, 0), (-1, -1), "CENTER"), ("VALIGN", (0, 1), (-1, 1), "TOP")]))
    return t


def _build(story: list, title: str) -> bytes:
    buf = io.BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm,
                            bottomMargin=16 * mm, title=title, author="Handoff")

    def footer(canvas, d):
        canvas.saveState()
        canvas.setFont("BVP", 7.5)
        canvas.setFillColor(colors.grey)
        canvas.drawString(18 * mm, 9 * mm, f"Handoff · {title}")
        canvas.drawRightString(A4[0] - 18 * mm, 9 * mm, f"Trang {d.page}")
        canvas.restoreState()

    doc.build(story, onFirstPage=footer, onLaterPages=footer)
    return buf.getvalue()


def _confirmation(value: OnBehalf | None) -> str:
    """F1 [3]: chỉ in nhãn ở mục do thợ xác nhận thay."""
    return f" (thợ xác nhận thay, khách đồng ý ngày {value.confirmed_on:%d/%m/%Y})" if value else ""


def render_quote(d: QuoteDoc) -> bytes:
    """F1 [3]: ngày duyệt hệ thống và ngày đồng ý ngoài ứng dụng."""
    st = _styles()
    q = d.quote
    story = [
        *_logo(d.contractor.logo_url),
        Paragraph(f"BÁO GIÁ THI CÔNG HOÀN THIỆN (phiên bản {q.version})", st["title"]),
        *([Paragraph(_esc(q.terms.title), st["sub"])] if q.terms.title else []),
        Paragraph(f"Ngày gửi: {day(q.sent_at)} · Hiệu lực đến: {day(q.valid_until)}", st["sub"]),
        Spacer(1, 4 * mm), *_parties(st, d),
        *([Paragraph(_esc(q.terms.intro), st["p"])] if q.terms.intro else []),
        Paragraph("Hạng mục", st["h"]), _lines_table(st, q.lines),
        Spacer(1, 3 * mm), _totals_table(st, q),
        Paragraph("Điều khoản", st["h"]), *_terms(st, q.terms),
    ]
    if q.snapshot_hash:
        approval = "Ghi nhận duyệt" if q.on_behalf else "Khách đã duyệt"
        story.append(Paragraph(f"{approval} ngày {day(q.approved_at)}{_confirmation(q.on_behalf)}. "
                               f"Mã khoá nội dung: {q.snapshot_hash}",
                               st["small"]))
    story += _warnings(st, q.warnings)
    return _build(story, f"Báo giá v{q.version} – {d.project.name}")


def render_contract(d: ContractDoc) -> bytes:
    """F1 [3]: ghi riêng nguồn xác nhận báo giá, phát sinh và từng đợt."""
    st = _styles()
    q, c = d.quote, d.contract
    story = [
        *_logo(d.contractor.logo_url),
        Paragraph("HỢP ĐỒNG THI CÔNG HOÀN THIỆN", st["title"]),
        Paragraph(f"Ký ngày {day(c.signed_at)} trên cơ sở báo giá phiên bản {q.version} đã được chủ nhà duyệt"
                  f"{_confirmation(q.on_behalf)}",
                  st["sub"]),
        Spacer(1, 4 * mm), *_parties(st, d),
        Paragraph("Điều 1. Phạm vi công việc", st["h"]), _lines_table(st, q.lines),
        Paragraph("Điều 2. Giá trị hợp đồng", st["h"]),
        Paragraph(f"Giá trị ký kết (đã gồm VAT): <b>{vnd(c.amount_vnd)}</b>.", st["p"]),
    ]
    if c.change_orders_vnd or any(x.on_behalf for x in d.change_orders):
        story.append(Paragraph(
            f"Phát sinh đã duyệt: {vnd(c.change_orders_vnd)}. Giá trị hiện tại: <b>{vnd(c.total_vnd)}</b>.", st["p"]))
        rows = [[Paragraph(h, st["cellb"]) for h in ("#", "Lý do phát sinh", "Chênh lệch")]]
        rows += [[Paragraph(str(x.seq), st["cell"]), Paragraph(_esc(x.reason) + _confirmation(x.on_behalf), st["cell"]),
                  Paragraph(vnd(x.delta_vnd), st["cellr"])] for x in d.change_orders]
        story.append(_table(rows, [10 * mm, 120 * mm, 40 * mm]))
    story += [Paragraph("Điều 3. Tiến độ thanh toán", st["h"])]
    rows = [[Paragraph(h, st["cellb"]) for h in ("Đợt", "Nội dung", "Tỉ lệ", "Số tiền", "Trạng thái")]]
    for m in d.milestones:
        rows.append([Paragraph(str(m.seq), st["cell"]), Paragraph(_esc(m.name) + _confirmation(m.on_behalf), st["cell"]),
                     Paragraph("" if m.percent is None else f"{m.percent:g}%", st["cellr"]),
                     Paragraph(vnd(m.amount_vnd), st["cellr"]),
                     Paragraph(MILESTONE.get(m.status, m.status), st["cell"])])
    story += [_table(rows, [12 * mm, 70 * mm, 18 * mm, 38 * mm, 32 * mm]),
              Paragraph("Điều 4. Bảo hành và điều khoản khác", st["h"]), *_terms(st, q.terms)]
    if q.snapshot_hash:
        story.append(Paragraph(f"Mã khoá nội dung báo giá đã duyệt: {q.snapshot_hash}", st["small"]))
    story += _warnings(st, q.warnings)
    story += [Spacer(1, 8 * mm), _signatures(st, "BÊN NHẬN THI CÔNG", "CHỦ NHÀ")]
    return _build(story, f"Hợp đồng – {d.project.name}")


def render_acceptance(d: AcceptanceDoc) -> bytes:
    """F1 [3]: phân biệt ngày bàn giao và ngày khách đồng ý."""
    st = _styles()
    story = [
        *_logo(d.contractor.logo_url),
        Paragraph("BIÊN BẢN NGHIỆM THU, BÀN GIAO", st["title"]),
        Paragraph(f"Ngày bàn giao: {day(d.handed_over_at)}{_confirmation(d.handover_on_behalf)}"
                  f" · Bảo hành đến: {day(d.warranty_until)}", st["sub"]),
        Spacer(1, 4 * mm), *_parties(st, d),
        Paragraph(f"Khối lượng hoàn thành: {d.progress_pct or '–'}%. "
                  f"Giá trị hợp đồng hiện tại: {vnd(d.contract_total_vnd)}.", st["p"]),
        Paragraph("Các lỗi đã ghi khi nghiệm thu", st["h"]),
    ]
    if d.punch_items:
        rows = [[Paragraph(h, st["cellb"]) for h in ("#", "Lỗi", "Vị trí", "Xử lý", "Kết quả")]]
        rows += [[Paragraph(str(p.seq), st["cell"]), Paragraph(_esc(p.note), st["cell"]),
                  Paragraph(_esc(p.location or ""), st["cell"]), Paragraph(_esc(p.fix_note or ""), st["cell"]),
                  Paragraph(PUNCH.get(p.status, p.status), st["cell"])] for p in d.punch_items]
        story.append(_table(rows, [10 * mm, 60 * mm, 30 * mm, 45 * mm, 25 * mm]))
    else:
        story.append(Paragraph("Không có lỗi nào được ghi.", st["p"]))
    if d.status not in ("warranty", "closed"):
        story.append(Paragraph("Bản nháp: chủ nhà chưa xác nhận nhận bàn giao trên ứng dụng.", st["small"]))
    story += [Spacer(1, 10 * mm), _signatures(st, "BÊN NHẬN THI CÔNG", "CHỦ NHÀ")]
    return _build(story, f"Biên bản nghiệm thu – {d.project.name}")


def render_receipt(d: ReceiptDoc) -> bytes:
    """G4 [6], [2]: in địa điểm nếu nhận tiền mặt, mã giao dịch nếu chuyển khoản."""
    st = _styles()
    c = d.contractor
    has_cash = any(tx.method == "cash" for tx in d.transactions)
    has_transfer = any(tx.method == "transfer" for tx in d.transactions)
    story = [
        *_logo(c.logo_url if c else None),
        Paragraph("BIÊN NHẬN THANH TOÁN" if has_cash else "BIÊN NHẬN THANH TOÁN CHUYỂN KHOẢN", st["title"]),
        Paragraph(f"Số: {_esc(d.code)} · Lập lúc {moment(d.issued_at)}", st["sub"]),
        Spacer(1, 4 * mm),
    ]
    if c:
        extra = " · ".join(x for x in (c.phone, c.email, f"MST: {c.tax_code}" if c.tax_code else None) if x)
        story.append(Paragraph(f"<b>Bên nhận tiền:</b> {_esc(c.name)}" + (f" ({_esc(extra)})" if extra else ""), st["p"]))
    if has_transfer:
        account = f"{_esc(d.bank_name)} · {_esc(d.account_no)} · {_esc(d.payee_name)}"
        story.append(Paragraph(f"<b>Tài khoản nhận:</b> {account}", st["p"]))
    elif not c:
        story.append(Paragraph(f"<b>Bên nhận tiền:</b> {_esc(d.payee_name)}", st["p"]))
    story += [
        Paragraph(f"<b>Nội dung thanh toán:</b> {_esc(d.description)}", st["p"]),
        Paragraph(f"<b>Thời điểm nhận đủ tiền:</b> {moment(d.paid_at)}", st["p"]),
        Paragraph("Chi tiết thanh toán" if has_cash else "Giao dịch ngân hàng", st["h"]),
    ]
    headers = ("Thời gian (giờ VN)", "Hình thức", "Ngân hàng", "Mã giao dịch", "Nội dung", "Số tiền")
    rows = [[Paragraph(h, st["cellb"]) for h in headers]]
    for t in d.transactions:
        cash = t.method == "cash"
        content = _esc(t.content)
        if cash and t.location_text:
            content += f"<br/>Tại: {_esc(t.location_text)}"
        ref = "–"
        if not cash:
            ref = (
                f"{_esc(t.reference_code or '–')}<br/>"
                f"<font size=7 color='#777777'>{_esc(t.provider)} #{_esc(t.provider_tx_id)}</font>"
            )
        rows.append([
            Paragraph(moment(t.transaction_at), st["cell"]),
            Paragraph("Tiền mặt" if cash else "Chuyển khoản", st["cell"]),
            Paragraph("–" if cash else _esc(t.gateway), st["cell"]),
            Paragraph(ref, st["cell"]),
            Paragraph(content, st["cell"]),
            Paragraph(vnd(t.amount_vnd), st["cellr"]),
        ])
    story.append(_table(rows, [23 * mm, 25 * mm, 24 * mm, 30 * mm, 35 * mm, 33 * mm]))
    # Chênh lệch: Thiếu (đỏ) / Dư (cam) / Đủ (xanh). Số do estimator đối soát, ở đây chỉ in.
    if d.remaining_vnd:
        diff_vnd, diff, color = d.remaining_vnd, "Thiếu", "#B91C1C"
    elif d.over_vnd:
        diff_vnd, diff, color = d.over_vnd, "Dư", "#B45309"
    else:
        diff_vnd, diff, color = 0, "Đủ", "#15803D"

    def money(v: int) -> str:
        return f"{v:,}".replace(",", ".") + " VNĐ"

    n = len(d.transactions)
    requested = "Cần thanh toán" if has_cash else "Cần chuyển"
    count = "giao dịch" if has_cash else "lần chuyển"
    summary = [
        [Paragraph(f"Số tiền {requested.lower()}", st["cell"]), Paragraph(money(d.requested_vnd), st["cellr"])],
        [Paragraph(f"Số tiền thực nhận ({n} {count})", st["cell"]), Paragraph(f"<b>{money(d.received_vnd)}</b>", st["cellr"])],
        [Paragraph("Số tiền chênh lệch", st["cell"]), Paragraph(money(diff_vnd), st["cellr"])],
        [Paragraph("<b>Chênh lệch</b>", st["cell"]), Paragraph(f"<b><font color='{color}'>{diff}</font></b>", st["cellr"])],
    ]
    t = _table(summary, [110 * mm, 60 * mm], header=False)
    story += [Spacer(1, 3 * mm), t,
              Paragraph(f"{requested} bằng chữ: <i>{vnd_words(d.requested_vnd)}</i>.", st["p"]),
              Paragraph(f"Thực nhận bằng chữ: <i>{vnd_words(d.received_vnd)}</i>.", st["p"])]
    if d.over_vnd and d.over_note:
        story.append(Paragraph(f"Ghi chú tiền thừa: {_esc(d.over_note)}", st["p"]))
    source = (
        "Thợ đã xác nhận khoản thu tiền mặt. Biên nhận này"
        if has_cash else "Biên nhận lập tự động từ dữ liệu ngân hàng báo về (qua SePay),"
    )
    story += [
        Spacer(1, 4 * mm),
        Paragraph(f"{source} không thay thế hoá đơn GTGT. "
                  f"Mã kiểm tra nội dung (SHA-256): {_esc(d.fingerprint)}", st["small"]),
    ]
    return _build(story, f"Biên nhận {d.code}")
