"""B4/B5: diện tích bề mặt từ số đo phòng (hình hộp chữ nhật). Decimal, làm tròn 2 số lẻ khi trả ra.

  sàn = trần = dài × rộng
  chu vi = 2 × (dài + rộng)
  tường thô = chu vi × cao
  tường thực = tường thô − Σ (rộng × cao × số lượng) của cửa đi / cửa sổ
"""

from decimal import ROUND_HALF_UP, Decimal

from pydantic import BaseModel, Field

TWO_PLACES = Decimal("0.01")


class Opening(BaseModel):
    name: str = "cửa"
    width_m: Decimal = Field(gt=0)
    height_m: Decimal = Field(gt=0)
    count: int = Field(default=1, ge=1)


class RoomDims(BaseModel):
    room: str
    length_m: Decimal = Field(gt=0)
    width_m: Decimal = Field(gt=0)
    height_m: Decimal = Field(gt=0)
    openings: list[Opening] = []


class AreasRequest(BaseModel):
    rooms: list[RoomDims] = Field(min_length=1)


class RoomAreas(BaseModel):
    room: str
    floor_m2: str
    ceiling_m2: str
    perimeter_m: str
    wall_gross_m2: str
    openings_m2: str
    wall_net_m2: str


class AreasResponse(BaseModel):
    rooms: list[RoomAreas]


class GeometryError(ValueError):
    pass


def _s(x: Decimal) -> str:
    return str(x.quantize(TWO_PLACES, rounding=ROUND_HALF_UP))


def room_areas(r: RoomDims) -> RoomAreas:
    floor = r.length_m * r.width_m
    perimeter = 2 * (r.length_m + r.width_m)
    gross = perimeter * r.height_m
    openings = sum((o.width_m * o.height_m * o.count for o in r.openings), Decimal(0))
    for o in r.openings:
        if o.height_m > r.height_m:
            raise GeometryError(f"{r.room}: {o.name} cao {o.height_m} m > trần {r.height_m} m")
    if openings >= gross:
        raise GeometryError(f"{r.room}: tổng diện tích cửa {openings} m² ≥ diện tích tường {gross} m²")
    return RoomAreas(
        room=r.room,
        floor_m2=_s(floor),
        ceiling_m2=_s(floor),
        perimeter_m=_s(perimeter),
        wall_gross_m2=_s(gross),
        openings_m2=_s(openings),
        wall_net_m2=_s(gross - openings),
    )


def areas(req: AreasRequest) -> AreasResponse:
    return AreasResponse(rooms=[room_areas(r) for r in req.rooms])
