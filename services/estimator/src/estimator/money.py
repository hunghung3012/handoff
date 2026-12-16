"""G1/F1/F3: các phép tính tiền ngoài dự toán. Decimal, ra ngoài là số nguyên đồng.

- Chia giá trị hợp đồng theo % đợt thanh toán: làm tròn từng đợt, ĐỢT CUỐI nhận phần dư
  → tổng các đợt luôn đúng bằng giá trị hợp đồng (không lệch 1 đồng).
- % hoàn thành chung = trung bình % từng hạng mục, trọng số = giá trị hạng mục.
- Giá trị hợp đồng hiện tại = giá trị ký + Σ phát sinh đã duyệt.
- G4: đối soát chuyển khoản = tổng đã nhận so với số yêu cầu (thiếu / đủ / thừa).
- Phát sinh giảm trừ vào các đợt chưa trả theo thứ tự gateway đưa (đợt sau trước), mỗi đợt không âm;
  trừ hết các đợt mà vẫn còn thì phần còn lại là tiền thợ phải hoàn cho khách.
"""

from decimal import ROUND_HALF_UP, Decimal
from typing import Literal

from pydantic import BaseModel, Field

HUNDRED = Decimal(100)


def to_vnd(x: Decimal) -> int:
    return int(x.quantize(Decimal(1), rounding=ROUND_HALF_UP))


class ScheduleRequest(BaseModel):
    total_vnd: int = Field(ge=0)
    percents: list[Decimal] = Field(min_length=1)


class ScheduleResponse(BaseModel):
    amounts_vnd: list[int]


class ScheduleError(ValueError):
    pass


def schedule(req: ScheduleRequest) -> ScheduleResponse:
    if any(p <= 0 for p in req.percents):
        raise ScheduleError("Mỗi đợt phải > 0%")
    if sum(req.percents) != HUNDRED:
        raise ScheduleError(f"Tổng % các đợt = {sum(req.percents)}, phải bằng 100")
    total = Decimal(req.total_vnd)
    amounts = [to_vnd(total * p / HUNDRED) for p in req.percents[:-1]]
    amounts.append(req.total_vnd - sum(amounts))
    return ScheduleResponse(amounts_vnd=amounts)


class ProgressLine(BaseModel):
    weight_vnd: int = Field(ge=0)
    percent: Decimal = Field(ge=0, le=100)


class ProgressRequest(BaseModel):
    lines: list[ProgressLine] = Field(min_length=1)


class ProgressResponse(BaseModel):
    overall_pct: str


def overall_progress(req: ProgressRequest) -> ProgressResponse:
    w = sum(Decimal(x.weight_vnd) for x in req.lines)
    if w == 0:
        pct = sum(x.percent for x in req.lines) / len(req.lines)
    else:
        pct = sum(Decimal(x.weight_vnd) * x.percent for x in req.lines) / w
    return ProgressResponse(overall_pct=str(pct.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)))


class ContractValueRequest(BaseModel):
    base_vnd: int = Field(ge=0)
    change_orders_vnd: list[int] = []


class ContractValueResponse(BaseModel):
    change_orders_vnd: int
    total_vnd: int


def contract_value(req: ContractValueRequest) -> ContractValueResponse:
    co = sum(req.change_orders_vnd)
    return ContractValueResponse(change_orders_vnd=co, total_vnd=req.base_vnd + co)


class DeductRequest(BaseModel):
    """amounts_vnd: số tiền các đợt CHƯA TRẢ theo thứ tự trừ (đợt trừ trước đứng đầu)."""

    amounts_vnd: list[int] = Field(default_factory=list)
    deduct_vnd: int = Field(gt=0, description="số tiền giảm (dương)")


class DeductResponse(BaseModel):
    amounts_vnd: list[int]
    deducted_vnd: list[int]
    remaining_vnd: int = Field(description="phần chưa trừ được (các đợt đã hết) → thợ hoàn cho khách")


def deduct(req: DeductRequest) -> DeductResponse:
    if any(a < 0 for a in req.amounts_vnd):
        raise ScheduleError("Số tiền đợt không được âm")
    left = req.deduct_vnd
    amounts, taken = [], []
    for a in req.amounts_vnd:
        t = min(a, left)
        left -= t
        amounts.append(a - t)
        taken.append(t)
    return DeductResponse(amounts_vnd=amounts, deducted_vnd=taken, remaining_vnd=left)



