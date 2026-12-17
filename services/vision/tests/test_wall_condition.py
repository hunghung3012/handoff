"""B6 tình trạng tường: phần gộp kết quả + API (mọi máy) và model thật (@slow, cần extra ml + trọng số)."""

import base64

import pytest
from fastapi.testclient import TestClient

from vision import wall_condition as wc
from vision.main import app
from vision.models import WallConditionRequest

client = TestClient(app)
NAMES = list(wc.LABELS_VI)
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
)
DATA_URL = "data:image/png;base64," + base64.b64encode(PNG).decode()


def probs(label: str, p: float) -> list[float]:
    rest = (1 - p) / (len(NAMES) - 1)
    return [p if n == label else rest for n in NAMES]


def test_tile_boxes_cover_image_without_gaps():
    boxes = wc.tile_boxes(1001, 750, 3)
    assert len(boxes) == 9
    assert [b[:2] for b in boxes[:3]] == [(0, 0), (0, 1), (0, 2)]
    xs = sorted({b[2][0] for b in boxes} | {b[2][2] for b in boxes})
    assert xs[0] == 0 and xs[-1] == 1001
    for _, _, (x0, y0, x1, y1) in boxes:
        assert x1 > x0 and y1 > y0
    assert sum((x1 - x0) * (y1 - y0) for _, _, (x0, y0, x1, y1) in boxes) == 1001 * 750


def test_findings_skip_normal_and_low_confidence():
    tiles = [probs("Normal", 0.95)] * 4
    tiles[1] = probs("Major_Crack", 0.9)
    tiles[2] = probs("Peeling", 0.4)  # dưới ngưỡng: chỉ đánh dấu không chắc
    tiles[3] = probs("Major_Crack", 0.7)
    r = wc.build_response(
        width=800, height=600, grid=2, names=NAMES, overall_probs=probs("Normal", 0.8),
        tile_probs=tiles, mode="test", model=None,
    )
    assert [f.label for f in r.findings] == ["Major_Crack"]
    f = r.findings[0]
    assert f.tiles == [[0, 1], [1, 1]] and not f.whole_image and f.max_confidence == 0.9
    assert r.tiles[2].uncertain and not r.tiles[1].uncertain
    assert r.tiles[3].box == [0.5, 0.5, 1.0, 1.0]
    assert r.overall[0].label == "Normal" and len(r.overall) == 3
    assert r.overall[0].label_vi == "Bình thường"


def test_whole_image_finding_and_uncertain_note():
    r = wc.build_response(
        width=10, height=10, grid=1, names=NAMES, overall_probs=probs("Dampness", 0.5),
        tile_probs=[], mode="test", model=None,
    )
    assert r.findings == [] and r.overall_uncertain and r.tiles == []
    assert any("không chắc" in n for n in r.notes)
    r = wc.build_response(
        width=10, height=10, grid=1, names=NAMES, overall_probs=probs("Dampness", 0.9),
        tile_probs=[], mode="test", model=None,
    )
    assert r.findings[0].whole_image and r.findings[0].label_vi == "Ẩm, thấm nước"


def test_build_response_rejects_mismatched_tiles():
    with pytest.raises(ValueError):
        wc.build_response(
            width=10, height=10, grid=2, names=NAMES, overall_probs=probs("Normal", 0.9),
            tile_probs=[], mode="test", model=None,
        )


def test_api_mock():
    r = client.post("/wall-condition", json={"photo": DATA_URL, "grid": 3})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["mode"] == "mock" and len(body["tiles"]) == 9
    assert body["findings"][0]["label"] == "Minor_Crack"
    assert any("thợ" in n for n in body["notes"])  # luật 5: người xác nhận


@pytest.mark.parametrize("grid", [0, 5])
def test_api_rejects_bad_grid(grid):
    assert client.post("/wall-condition", json={"photo": DATA_URL, "grid": grid}).status_code == 422


def test_api_model_missing_is_503(monkeypatch, tmp_path):
    clf = wc.VitClassifier(tmp_path / "khong-co.pth", None)
    monkeypatch.setitem(wc._assessors, "mock", wc.VitWallAssessor(clf))
    r = client.post("/wall-condition", json={"photo": DATA_URL})
    assert r.status_code == 503 and "Không thấy trọng số" in r.json()["detail"]


def test_unknown_assessor():
    with pytest.raises(NotImplementedError):
        wc.get_wall_assessor("khong-co")


@pytest.mark.slow
def test_real_model_on_synthetic_wall(tmp_path):
    """Model thật nạp đúng checkpoint, chạy được cả ảnh + 4 ô. Không kiểm nhãn (ảnh tổng hợp)."""
    pytest.importorskip("torch")
    Image = pytest.importorskip("PIL.Image")
    from vision.config import get_settings

    st = get_settings()
    from pathlib import Path

    if not Path(st.wall_model_path).is_file():
        pytest.skip("chưa có best_model.pth")
    img = tmp_path / "wall.jpg"
    Image.new("RGB", (640, 480), (200, 200, 195)).save(img)
    a = wc.VitWallAssessor(wc.VitClassifier(Path(st.wall_model_path), st.wall_model_sha256))
    r = a.assess(WallConditionRequest(photo=str(img), grid=2))
    assert r.mode == "vit" and len(r.tiles) == 4 and r.width == 640
    assert abs(sum(p.p for p in r.overall) - 1) < 0.5  # top 3 xác suất hợp lệ
