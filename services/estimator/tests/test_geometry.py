from fastapi.testclient import TestClient

from estimator.main import app

client = TestClient(app)


def test_phong2_areas_with_door_and_window():
    r = client.post(
        "/geometry/areas",
        json={"rooms": [{
            "room": "P2", "length_m": "2.73", "width_m": "2.42", "height_m": "2.27",
            "openings": [{"name": "cửa đi", "width_m": "0.8", "height_m": "2.1"},
                         {"name": "cửa sổ", "width_m": "1.2", "height_m": "1.2", "count": 2}],
        }]},
    )
    assert r.status_code == 200, r.text
    a = r.json()["rooms"][0]
    # 2.73 × 2.42 = 6.6066; chu vi 10.30; tường 10.30 × 2.27 = 23.381; cửa 1.68 + 2.88 = 4.56
    assert a == {
        "room": "P2", "floor_m2": "6.61", "ceiling_m2": "6.61", "perimeter_m": "10.30",
        "wall_gross_m2": "23.38", "openings_m2": "4.56", "wall_net_m2": "18.82",
    }


def test_opening_taller_than_ceiling_422():
    r = client.post("/geometry/areas", json={"rooms": [{
        "room": "P", "length_m": "3", "width_m": "3", "height_m": "2.5",
        "openings": [{"width_m": "1", "height_m": "2.6"}]}]})
    assert r.status_code == 422


def test_negative_dimension_422():
    r = client.post("/geometry/areas", json={"rooms": [{"room": "P", "length_m": "-1", "width_m": "3", "height_m": "2.5"}]})
    assert r.status_code == 422
