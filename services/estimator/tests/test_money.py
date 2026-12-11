from fastapi.testclient import TestClient

from estimator.main import app

client = TestClient(app)


def test_schedule_sums_exactly_to_contract_value():
    r = client.post("/payments/schedule", json={"total_vnd": 4848133, "percents": ["30", "40", "25", "5"]})
    assert r.status_code == 200, r.text
    a = r.json()["amounts_vnd"]
    # 30% = 1454439.9 → 1454440; 40% = 1939253.2 → 1939253; 25% = 1212033.25 → 1212033; dư 242407
    assert a == [1454440, 1939253, 1212033, 242407]
    assert sum(a) == 4848133


def test_schedule_rejects_bad_percents():
    assert client.post("/payments/schedule", json={"total_vnd": 100, "percents": ["50", "40"]}).status_code == 422
    assert client.post("/payments/schedule", json={"total_vnd": 100, "percents": ["110", "-10"]}).status_code == 422


def test_overall_progress_weighted_by_value():
    r = client.post("/progress/overall", json={"lines": [
        {"weight_vnd": 3000000, "percent": "100"},
        {"weight_vnd": 1000000, "percent": "0"},
    ]})
    assert r.json()["overall_pct"] == "75.00"
    r0 = client.post("/progress/overall", json={"lines": [{"weight_vnd": 0, "percent": "50"}, {"weight_vnd": 0, "percent": "0"}]})
    assert r0.json()["overall_pct"] == "25.00"


def test_contract_value_adds_change_orders():
    r = client.post("/contract/value", json={"base_vnd": 4848133, "change_orders_vnd": [500000, -120000]})
    assert r.json() == {"change_orders_vnd": 380000, "total_vnd": 5228133}