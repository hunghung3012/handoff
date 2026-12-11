from fastapi.testclient import TestClient

from vision.main import app

client = TestClient(app)


def test_health():
    assert client.get("/health").json()["service"] == "vision"


def test_measure_mock_uses_known_length():
    r = client.post("/measure", json={"photos": ["a.jpg", "b.jpg"], "scale": {"known_length_m": 2.73}})
    assert r.status_code == 200
    assert r.json()["length_m"] == 2.73 and r.json()["mode"] == "mock"


def test_measure_requires_scale():
    r = client.post("/measure", json={"photos": ["a.jpg", "b.jpg"], "scale": {}})
    assert r.status_code == 422


def test_measure_requires_two_photos():
    r = client.post("/measure", json={"photos": ["a.jpg"], "scale": {"marker_mm": 150}})
    assert r.status_code == 422
