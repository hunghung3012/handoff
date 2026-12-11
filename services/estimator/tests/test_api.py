from fastapi.testclient import TestClient

from estimator.main import app

client = TestClient(app)


def test_health():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["norms"] >= 3


def test_calc_endpoint():
    r = client.post(
        "/quote/calc",
        json={"items": [{"room": "P1", "surface": "floor", "work": "tile", "quantity": "10"}]},
    )
    assert r.status_code == 200, r.text
    assert isinstance(r.json()["totals"]["total"]["median"], int)


def test_calc_unknown_region_422():
    r = client.post(
        "/quote/calc",
        json={"region": "mars", "items": [{"room": "P", "surface": "floor", "work": "tile", "quantity": "1"}]},
    )
    assert r.status_code == 422
