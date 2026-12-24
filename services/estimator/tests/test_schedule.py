"""F1 [5]: kiểm hợp đồng nội bộ và cách xếp lịch, không cần Postgres."""

import json
from datetime import date, timedelta
from decimal import Decimal

import pytest
from fastapi.testclient import TestClient

from estimator import main
from estimator.catalog import WorkItem, load_trade_order
from estimator.catalog_import.tt38 import load_tt38
from estimator.config import REPO_ROOT, get_settings
from estimator.schedule import _advance, _work_number

client = TestClient(main.app)
DATA = REPO_ROOT / "data"
MON = "2026-12-21"
FRI = "2026-12-25"
SAT = "2026-12-26"
SUN = "2026-12-27"
NEXT = "2026-12-28"
TUE = "2026-12-29"
WED = "2026-12-30"


def line(index, quantity="1", code="AK.51240", **extra):
    return {
        "index": index,
        "norm_code": code,
        "labor": [{"unit": "công", "quantity": quantity}],
        **extra,
    }


def free(kind="wait", days=2, id="dry"):
    return {"id": id, "name": "Chờ khô", "kind": kind, "days": days}


def post_plan(lines, **fields):
    body = {"start_date": MON, "workers": 2, "lines": lines, **fields}
    return client.post("/schedule/plan", json=body)


def planned(lines, **fields):
    response = post_plan(lines, **fields)
    assert response.status_code == 200, response.text
    return response.json()


@pytest.fixture
def tt38():
    """F1 [5]: dùng đúng mã, nhóm và nhãn trong works.json với API chạy trên file mẫu."""
    data = load_tt38()
    catalog = main.get_catalog()
    for w in data["works"]:
        catalog.work_items[w["code"]] = WorkItem(
            w["code"],
            w["label"],
            w["group"],
            w["kind"],
            w["unit"],
            tuple(w["surfaces"]),
            w["common_rank"],
            w["search"],
            w["note"],
        )
    return {w["group"]: w["code"] for w in data["works"]}


def test_all_groups_including_sample_and_fallback():
    trades = load_trade_order(DATA)
    raw = load_tt38()
    groups = {g["id"] for g in raw["groups"]} | {"sample"}
    assert groups <= trades.groups.keys()
    assert all(w["group"] in trades.groups for w in raw["works"])
    assert trades.groups["lang-chong-tham"] < trades.step("???", None) < trades.groups["tran-vach"]
    assert trades.step("AK.82510", "sample") < trades.step("AK.84112", "sample")
    assert trades.step("BA.1401", "dien") == trades.step("BA.1601", "dien")
    assert trades.step("BB.4123", "nuoc") < trades.groups["trat"]


def test_longest_prefix_before_group_regardless_of_file_order(tmp_path):
    folder = tmp_path / "schedule"
    folder.mkdir()
    (folder / "trade-order.json").write_text(
        json.dumps(
            [
                {"prefixes": ["AK.8"]},
                {"fallback": True},
                {"prefixes": ["AK.82"]},
                {"groups": ["son"]},
            ]
        ),
        encoding="utf-8",
    )
    trades = load_trade_order(tmp_path)
    assert trades.step("AK.82510", "son") == 2
    assert trades.step("AK.84112", "son") == 0
    assert trades.step("SB.81", "son") == 3


@pytest.mark.parametrize(
    "steps",
    [
        [{"groups": ["op"]}],
        [{"fallback": True}, {"fallback": True}],
        [{"fallback": True}, {"groups": ["op", "op"]}],
        [{"fallback": True}, {"prefixes": [""]}],
    ],
)
def test_invalid_trade_order(tmp_path, steps):
    folder = tmp_path / "schedule"
    folder.mkdir()
    (folder / "trade-order.json").write_text(json.dumps(steps), encoding="utf-8")
    with pytest.raises(ValueError, match="trade-order.json"):
        load_trade_order(tmp_path)


def test_labor_from_calc_already_includes_quantity():
    calc = client.post(
        "/quote/calc",
        json={
            "items": [{"room": "Bếp", "surface": "floor", "work": "tile", "quantity": "40"}],
        },
    )
    assert calc.status_code == 200
    source = calc.json()["lines"][0]
    labor = [r for r in source["resources"] if r["kind"] == "labor"]
    task = planned([line(0, code=source["norm_code"], labor=labor)])["tasks"][0]
    assert Decimal(task["labor_cong"]) == Decimal("6.8")
    assert task["work_days"] == 4


