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

def test_quote_delta_add_minus_remove():
    item = {"room": "P", "surface": "floor", "work": "tile", "quantity": "10"}
    only_add = client.post("/quote/delta", json={"add_items": [item]}).json()
    assert only_add["delta"]["median"] == 4848133  # = /quote/calc cùng hạng mục
    both = client.post("/quote/delta", json={"add_items": [item], "remove_items": [item]}).json()
    assert both["delta"] == {"min": 0, "median": 0, "max": 0}
    rm = client.post("/quote/delta", json={"remove_items": [{**item, "quantity": "5"}]}).json()
    assert rm["delta"]["median"] < 0 and rm["add"] is None


def test_quote_delta_empty_422():
    assert client.post("/quote/delta", json={}).status_code == 422

def test_deduct_from_later_milestones_first_never_negative():
    # Gateway đưa đợt chưa trả theo thứ tự trừ: đợt 3 (1.212.033), đợt 2 (1.939.253).
    r = client.post("/payments/deduct", json={"amounts_vnd": [1212033, 1939253], "deduct_vnd": 1500000})
    assert r.status_code == 200, r.text
    assert r.json() == {"amounts_vnd": [0, 1651286], "deducted_vnd": [1212033, 287967], "remaining_vnd": 0}


def test_deduct_more_than_unpaid_leaves_refund():
    r = client.post("/payments/deduct", json={"amounts_vnd": [300000], "deduct_vnd": 500000}).json()
    assert r == {"amounts_vnd": [0], "deducted_vnd": [300000], "remaining_vnd": 200000}
    none = client.post("/payments/deduct", json={"amounts_vnd": [], "deduct_vnd": 100}).json()
    assert none["remaining_vnd"] == 100


def test_deduct_rejects_bad_input():
    assert client.post("/payments/deduct", json={"amounts_vnd": [100], "deduct_vnd": 0}).status_code == 422
    assert client.post("/payments/deduct", json={"amounts_vnd": [-1], "deduct_vnd": 10}).status_code == 422


def test_compare_options_by_line_and_total():
    body = {"options": [
        {"name": "Cơ bản", "total_vnd": 10_000_000, "lines": [
            {"key": "p1|floor|tile", "label": "Phòng 1 · Lát sàn", "amount_vnd": 6_000_000, "detail": "Gạch 60x60 NPG"},
            {"key": "p1|ceiling|paint", "label": "Phòng 1 · Sơn trần", "amount_vnd": 1_000_000},
        ]},
        {"name": "Cao cấp", "total_vnd": 13_333_333, "lines": [
            {"key": "p1|floor|tile", "label": "Phòng 1 · Lát sàn", "amount_vnd": 9_000_000, "detail": "Granite 80x80"},
            {"key": "p1|wall|paint", "label": "Phòng 1 · Sơn tường", "amount_vnd": 1_500_000},
        ]},
    ]}
    r = client.post("/estimates/compare", json=body)
    assert r.status_code == 200, r.text
    d = r.json()
    assert [x["key"] for x in d["rows"]] == ["p1|floor|tile", "p1|ceiling|paint", "p1|wall|paint"]
    assert d["rows"][0]["diffs_vnd"] == [0, 3_000_000]
    assert d["rows"][0]["details"] == ["Gạch 60x60 NPG", "Granite 80x80"]
    assert d["rows"][1]["amounts_vnd"] == [1_000_000, None] and d["rows"][1]["diffs_vnd"] == [0, None]
    assert d["rows"][2]["diffs_vnd"] == [None, None]
    assert d["total_diffs_vnd"] == [0, 3_333_333]
    assert d["total_diff_pcts"] == ["0.0", "33.3"]
    assert d["cheapest"] == 0


def test_compare_needs_two_options_and_unique_lines():
    one = {"name": "A", "total_vnd": 1, "lines": []}
    assert client.post("/estimates/compare", json={"options": [one]}).status_code == 422
    dup = {"name": "B", "total_vnd": 1, "lines": [{"key": "k", "label": "x", "amount_vnd": 1}] * 2}
    assert client.post("/estimates/compare", json={"options": [one, dup]}).status_code == 422


def test_reconcile_bank_transfer_statuses():
    def rec(received):
        return client.post("/payments/reconcile", json={"requested_vnd": 1500000, "received_vnd": received}).json()

    assert rec([]) == {"received_vnd": 0, "remaining_vnd": 1500000, "over_vnd": 0, "status": "unpaid"}
    assert rec([1000000]) == {"received_vnd": 1000000, "remaining_vnd": 500000, "over_vnd": 0, "status": "partial"}
    assert rec([1000000, 500000]) == {"received_vnd": 1500000, "remaining_vnd": 0, "over_vnd": 0, "status": "paid"}
    assert rec([1500001]) == {"received_vnd": 1500001, "remaining_vnd": 0, "over_vnd": 1, "status": "overpaid"}


def test_reconcile_rejects_bad_amounts():
    assert client.post("/payments/reconcile", json={"requested_vnd": 0, "received_vnd": []}).status_code == 422
    assert client.post("/payments/reconcile", json={"requested_vnd": 100, "received_vnd": [0]}).status_code == 422
