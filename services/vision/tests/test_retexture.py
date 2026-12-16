"""C3 xem trước vật liệu: API + thư viện mẫu (chạy mọi máy) và pipeline dán thật trên phòng tổng hợp (cần cv2)."""

import base64
import io

import numpy as np
import pytest
from fastapi.testclient import TestClient

from vision import retexture as rt
from vision.config import get_settings
from vision.main import app
from vision.models import RetextureRequest
from vision.textures import get_library

client = TestClient(app)

# 1x1 PNG
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
)
DATA_URL = "data:image/png;base64," + base64.b64encode(PNG).decode()


@pytest.fixture(autouse=True)
def _mock_retexturer(monkeypatch):
    monkeypatch.setenv("RETEXTURER", "mock")
    get_settings.cache_clear()
    rt._retexturers.clear()
    yield
    get_settings.cache_clear()
    rt._retexturers.clear()


def test_textures_list_has_surfaces_and_no_price():
    r = client.get("/textures")
    assert r.status_code == 200
    items = r.json()["items"]
    assert {"G01", "P02", "T01"} <= {t["id"] for t in items}
    for t in items:
        assert t["surfaces"] and t["cover_cm"] > 0
        assert not any("gia" in k or "price" in k for k in t)  # tiền chỉ ở estimator


def test_texture_image_and_404():
    r = client.get("/textures/G01/image")
    assert r.status_code == 200 and r.content[:4] == b"\x89PNG"
    assert client.get("/textures/KHONG/image").status_code == 404


def test_retexture_mock_returns_both_images():
    r = client.post("/retexture", json={"photo": DATA_URL, "surfaces": {"floor": "G01", "wall": "P02"}})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["mode"] == "mock"
    assert base64.b64decode(body["after_jpeg_b64"]) == PNG
    assert [a["surface"] for a in body["applied"]] == ["floor", "wall"]


@pytest.mark.parametrize(
    ("surfaces", "msg"),
    [
        ({"floor": "KHONG"}, "Không có mẫu"),
        ({"ceiling": "P02"}, "không dùng cho trần"),
    ],
)
def test_retexture_rejects_bad_choice(surfaces, msg):
    r = client.post("/retexture", json={"photo": DATA_URL, "surfaces": surfaces})
    assert r.status_code == 422 and msg in r.json()["detail"]


def test_retexture_needs_a_surface_and_a_readable_photo():
    assert client.post("/retexture", json={"photo": DATA_URL, "surfaces": {}}).status_code == 422
    r = client.post("/retexture", json={"photo": "khong-co.jpg", "surfaces": {"floor": "G01"}})
    assert r.status_code == 422 and "Không thấy file" in r.json()["detail"]


# ----------------------------------------------------------------------------- pipeline thật, phòng tổng hợp
def box_room(w=200, h=150, f=90.0):
    """Point map + normal (hệ OpenCV, y xuống) của phòng hộp 3 × 4 × 2.7 m, camera cao 1.3 m nhìn thẳng tường."""
    x0, x1, yf, yc, zb = -1.5, 1.5, 1.3, -1.4, 3.0
    u, v = np.meshgrid(np.arange(w) + 0.5, np.arange(h) + 0.5)
    d = np.stack([(u - w / 2) / f, (v - h / 2) / f, np.ones_like(u)], -1)
    best = np.full((h, w), np.inf)
    nrm = np.zeros((h, w, 3))
    planes = [(0, x0, (1, 0, 0)), (0, x1, (-1, 0, 0)), (1, yf, (0, -1, 0)), (1, yc, (0, 1, 0)), (2, zb, (0, 0, -1))]
    for ax, val, n in planes:
        with np.errstate(divide="ignore", invalid="ignore"):
            t = val / d[..., ax]
        ok = (t > 0) & (t < best)
        best = np.where(ok, t, best)
        nrm[ok] = n
    # nhiễu 5 mm như MoGe thật (mặt phẳng hoàn hảo làm histogram tìm trần chỉ có 1 bin)
    pts = d * best[..., None] + np.random.default_rng(0).normal(0, 0.005, (h, w, 3))
    rgb = np.full((h, w, 3), 180, np.uint8)
    return {"points": pts.astype(np.float32), "normal": nrm.astype(np.float32), "mask": np.ones((h, w), bool)}, rgb


class FakeGeom:
    """Như pipeline.room_measure nhưng load_image trả ảnh tổng hợp (không đọc file)."""

    def __init__(self, rgb):
        from vision.pipeline import room_measure

        self._rm, self._rgb = room_measure, rgb

    def load_image(self, _path, _max):
        return self._rgb

    def measure_from_pointmap(self, *a):
        return self._rm.measure_from_pointmap(*a)


def test_moge_retexturer_pastes_floor_wall_ceiling_on_synthetic_room(tmp_path):
    pytest.importorskip("cv2")
    pytest.importorskip("PIL")
    from PIL import Image

    g, rgb = box_room()
    photo = tmp_path / "phong.png"
    photo.write_bytes(PNG)
    lib = get_library(get_settings().textures_dir)
    r = rt.MoGeRetexturer(lib, infer=lambda _p: g, geom=FakeGeom(rgb)).retexture(
        RetextureRequest(photo=str(photo), surfaces={"floor": "G03", "wall": "P02", "ceiling": "T01"})
    )
    assert r.mode == "moge" and (r.width, r.height) == (200, 150)
    cov = {a.surface: a.coverage_pct for a in r.applied}
    assert set(cov) == {"floor", "wall", "ceiling"}
    assert all(c > 5 for c in cov.values()), cov
    after = np.asarray(Image.open(io.BytesIO(base64.b64decode(r.after_jpeg_b64))))
    before = np.asarray(Image.open(io.BytesIO(base64.b64decode(r.before_jpeg_b64))))
    assert after.shape == before.shape == (150, 200, 3)
    assert np.abs(after.astype(int) - before.astype(int)).mean() > 5  # ảnh đã đổi


def test_moge_retexturer_reports_missing_surface(tmp_path):
    pytest.importorskip("cv2")
    g, rgb = box_room()
    # che trần: bỏ mọi điểm phía trên camera (y < -0.5) khỏi mask
    g["mask"] = g["points"][..., 1] > -0.5
    photo = tmp_path / "phong.png"
    photo.write_bytes(PNG)
    lib = get_library(get_settings().textures_dir)
    r = rt.MoGeRetexturer(lib, infer=lambda _p: g, geom=FakeGeom(rgb)).retexture(
        RetextureRequest(photo=str(photo), surfaces={"floor": "G01", "ceiling": "T01"})
    )
    assert [a.surface for a in r.applied] == ["floor"]
    assert any("Không thấy trần" in n for n in r.notes)