def test_only_one_tile_and_only_labor_cong(tt38):
    result = planned(
        [
            line(
                7,
                code=tt38["op"],
                labor=[
                    {"kind": "labor", "unit": "công", "quantity": "4.1"},
                    {"unit": "cong", "quantity": "2.7"},
                    {"unit": "giờ", "quantity": "50"},
                    {"kind": "machine", "unit": "công", "quantity": "30"},
                    {"kind": "material", "unit": "cong", "quantity": "10"},
                ],
            )
        ]
    )
    assert result == {
        "tasks": [
            {
                "ref": "line:7",
                "start": MON,
                "end": "2026-12-24",
                "work_days": 4,
                "labor_cong": "6.8",
                "basis": "norm",
            }
        ],
        "end_date": "2026-12-24",
    }


def test_sort_by_step_then_estimate_index_and_round_only_between_steps(tt38):
    lines = [
        line(5, code=tt38["lat"]),
        line(4, code=tt38["op"]),
        line(3, code=tt38["trat"]),
        line(2, code=tt38["op"]),
        line(1, code="BA.14111"),
        line(0, code=tt38["xay"]),
    ]
    tasks = planned(lines)["tasks"]
    assert [t["ref"] for t in tasks] == ["line:0", "line:1", "line:3", "line:2", "line:4", "line:5"]
    assert [t["start"] for t in tasks] == [
        MON,
        "2026-12-22",
        "2026-12-23",
        "2026-12-24",
        "2026-12-24",
        FRI,
    ]


def test_fractional_days_per_step_and_different_crew_sizes():
    tasks = planned([line(i, "0.2") for i in range(10)])["tasks"]
    assert len(tasks) == 10
    assert all(t["start"] == t["end"] == MON and t["work_days"] == 1 for t in tasks)
    # 1/3 + 1/6 + 1/2 = 1, rồi 3/4 + 1/2 tràn sang ngày kế tiếp.
    tasks = planned(
        [
            line(0, workers=3),
            line(1, workers=6),
            line(2),
            line(3, "1.5"),
            line(4),
        ],
        start_date=FRI,
    )["tasks"]
    assert [t["start"] for t in tasks] == [FRI, FRI, FRI, SAT, SAT]
    assert tasks[-1]["end"] == NEXT
    assert tasks[-1]["work_days"] == 2


def test_no_labor_and_manual_days():
    tasks = planned(
        [
            line(0, labor=[]),
            line(1, "0"),
            line(2, labor=[{"unit": "ca", "quantity": "4"}]),
            line(3, "6.8", days=2),
        ]
    )["tasks"]
    for t in tasks[:3]:
        assert t["basis"] == "default" and t["work_days"] == 1
        assert Decimal(t["labor_cong"]) == 0
    assert tasks[-1]["basis"] == "manual"
    assert tasks[-1]["work_days"] == 2 and tasks[-1]["labor_cong"] == "6.8"
    assert tasks[-1]["end"] == FRI


@pytest.mark.parametrize("sunday,first,last", [(False, NEXT, TUE), (True, SUN, NEXT)])
def test_start_sunday(sunday, first, last):
    result = planned([line(0, "4")], start_date=SUN, work_sunday=sunday)
    assert result["tasks"][0]["start"] == first
    assert result["end_date"] == last


@pytest.mark.parametrize(
    "first,wait_start,wait_end,after", [(FRI, SAT, SUN, NEXT), (SAT, SUN, NEXT, TUE)]
)
def test_exact_order_wait_counts_sunday_then_resume(first, wait_start, wait_end, after):
    order = ["line:1", "free:dry", "line:0"]
    result = planned(
        [line(0), line(1, code="AK.84112")], start_date=first, free_tasks=[free()], order=order
    )
    tasks = result["tasks"]
    assert [t["ref"] for t in tasks] == order
    assert tasks[0]["start"] == tasks[0]["end"] == first
    assert tasks[1] == {
        "ref": "free:dry",
        "start": wait_start,
        "end": wait_end,
        "work_days": 2,
        "labor_cong": None,
        "basis": "manual",
    }
    assert tasks[2]["start"] == result["end_date"] == after


def test_free_work_skips_sunday_and_order_restarts_previous_step():
    assert planned([], start_date=SAT, free_tasks=[free("work")])["end_date"] == NEXT
    order = ["line:1", "line:2", "line:0"]
    tasks = planned([line(0), line(1), line(2, code="AK.84112")], order=order)["tasks"]
    assert [t["ref"] for t in tasks] == order
    assert [t["start"] for t in tasks] == [MON, "2026-12-22", "2026-12-23"]


