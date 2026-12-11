# ruff: noqa: C408, RUF015  (giữ nguyên văn các hàm port từ eval_pairs.py)
"""Ghép 2 ảnh VUÔNG GÓC → Dài × Rộng × Cao, có hiệu chỉnh tỉ lệ (marker ArUco hoặc 1 cạnh đã biết).

Port từ D:\\GraduationProject\\DATN\\room_measure\\eval_pairs.py (bản 2026-12-07, 17.729 byte):
fuse_perpendicular, pair_scales và vòng lặp chỉnh tỉ lệ của nhánh --vuong. Giữ nguyên thuật toán;
chỉ bỏ phần vẽ ảnh (annotate) và đổi argparse thành tham số hàm.

Hàm `infer` (chạy MoGe) được truyền vào để test thay bằng point map giả, không cần torch.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Literal

import numpy as np

KnownSide = Literal["dai", "rong", "cao"]


@dataclass
class PairInput:
    path: str
    name: str


@dataclass
class PairResult:
    length_m: float
    width_m: float
    height_m: float | None
    scale_how: str | None
    scales: tuple[float, float]
    notes: list[str] = field(default_factory=list)
    per_image: list[dict] = field(default_factory=list)


# infer(path) -> dict(points, normal, mask, intrinsics)  (point map CHƯA nhân tỉ lệ)
InferFn = Callable[[str], dict]


def measure_one(geom, o: dict, name: str, scale: float = 1.0, marker: dict | None = None) -> dict | None:
    """Như eval_pairs.measure_one nhưng không vẽ ảnh: đo trên point map đã nhân tỉ lệ."""
    pts = o["points"] * scale if scale != 1.0 else o["points"]
    try:
        r, _ = geom.measure_from_pointmap(pts, o["normal"], o["mask"])
    except Exception as e:  # noqa: BLE001  (nguyên bản: không thấy sàn/tường...)
        return {"name": name, "error": str(e)}
    s_marker, m_info = (marker or {}).get("scale"), (marker or {}).get("info")
    return dict(
        name=name, s_marker=s_marker, marker=m_info, scale=scale, h=r.height_m, cam_h=r.camera_height_m,
        sides=[(r.width_m, r.width_is_min), (r.length_m, r.length_is_min)], summary=r.summary,
        notes=r.notes,
    )


def fuse_perpendicular(A, B):
    """Nguyên bản eval_pairs.fuse_perpendicular."""
    fa = [i for i, (v, m) in enumerate(A["sides"]) if v and not m]
    fb = [i for i, (v, m) in enumerate(B["sides"]) if v and not m]
    if not fa or not fb:
        raise RuntimeError(f"{A['name']} hoặc {B['name']} không đo đủ được tường nào")
    ia, ib = fa[0], fb[0]
    x, y = A["sides"][ia][0], B["sides"][ib][0]
    xa_min = B["sides"][1 - ib][0]
    yb_min = A["sides"][1 - ia][0]
    notes = []
    if xa_min and xa_min > x * 1.05:
        notes.append(f"cạnh {x:.2f} của {A['name']} nhỏ hơn số tối thiểu {xa_min:.2f} của {B['name']}")
    if yb_min and yb_min > y * 1.05:
        notes.append(f"cạnh {y:.2f} của {B['name']} nhỏ hơn số tối thiểu {yb_min:.2f} của {A['name']}")
    a_is_long = x >= y
    nm = lambda full_is_long: ("Dài", "Rộng") if full_is_long else ("Rộng", "Dài")
    na = nm(a_is_long)
    nb = nm(not a_is_long)
    names_a = [None, None]
    names_a[ia], names_a[1 - ia] = na
    names_b = [None, None]
    names_b[ib], names_b[1 - ib] = nb
    hs = [s["h"] for s in (A, B) if s["h"]]
    sides = [(max(x, y), False), (min(x, y), False)]
    return dict(sides=sides, cao=float(np.mean(hs)) if hs else None, names_a=tuple(names_a),
                names_b=tuple(names_b), notes=notes)


def pair_scales(A, B, F, use_marker: bool, known: tuple[KnownSide, float] | None):
    """Nguyên bản eval_pairs.pair_scales (a.marker → use_marker, a.biet → known)."""
    hA, hB = A["h"], B["h"]

    def bridge(s_known, h_known, h_other):
        return s_known * h_known / h_other if h_known and h_other else s_known

    if use_marker and (A.get("s_marker") or B.get("s_marker")):
        sA, sB = A.get("s_marker"), B.get("s_marker")
        if sA and sB:
            return sA, sB, "marker trong cả 2 ảnh"
        if sA:
            return sA, bridge(sA, hA, hB), f"marker trong {A['name']}, nối qua trần"
        return bridge(sB, hB, hA), sB, f"marker trong {B['name']}, nối qua trần"
    if known:
        k, v = known
        if k == "cao":
            return (v / hA if hA else 1.0), (v / hB if hB else 1.0), f"biết cao = {v} m"
        long_is_A = F["names_a"][[i for i, (x, m) in enumerate(A["sides"]) if x and not m][0]] == "Dài"
        want_A = (k == "dai") == long_is_A
        X, Y = (A, B) if want_A else (B, A)
        full = [x for x, m in X["sides"] if x and not m][0]
        sX = v / full
        sY = bridge(sX, X["h"], Y["h"])
        sA_, sB_ = (sX, sY) if want_A else (sY, sX)
        return sA_, sB_, f"biết {k} = {v} m, nối qua trần"
    return 1.0, 1.0, None


def measure_pair(
    a: PairInput,
    b: PairInput,
    infer: InferFn,
    geom,
    marker_m: float | None = None,
    known: tuple[KnownSide, float] | None = None,
) -> PairResult:
    """Nhánh --vuong của eval_pairs.main cho đúng 1 cặp ảnh.

    geom: module hình học (pipeline.room_measure) — có measure_from_pointmap, detect_aruco,
    scale_from_marker. Truyền vào để test thay bản giả.
    """
    outs, markers = {}, {}
    for p in (a, b):
        o = infer(p.path)
        outs[p.name] = o
        markers[p.name] = None
        if marker_m:
            for mk in geom.detect_aruco(p.path):
                s, info = geom.scale_from_marker(o["points"], o["mask"], o["intrinsics"], mk["corners"], marker_m)
                if s:
                    info["id"] = mk["id"]
                    markers[p.name] = {"scale": s, "info": info}
                    break

    def one(p: PairInput, scale: float = 1.0):
        r = measure_one(geom, outs[p.name], p.name, scale, markers[p.name])
        if r is None or "error" in r:
            raise RuntimeError(f"Ảnh {p.name}: {r['error'] if r else 'lỗi'}")
        return r

    A, B = one(a), one(b)
    F = fuse_perpendicular(A, B)
    sA, sB, how = pair_scales(A, B, F, bool(marker_m), known)
    if how:
        for _ in range(4):
            A, B = one(a, sA), one(b, sB)
            F = fuse_perpendicular(A, B)
            # Đo lại sau khi đổi tỉ lệ có thể lệch vài cm → chỉnh tiếp tới khi cạnh ĐÃ BIẾT khớp (< 0.5 cm)
            if not known or (marker_m and "marker" in how):
                break
            k, v = known
            got = {"dai": F["sides"][0][0], "rong": F["sides"][1][0], "cao": F["cao"]}[k]
            if not got or abs(got - v) < 0.005:
                break
            sA, sB = sA * v / got, sB * v / got

    notes = list(F["notes"])
    if how is None:
        notes.append("Không có thang đo (marker/cạnh đã biết): MoGe thường lệch +5–7%, cần sửa tay")
    for r in (A, B):
        notes += [f"{r['name']}: {n}" for n in r["notes"]]
    return PairResult(
        length_m=round(F["sides"][0][0], 3),
        width_m=round(F["sides"][1][0], 3),
        height_m=None if F["cao"] is None else round(F["cao"], 3),
        scale_how=how,
        scales=(round(sA, 4), round(sB, 4)),
        notes=notes,
        per_image=[{"name": r["name"], "summary": r["summary"], "marker": r["marker"]} for r in (A, B)],
    )
