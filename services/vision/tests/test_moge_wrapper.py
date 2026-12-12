"""Phần bọc MoGeMeasurer + ghép cặp, chạy KHÔNG cần torch: thay MoGe và hình học bằng bản giả."""

import base64
from types import SimpleNamespace

import numpy as np
import pytest

from vision.measure import MeasureError, MoGeMeasurer, local_photos
from vision.models import MeasureRequest

# Phòng thật 3.00 × 2.50 × 2.40. MoGe giả đo nhỏ hơn 10% (hệ số 0.9).
# Ảnh A nhìn thẳng tường dài: đo ĐỦ cạnh a (3.00), cạnh b chỉ ≥ 2.0.
# Ảnh B nhìn thẳng tường ngắn: đo ĐỦ cạnh b (2.50), cạnh a chỉ ≥ 2.6.
ROOM = {"A": ((3.00, False), (2.00, True)), "B": ((2.60, True), (2.50, False))}
MOGE_BIAS = 0.9


class FakeGeom:
    def __init__(self, marker_in=()):
        self.marker_in = marker_in

    def measure_from_pointmap(self, points, normal, mask):
        s = float(points.flat[0])  # = MOGE_BIAS × hệ số tỉ lệ đã nhân
        name = "A" if normal.flat[0] == 0 else "B"
        (w, wm), (l_, lm) = ROOM[name]
        r = SimpleNamespace(
            width_m=round(w * s, 3), width_is_min=wm, length_m=round(l_ * s, 3), length_is_min=lm,
            height_m=round(2.40 * s, 3), camera_height_m=1.3, summary=f"ảnh {name}", notes=[],
        )
        return r, {}

    def detect_aruco(self, path):
        return [{"id": 0, "corners": None}] if any(k in path for k in self.marker_in) else []

    def scale_from_marker(self, points, mask, K, corners, size_m):
        return 1 / float(points.flat[0]), {"he_so": round(1 / float(points.flat[0]), 4)}


def fake_infer(path):
    name = 0 if path.endswith("A.jpg") else 1
    return {
        "points": np.full((2, 2, 3), MOGE_BIAS),
        "normal": np.full((2, 2, 3), float(name)),
        "mask": np.ones((2, 2), bool),
        "intrinsics": np.eye(3),
    }


@pytest.fixture
def photos(tmp_path):
    a, b = tmp_path / "A.jpg", tmp_path / "B.jpg"
    a.write_bytes(b"\xff\xd8\xff fake")
    b.write_bytes(b"\xff\xd8\xff fake")
    return [str(a), str(b)]


def measurer(**kw):
    return MoGeMeasurer("fake", None, infer=fake_infer, geom=FakeGeom(**kw))


def test_known_length_scales_whole_room(photos):
    r = measurer().measure(MeasureRequest(photos=photos, scale={"known_length_m": 3.0}))
    assert (r.length_m, r.width_m, r.height_m) == (3.0, 2.5, 2.4)
    assert r.mode == "moge" and "biết dai" in r.scale_how


def test_known_height(photos):
    r = measurer().measure(MeasureRequest(photos=photos, scale={"known_length_m": 2.4, "known_side": "cao"}))
    assert (r.length_m, r.width_m, r.height_m) == (3.0, 2.5, 2.4)


def test_marker_in_one_photo_bridges_through_ceiling(photos):
    r = measurer(marker_in=("A.jpg",)).measure(MeasureRequest(photos=photos, scale={"marker_mm": 150}))
    assert (r.length_m, r.width_m, r.height_m) == (3.0, 2.5, 2.4)
    assert "nối qua trần" in r.scale_how


def test_marker_missing_falls_back_and_says_so(photos):
    r = measurer().measure(MeasureRequest(photos=photos, scale={"marker_mm": 150}))
    assert r.scale_how is None and r.length_m == pytest.approx(2.7)
    assert r.error_pct > 2 and "Không tìm thấy marker" in r.notes[0]


def test_data_url_photos_become_temp_files():
    url = "data:image/jpeg;base64," + base64.b64encode(b"\xff\xd8\xff hello").decode()
    with local_photos([url, url]) as paths:
        assert all(p.endswith(".jpg") for p in paths)
        kept = paths
    import os

    assert not any(os.path.exists(p) for p in kept)


def test_missing_file_is_422_error():
    with pytest.raises(MeasureError), local_photos(["/khong/co.jpg", "/khong/co2.jpg"]):
        pass


def test_https_photos_are_downloaded(monkeypatch):
    import io

    from vision import measure as m

    class Resp(io.BytesIO):
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

    monkeypatch.setattr(m.urllib.request, "urlopen", lambda url, timeout: Resp(b"\xff\xd8\xff " + url.encode()))
    with local_photos(["https://res.cloudinary.com/x/a", "https://res.cloudinary.com/x/b"]) as paths:
        assert all(p.endswith(".jpg") for p in paths)
        with open(paths[1], "rb") as f:
            assert f.read().endswith(b"/x/b")


def test_download_failure_is_measure_error(monkeypatch):
    from vision import measure as m

    def boom(url, timeout):
        raise m.urllib.error.URLError("hết hạn")

    monkeypatch.setattr(m.urllib.request, "urlopen", boom)
    with pytest.raises(MeasureError), local_photos(["https://x/a", "https://x/b"]):
        pass


def test_model_unavailable_is_503_with_vietnamese_message(monkeypatch):
    """Hồi quy: thiếu trọng số MoGe từng làm /measure trả 500 trống, app hiện '/measure trả 500'."""
    from fastapi.testclient import TestClient

    from vision import main
    from vision.pipeline.errors import ModelUnavailable

    class Broken:
        def measure(self, req):
            raise ModelUnavailable("thiếu model.pt")

    monkeypatch.setattr(main, "get_measurer", lambda kind: Broken())
    r = TestClient(main.app).post("/measure", json={"photos": ["a", "b"], "scale": {"marker_mm": 150}})
    assert r.status_code == 503
    assert "chưa sẵn sàng" in r.json()["detail"]


def test_unexpected_error_is_500_with_message(monkeypatch):
    from fastapi.testclient import TestClient

    from vision import main

    class Boom:
        def measure(self, req):
            raise ZeroDivisionError

    monkeypatch.setattr(main, "get_measurer", lambda kind: Boom())
    r = TestClient(main.app, raise_server_exceptions=False).post(
        "/measure", json={"photos": ["a", "b"], "scale": {"marker_mm": 150}}
    )
    assert r.status_code == 500 and "ZeroDivisionError" in r.json()["detail"]


def test_bad_photo_is_422_with_reason(photos):
    class NoFloor(FakeGeom):
        def measure_from_pointmap(self, points, normal, mask):
            raise RuntimeError("Không thấy đủ mặt sàn trong ảnh – hãy chụp lùi lại / nghiêng xuống để thấy sàn")

    with pytest.raises(MeasureError, match="mặt sàn"):
        MoGeMeasurer("fake", None, infer=fake_infer, geom=NoFloor()).measure(
            MeasureRequest(photos=photos, scale={"marker_mm": 150})
        )


def test_model_unavailable_is_not_turned_into_photo_error(photos):
    """Hồi quy: thiếu model không được báo thành "ảnh không đo được" (422)."""
    from vision.pipeline.errors import ModelUnavailable

    def no_model(path):
        raise ModelUnavailable("thiếu model.pt")

    with pytest.raises(ModelUnavailable):
        MoGeMeasurer("fake", None, infer=no_model, geom=FakeGeom()).measure(
            MeasureRequest(photos=photos, scale={"marker_mm": 150})
        )
