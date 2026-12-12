"""Hợp đồng API của estimator. Tiền ra ngoài luôn là số nguyên đồng, khối lượng là chuỗi decimal."""

from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, Field

Surface = Literal["floor", "wall", "ceiling"]
Tier = Literal["min", "median", "max"]


class PriceOverride(BaseModel):
    """Thợ ghi đè đơn giá một tài nguyên (vd. gạch đã chọn). Phải có lý do (CAC2: override)."""

    min: Decimal
    median: Decimal
    max: Decimal
    reason: str = Field(min_length=1)


class CalcItem(BaseModel):
    room: str
    surface: Surface
    work: str = Field(description="Loại công việc, vd. tile, paint, putty")
    quantity: Decimal = Field(gt=0, description="Khối lượng theo đơn vị của định mức (m2)")
    norm_code: str | None = Field(default=None, description="Bỏ trống thì tra theo surface_map")
    price_overrides: dict[str, PriceOverride] = {}


class Markup(BaseModel):
    overhead_pct: Decimal = Decimal(10)
    profit_pct: Decimal = Decimal(8)
    vat_pct: Decimal = Decimal(10)


class CalcRequest(BaseModel):
    region: str = "ha-noi"
    period: str | None = None
    items: list[CalcItem] = Field(min_length=1)
    markup: Markup = Markup()


class Money3(BaseModel):
    min: int
    median: int
    max: int


class ResourceLine(BaseModel):
    id: str
    kind: Literal["material", "labor", "machine", "other_material", "other_machine"]
    unit: str
    quantity: str
    unit_price: Money3
    cost: Money3
    price_source: str
    overridden: bool = False


class CalcLine(BaseModel):
    room: str
    surface: Surface
    work: str
    norm_code: str
    norm_name: str
    label: str = Field(description="Tên công việc hiển thị cho khách (nhãn trong catalog.works, không có thì tên định mức)")
    quantity: str
    unit: str
    resources: list[ResourceLine]
    direct_cost: Money3


class Totals(BaseModel):
    direct: Money3
    overhead: Money3
    profit: Money3
    pre_tax: Money3
    vat: Money3
    total: Money3


class CalcResponse(BaseModel):
    region: str
    period: str
    lines: list[CalcLine]
    totals: Totals
    markup: Markup
    stale_prices: bool
    warnings: list[str]


class DeltaRequest(BaseModel):
    """F3: phát sinh = thêm hạng mục (add) và/hoặc bớt hạng mục (remove), cùng khu vực + markup của HĐ."""

    region: str = "ha-noi"
    period: str | None = None
    add_items: list[CalcItem] = []
    remove_items: list[CalcItem] = []
    markup: Markup = Markup()


class DeltaResponse(BaseModel):
    add: CalcResponse | None
    remove: CalcResponse | None
    delta: Money3
    warnings: list[str]