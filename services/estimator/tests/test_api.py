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
    assert r.json()["region"] == "da-nang"


def test_calc_unknown_region_422():
    r = client.post(
        "/quote/calc",
        json={"region": "mars", "items": [{"room": "P", "surface": "floor", "work": "tile", "quantity": "1"}]},
    )
    assert r.status_code == 422


def test_catalog_works_lists_surface_map_with_prices():
    r = client.get("/catalog/works")
    assert r.status_code == 200
    works = {(i["surface"], i["work"]): i for i in r.json()["items"]}
    assert ("floor", "tile") in works and ("ceiling", "paint") in works
    tile = next(m for m in works[("floor", "tile")]["materials"] if m["id"] == "tile")
    assert tile["price"] == {"min": 180000, "median": 260000, "max": 450000}


def test_catalog_regions_lists_price_regions():
    r = client.get("/catalog/regions")
    assert r.status_code == 200
    items = r.json()["items"]
    hn = next(i for i in items if i["id"] == "ha-noi")
    assert hn["name"] == "Hà Nội" and hn["period"]
    assert any(i["id"] == "da-nang" and not i["verified"] for i in items)
