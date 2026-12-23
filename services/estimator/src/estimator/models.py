"""Hợp đồng API của estimator. Tiền ra ngoài luôn là số nguyên đồng, khối lượng là chuỗi decimal."""

from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, Field, model_validator

DEFAULT_REGION = "da-nang"
Surface = Literal["floor", "wall", "ceiling", "other"]
PriceBasis = Literal["published", "borrowed", "nearest", "computed", "reference", "estimated",
                     "provisional", "contractor", "catalog"]
Tier = Literal["min", "median", "max"]


class PriceOverride(BaseModel):
    """Thợ ghi đè đơn giá một tài nguyên (vd. gạch đã chọn). Phải có lý do (CAC2: override)."""

    min: Decimal
    median: Decimal
    max: Decimal
    reason: str = Field(min_length=1)


class CustomMaterial(BaseModel):
    """C1: vật liệu do thợ tự nhập (giá đại lý…). Gateway lấy từ hồ sơ thợ, không lấy từ app."""

    id: str | None = None
    name: str = Field(min_length=1)
    brand: str | None = None
    spec: str | None = None
    category_id: str
    unit: str
    unit_price: Decimal = Field(gt=0, description="đ/đơn vị, chưa VAT")
    note: str | None = None


class MaterialChoice(BaseModel):
    """C1: vật liệu chọn cho 1 tài nguyên của hạng mục: sản phẩm trong catalog HOẶC vật liệu thợ tự nhập."""

    material_id: str | None = None
    custom: CustomMaterial | None = None

    @model_validator(mode="after")
    def _one(self) -> "MaterialChoice":
        if (self.material_id is None) == (self.custom is None):
            raise ValueError("Chọn đúng 1: material_id hoặc custom")
        return self


class RoomDims(BaseModel):
    """D3: kích thước sàn đã xác nhận (m), để tính số viên gạch theo sơ đồ cắt."""

    length_m: Decimal = Field(gt=0)
    width_m: Decimal = Field(gt=0)


class CalcItem(BaseModel):
    """C2 [1.4]: việc theo bề mặt hoặc việc nhập tay theo mã định mức."""

    room: str
    surface: Surface
    work: str = Field(min_length=1, description="Mã định mức hoặc khóa cũ theo bề mặt")
    quantity: Decimal = Field(gt=0, description="Khối lượng theo đơn vị của định mức")
    norm_code: str | None = Field(default=None, description="Ưu tiên trước work nếu có")
    price_overrides: dict[str, PriceOverride] = {}
    # C1: tài nguyên → vật liệu đã chọn (giá sản phẩm thay khoảng giá của nhóm). Không dùng cùng price_overrides.
    materials: dict[str, MaterialChoice] = {}
    # D3: có kích thước sàn + gạch đã chọn có kích thước viên → khối lượng gạch theo sơ đồ cắt thay hệ số định mức.
    room_dims: RoomDims | None = None


class Markup(BaseModel):
    overhead_pct: Decimal = Decimal(10)
    profit_pct: Decimal = Decimal(8)
    vat_pct: Decimal = Decimal(10)


class CalcRequest(BaseModel):
    region: str = DEFAULT_REGION
    period: str | None = None
    items: list[CalcItem] = Field(min_length=1)
    markup: Markup = Markup()


class Money3(BaseModel):
    min: int
    median: int
    max: int


class ChosenMaterial(BaseModel):
    """Vật liệu đã chọn, in lên báo giá / PDF và để khách xem. Tiền là số nguyên đồng."""

    id: str | None
    name: str
    brand: str | None = None
    spec: str | None = None
    size_label: str | None = None
    category: str
    custom: bool
    source: str = Field(description="vd. 'Công bố giá 03.02/2026/CBGVL-SXD, tr. 67' hoặc 'Giá thợ nhập'")
    conversion: str
    vat_included: bool
    verified: bool
    issues: list[str] = []
    unit_price: int
    group_unit_price: Money3 | None = Field(None, description="khoảng giá thấp/giữa/cao của nhóm để so sánh")
    diff_vs_median: int | None = Field(None, description="chênh chi phí so với dùng giá trung vị nhóm (đồng)")


class ResourceLine(BaseModel):
    """C2 [1.4]: nguồn của giá thực dùng sau khi chọn sản phẩm hoặc ghi đè."""

    id: str
    kind: Literal["material", "labor", "machine", "other_material", "other_machine"]
    unit: str
    quantity: str
    unit_price: Money3
    cost: Money3
    price_source: str
    price_basis: PriceBasis
    borrowed_from: str | None = None
    price_note: str | None = None
    overridden: bool = False
    material: ChosenMaterial | None = None
    cutting: "CuttingInfo | None" = None


class CuttingInfo(BaseModel):
    """D3: gạch theo sơ đồ cắt (thay khối lượng định mức `norm_quantity`)."""

    tiles: int
    tile_label: str
    full_tiles: int
    cut_tiles: int
    purchased_m2: str
    waste_pct: str
    norm_quantity: str
    note: str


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


class EstimatedResource(BaseModel):
    """C2 [1.4]: một tài nguyên còn dùng đơn giá ước tính mức giữa."""

    id: str
    name: str
    lines: list[str]
    unit: str
    unit_price: int


class CalcResponse(BaseModel):
    """C2 [1.4]: trả riêng danh sách giá cần thợ xem lại trước khi gửi."""

    region: str
    period: str
    lines: list[CalcLine]
    totals: Totals
    markup: Markup
    stale_prices: bool
    warnings: list[str]
    estimated_resources: list[EstimatedResource]


class DeltaRequest(BaseModel):
    """F3: phát sinh = thêm hạng mục (add) và/hoặc bớt hạng mục (remove), cùng khu vực + markup của HĐ."""

    region: str = DEFAULT_REGION
    period: str | None = None
    add_items: list[CalcItem] = []
    remove_items: list[CalcItem] = []
    markup: Markup = Markup()


class DeltaResponse(BaseModel):
    add: CalcResponse | None
    remove: CalcResponse | None
    delta: Money3
    warnings: list[str]
