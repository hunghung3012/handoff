"""C8 [5.1]: đọc đơn vị / quy cách từ tên món và khoảng giá tham khảo."""

import json
import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from estimator.main import app
from estimator.market import AnalyzeRequest, analyze, read_size

SERPER = Path(__file__).parents[2] / "gateway/test/fixtures/serper-shopping.json"


def one(title: str, price: int = 320_000):
    return analyze(AnalyzeRequest(items=[{"id": "1", "title": title, "price_vnd": price, "seller": "A"}])).items[0]


@pytest.mark.parametrize(
    ("title", "sides"),
    [
        ("Tấm ốp 1220x2440x2.6mm", (1220, 2440)),
        ("Tấm PVC 1,22x2,44m, 2,6mm", (1220, 2440)),
        ("Gạch 60x60 mờ SM605", (600, 600)),
        ("Tấm 2,44m*1,22m", (1220, 2440)),
        ("Tấm PVC 1220x3,2x2440mm PV08", (1220, 2440)),
        ("Tấm 2.4×1.22 m, dày 2.5 mm", (1220, 2400)),
        ("Gạch 600x1200", (600, 1200)),
        ("Dây điện 2x2.5 mm", None),
        ("Dây điện Cadivi 2x2.5", None),
        ("Bồn cầu 700x400x750mm", None),
        ("Gạch 60x60 mm", None),
        ("Tấm ốp PVC vân đá VD319", None),
    ],
)
def test_read_size(title, sides):
    s = read_size(title)
    assert (s and (int(s.a), int(s.b))) == sides


def test_sheet_price_per_m2():
    a = one("Tấm Nhựa Ốp Tường Vân Đá 1220x2440x2.6mm")
    assert (a.sold_by, a.unit_clear, a.spec, a.price_per_m2) == ("tấm", True, "1,22 × 2,44 m · dày 2,6 mm", 107_500)
    assert a.unit_prices == {"tấm": 320_000, "m2": 107_500}
    assert one("Keo dán gạch Weber 25kg/bao", 250_000).unit_prices == {"bao": 250_000, "kg": 10_000}
    assert one("Tấm PVC vân đá trắng 1,22x2,44m", 345_000).price_per_m2 == 115_900


def test_price_already_per_m2_is_not_divided():
    a = one("Gạch 60x60 Viglacera giá 185.000đ/m2", 185_000)
    assert (a.sold_by, a.unit_clear, a.price_per_m2) == ("m2", True, 185_000)
    # "m2/tấm" là diện tích, không phải giá theo m².
    assert one("Tấm PVC 1220x2440mm, 2.98 m2/tấm").sold_by == "tấm"


@pytest.mark.parametrize(
    ("title", "sold_by", "spec"),
    [
        ("Sơn Dulux nội thất 18L", "thùng", "18 lít"),
        ("Keo dán gạch 60x60 Weber 25kg/bao", "bao", "25 kg"),
        ("Bồn cầu 1 khối Inax", "cái", None),
        ("Combo 10 tấm ốp tường 30x60cm", "bộ", "30 × 60 cm"),
    ],
)
def test_packed_goods_are_clear_without_m2(title, sold_by, spec):
    a = one(title)
    assert (a.sold_by, a.unit_clear, a.spec, a.price_per_m2) == (sold_by, True, spec, None)


@pytest.mark.parametrize(
    "title",
    [
        "Tấm ốp PVC vân đá VD319",
        "Gạch lát nền Viglacera 60x60 M6003",  # shop không ghi giá theo viên hay m²
        "Sàn gỗ Kronoswiss 1380x193x12mm",
        "Sơn Dulux 1L-5L-15L-18L",
        "Sàn gỗ PAGO cốt đen 12mm 1223×146mm, 2,143m²/hộp (12 tấm)",
    ],
)
def test_no_guess(title):
    a = one(title)
    assert not a.unit_clear and a.sold_by is None and a.price_per_m2 is None


def test_junk_price_is_unclear():
    assert not one("Keo dán gạch 25kg/bao", 175).unit_clear


def _items(rows):
    return AnalyzeRequest(items=[
        {"id": str(i), "title": t, "price_vnd": p, "seller": s} for i, (t, p, s) in enumerate(rows)])


def test_reference_range_one_price_per_seller_drops_outliers():
    t = "Tấm PVC 1220x2440mm"
    rows = [(t, 300_000, "A"), (t, 310_000, "A"), (t, 900_000, "A"), (t, 320_000, "B"), (t, 400_000, "C"),
            (t, 40_000, "D"), (t, 5_000_000, "E"), ("Tấm ốp VD319", 105_000, "F"), ("Tấm PVC 30x60cm", 9_000, "G")]
    r = analyze(_items(rows)).reference_range
    assert (r.min, r.max, r.sellers, r.sold_by, r.spec) == (310_000, 400_000, 3, "tấm", "1,22 × 2,44 m")
    assert analyze(_items(rows[:4])).reference_range is None  # mới 2 nơi bán


def test_real_serper_sample():
    data = json.loads(SERPER.read_text(encoding="utf8"))["shopping"]
    out = analyze(_items([(x["title"], int(re.sub(r"\D", "", x["price"])), x["source"]) for x in data]))
    assert len(out.items) == len(data)
    vd319 = next(a for a, x in zip(out.items, data, strict=True) if "VD319" in x["title"])
    assert not vd319.unit_clear
    assert out.reference_range.sellers >= 3 and out.reference_range.min > 105_000


def test_endpoint():
    r = TestClient(app).post("/market/analyze", json={"items": []})
    assert r.status_code == 200 and r.json() == {"items": [], "reference_range": None}