# ----------------------------------------------------------------------------- G4 đối soát chuyển khoản
class ReconcileRequest(BaseModel):
    """G4: số tiền yêu cầu và các khoản đã nhận (đã khớp mã thanh toán), số nguyên đồng."""

    requested_vnd: int = Field(gt=0)
    received_vnd: list[int] = Field(default_factory=list)


class ReconcileResponse(BaseModel):
    received_vnd: int
    remaining_vnd: int = Field(description="còn thiếu (≥ 0)")
    over_vnd: int = Field(description="chuyển thừa (≥ 0) → thợ xử lý (hoàn / trừ đợt sau)")
    status: Literal["unpaid", "partial", "paid", "overpaid"]


def reconcile(req: ReconcileRequest) -> ReconcileResponse:
    if any(x <= 0 for x in req.received_vnd):
        raise ScheduleError("Khoản nhận phải > 0")
    got = sum(req.received_vnd)
    diff = got - req.requested_vnd
    if got == 0:
        status = "unpaid"
    elif diff < 0:
        status = "partial"
    elif diff == 0:
        status = "paid"
    else:
        status = "overpaid"
    return ReconcileResponse(received_vnd=got, remaining_vnd=max(-diff, 0), over_vnd=max(diff, 0), status=status)


# ----------------------------------------------------------------------------- C4 so sánh phương án
class CompareLine(BaseModel):
    key: str = Field(min_length=1, description="khoá dòng dùng chung giữa các phương án, vd. phòng|bề mặt|công việc")
    label: str
    amount_vnd: int = Field(ge=0)
    detail: str | None = Field(default=None, description="vd. vật liệu đã chọn")


class CompareOption(BaseModel):
    name: str
    lines: list[CompareLine]
    total_vnd: int = Field(ge=0)


class CompareRequest(BaseModel):
    """Các phương án ở CÙNG mức giá (min | median | max). Phương án đầu là gốc để so."""

    options: list[CompareOption] = Field(min_length=2, max_length=4)


class CompareRow(BaseModel):
    key: str
    label: str
    amounts_vnd: list[int | None]
    details: list[str | None]
    diffs_vnd: list[int | None] = Field(description="chênh so với phương án gốc; null nếu 1 bên không có dòng")


class CompareResponse(BaseModel):
    rows: list[CompareRow]
    totals_vnd: list[int]
    total_diffs_vnd: list[int]
    total_diff_pcts: list[str | None] = Field(description="% chênh tổng so với gốc, 1 số lẻ; null nếu gốc = 0")
    cheapest: int


def compare(req: CompareRequest) -> CompareResponse:
    keys: list[str] = []
    labels: dict[str, str] = {}
    by: list[dict[str, CompareLine]] = []
    for o in req.options:
        m = {}
        for ln in o.lines:
            if ln.key in m:
                raise ScheduleError(f"Phương án '{o.name}' trùng dòng {ln.key}")
            m[ln.key] = ln
            if ln.key not in labels:
                keys.append(ln.key)
                labels[ln.key] = ln.label
        by.append(m)
    rows = []
    for k in keys:
        amounts = [m[k].amount_vnd if k in m else None for m in by]
        base = amounts[0]
        rows.append(CompareRow(
            key=k, label=labels[k], amounts_vnd=amounts,
            details=[m[k].detail if k in m else None for m in by],
            diffs_vnd=[None if a is None or base is None else a - base for a in amounts],
        ))
    totals = [o.total_vnd for o in req.options]
    base = Decimal(totals[0])
    pcts = [None if base == 0 else str(((Decimal(t) - base) * HUNDRED / base).quantize(Decimal("0.1"), rounding=ROUND_HALF_UP))
            for t in totals]
    return CompareResponse(rows=rows, totals_vnd=totals, total_diffs_vnd=[t - totals[0] for t in totals],
                           total_diff_pcts=pcts, cheapest=min(range(len(totals)), key=lambda i: totals[i]))