@pytest.mark.parametrize(
    "order",
    [
        [],
        ["line:0"],
        ["line:0", "free:dry", "line:1"],
        ["line:0", "line:0"],
        ["line:0", "free:x"],
    ],
)
def test_bad_order(order):
    assert post_plan([line(0)], free_tasks=[free()], order=order).status_code == 422


@pytest.mark.parametrize(
    "lines,fields",
    [
        ([], {}),
        ([line(0), line(0)], {}),
        ([], {"free_tasks": [free(), free()]}),
        ([line(0)], {"workers": 0}),
        ([line(0)], {"workers": 101}),
        ([line(0, workers=0)], {}),
        ([line(0, workers=101)], {}),
        ([line(0, days=0)], {}),
        ([line(0, days=3651)], {}),
        ([line(0)], {"start_date": "2026-02-29"}),
        ([line(0, "-1")], {}),
        ([line(0, "10000")], {}),
        ([line(0, "5")], {"start_date": "9999-12-31"}),
    ],
)
def test_bad_plan(lines, fields):
    assert post_plan(lines, **fields).status_code == 422


def test_task_limit_counts_both_sources():
    lines = [line(i) for i in range(200)]
    assert post_plan(lines, workers=100).status_code == 200
    assert post_plan(lines, free_tasks=[free()]).status_code == 422


def task(ref, start, end, **fields):
    return {"ref": ref, "start": start, "end": end, **fields}


def post_shift(tasks, **fields):
    body = {"tasks": tasks, "changed_ref": "a", "new_end": NEXT, **fields}
    return client.post("/schedule/shift", json=body)


def test_shift_following_incomplete_work_and_wait_only():
    response = post_shift(
        [
            task("a", MON, FRI),
            task("parallel", MON, NEXT),
            task("same-day", FRI, SAT),
            task("same-day-only", FRI, FRI),
            task("done", SAT, SAT, done=True),
            task("complete", SAT, NEXT, percent="100"),
            task("work", SAT, NEXT, percent="20"),
            task("wait", SAT, SUN, kind="wait"),
            task("wait-sunday", SUN, TUE, kind="wait"),
        ]
    )
    # Thứ Sáu → thứ Hai trễ 2 ngày làm. Chờ giữ độ dài theo lịch.
    assert response.status_code == 200, response.text
    assert response.json()["tasks"] == [
        task("same-day", NEXT, TUE),
        task("work", TUE, WED),
        task("wait", TUE, WED),
        task("wait-sunday", TUE, "2026-12-31"),
    ]


def test_shift_wait_preserves_calendar_length_across_sunday():
    response = post_shift(
        [
            task("a", MON, "2026-12-24"),
            task("dry", FRI, SAT, kind="wait"),
            task("work", FRI, SAT),
        ],
        new_end=FRI,
    )
    assert response.json()["tasks"] == [task("dry", SAT, SUN), task("work", SAT, NEXT)]


def test_shift_sunday_toggle_and_earlier_end():
    tasks = [task("a", FRI, SAT), task("b", NEXT, TUE)]
    for day in [MON, FRI, SAT, SUN]:
        assert post_shift(tasks, new_end=day).json() == {"tasks": []}
    assert post_shift(tasks, new_end=SUN, work_sunday=True).json()["tasks"] == [task("b", TUE, WED)]


@pytest.mark.parametrize(
    "tasks",
    [
        [],
        [task("b", MON, MON)],
        [task("a", MON, SAT)] * 2,
        [task("a", SAT, MON)],
        [task("a", MON, SAT), task("b", NEXT, NEXT, percent=101)],
        [task("a", MON, SAT), task("b", "9999-12-31", "9999-12-31")],
        [task("a", MON, SAT)] + [task(str(i), NEXT, NEXT) for i in range(200)],
    ],
)
def test_bad_shift(tasks):
    assert post_shift(tasks).status_code == 422


def test_internal_key(monkeypatch):
    monkeypatch.setenv("INTERNAL_KEY", "test-key")
    get_settings.cache_clear()
    for path in ["/schedule/plan", "/schedule/shift"]:
        assert client.post(path, json={}).status_code == 401


def test_workday_arithmetic_matches_daily_walk():
    for sunday in [True, False]:
        for weekday in range(7):
            start = date(2024, 2, 26) + timedelta(days=weekday)
            current = start
            for days in range(1, 25):
                current += timedelta(days=1)
                if not sunday and current.weekday() == 6:
                    current += timedelta(days=1)
                assert _advance(start, days, sunday) == current
                assert _work_number(current, sunday) - _work_number(start, sunday) == days
