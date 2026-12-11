# Port từ D:\GraduationProject\DATN\room_measure\measure.py (bản 2026-12-07, 30.480 byte).
# GIỮ NGUYÊN thuật toán; chỉ bỏ phần CLI main(). Sửa thuật toán thì sửa cả bản gốc / ghi vào docs.
"""
Đo kích thước phòng (Dài x Rộng x Cao) từ 1 ảnh bằng MoGe-2.

Pipeline:
  1. MoGe-2  -> point map theo mét (H,W,3) + normal + mask  (hệ OpenCV: x phải, y xuống, z tới trước)
  2. RANSAC mặt sàn -> vector "lên" (trọng lực) + chiều cao camera
  3. Histogram điểm mặt ngang phía trên -> trần
  4. Điểm mặt đứng (tường) -> chiếu xuống mặt sàn -> tìm hướng Manhattan (tường vuông góc)
  5. Trên mỗi trục, lấy đỉnh histogram NGOÀI CÙNG của điểm tường = vị trí tường
     (đồ đạc nằm bên trong phòng nên không bị lấy nhầm). Tường không thấy -> đánh dấu "open".
  6. (Tuỳ chọn) chỉnh tỉ lệ nếu biết trước 1 số đo thật (vd. chiều cao trần).

Dùng:
  python measure.py path/to/room.jpg
  python measure.py room.jpg --model Ruicheng/moge-2-vits-normal --known-ceiling 3.0 --debug out.png
"""
from __future__ import annotations

import argparse
import json
import math
import time
from dataclasses import dataclass, asdict, field
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ExifTags

try:  # đọc ảnh .HEIC của iPhone (pip install pillow-heif)
    from pillow_heif import register_heif_opener
    register_heif_opener()
except ImportError:
    pass

# ----------------------------------------------------------------------------- tham số
UP_DOT = 0.85          # |n·up| > ngưỡng  -> mặt ngang (sàn/trần)
WALL_DOT = 0.25        # |n·up| < ngưỡng  -> mặt đứng (tường)
RANSAC_ITERS = 400
RANSAC_THRESH = 0.03   # 3 cm
HIST_BIN = 0.05        # 5 cm
MAX_POINTS = 200_000   # giảm mẫu cho nhanh
DEFAULT_SIDE_ERR = 0.10  # ±10%/cạnh: GIÁ TRỊ TẠM, phải thay bằng số đo từ thực nghiệm của bạn
LOWER_FLOOR_MIN = 0.15   # mặt ngang thấp hơn mặt "sàn" ban đầu > 15 cm → có thể là sàn thật
LOWER_FLOOR_FRAC = 0.05  # và phải có ≥ 5% số điểm của mặt lớn nhất (bỏ nhiễu)
REF_SIDE_ERR = 0.05      # ±5%/cạnh khi có vật tham chiếu: GIÁ TRỊ TẠM, thay bằng kết quả thực nghiệm


@dataclass
class RoomResult:
    width_m: float | None          # cạnh theo trục A
    length_m: float | None         # cạnh theo trục B
    height_m: float | None         # sàn -> trần
    floor_area_m2: float | None
    camera_height_m: float
    walls_seen: dict = field(default_factory=dict)   # {"a_min":bool, "a_max":bool, "b_min":bool, "b_max":bool}
    complete: bool = False          # thấy đủ 4 tường?
    width_is_min: bool = False      # True = cạnh này thiếu tường, chỉ là số TỐI THIỂU (≥)
    length_is_min: bool = False
    summary: str = ""               # chuỗi hiển thị, vd. "≥ 1.90 × 2.80 m, cao 2.33 m"
    references: list = field(default_factory=list)  # vật tham chiếu đã dùng + độ dài model đo được
    scale_factor: float = 1.0       # hệ số chỉnh tỉ lệ đã áp dụng
    area_range_m2: list | None = None
    fov_x_deg: float | None = None
    fov_source: str = "predicted"
    inference_s: float = 0.0
    notes: list = field(default_factory=list)


# ----------------------------------------------------------------------------- tiện ích
def fov_from_exif(path: str | Path) -> float | None:
    """FOV ngang (độ) từ EXIF FocalLengthIn35mmFilm. Trả None nếu không có."""
    try:
        exif = Image.open(path).getexif()
        sub = exif.get_ifd(0x8769)  # Exif IFD
        tags = {ExifTags.TAGS.get(k, k): v for k, v in {**exif, **sub}.items()}
        f35 = tags.get("FocalLengthIn35mmFilm")
        if not f35:
            return None
        from PIL import ImageOps
        w, h = ImageOps.exif_transpose(Image.open(path)).size
        # Tiêu cự "35mm tương đương" quy theo ĐƯỜNG CHÉO khung 36x24 (43.27mm).
        # Quy đổi sang cạnh ngang của ảnh theo đúng tỉ lệ khung hình (4:3, 16:9...).
        diag = math.hypot(36.0, 24.0)
        sensor_w = diag * w / math.hypot(w, h)
        return math.degrees(2 * math.atan(sensor_w / (2 * float(f35))))
    except Exception:
        return None


def load_image(path: str | Path, max_side: int = 1024) -> np.ndarray:
    img = Image.open(path)
    try:  # xoay đúng chiều theo EXIF
        from PIL import ImageOps
        img = ImageOps.exif_transpose(img)
    except Exception:
        pass
    img = img.convert("RGB")
    s = max_side / max(img.size)
    if s < 1:
        img = img.resize((round(img.width * s), round(img.height * s)), Image.LANCZOS)
    return np.asarray(img)


def fit_plane_ransac(pts: np.ndarray, iters=RANSAC_ITERS, thresh=RANSAC_THRESH, rng=None):
    """Trả (n, d, inlier_mask) với n·p + d = 0, |n| = 1."""
    rng = rng or np.random.default_rng(0)
    best, best_cnt = None, -1
    N = len(pts)
    if N < 3:
        raise ValueError("Không đủ điểm để fit mặt phẳng")
    for _ in range(iters):
        a, b, c = pts[rng.choice(N, 3, replace=False)]
        n = np.cross(b - a, c - a)
        norm = np.linalg.norm(n)
        if norm < 1e-8:
            continue
        n /= norm
        d = -n @ a
        cnt = int((np.abs(pts @ n + d) < thresh).sum())
        if cnt > best_cnt:
            best, best_cnt = (n, d), cnt
    n, d = best
    inl = np.abs(pts @ n + d) < thresh
    # tinh chỉnh bằng SVD trên inlier
    q = pts[inl]
    cen = q.mean(0)
    n = np.linalg.svd(q - cen, full_matrices=False)[2][-1]
    d = -n @ cen
    inl = np.abs(pts @ n + d) < thresh
    return n, d, inl


def hist_peaks(values: np.ndarray, bin_w=HIST_BIN, min_frac=0.02, with_counts=False):
    """Các đỉnh histogram có số điểm >= min_frac * tổng. Trả list vị trí (m)
    (hoặc list (vị trí, số điểm) nếu with_counts=True)."""
    if len(values) == 0:
        return []
    lo, hi = np.percentile(values, [0.5, 99.5])
    bins = np.arange(lo - bin_w, hi + 2 * bin_w, bin_w)
    h, edges = np.histogram(values, bins=bins)
    h = np.convolve(h, [1, 2, 1], mode="same") / 4  # làm mượt
    centers = (edges[:-1] + edges[1:]) / 2
    thr = max(min_frac * len(values), 20)
    idx = [i for i in range(1, len(h) - 1) if h[i] >= thr and h[i] >= h[i - 1] and h[i] >= h[i + 1]]

    # Tâm bin bị làm tròn theo bước bin_w (5 cm) → mọi kích thước bị "nhảy bậc" 5 cm.
    # Tinh chỉnh: lấy trung vị các giá trị thật quanh đỉnh (± 1 bin) → độ phân giải dưới 1 cm.
    def refine(c):
        near = values[np.abs(values - c) < bin_w]
        return float(np.median(near)) if len(near) else float(c)
    if with_counts:
        return [(refine(centers[i]), float(h[i])) for i in idx]
    return [refine(centers[i]) for i in idx]


# ----------------------------------------------------------------------------- MoGe
_MODEL_CACHE: dict = {}


def load_model(name="Ruicheng/moge-2-vitl-normal", device=None):
    import torch
    from moge.model.v2 import MoGeModel
    device = device or ("cuda" if torch.cuda.is_available() else "cpu")
    key = (name, device)
    if key not in _MODEL_CACHE:
        _MODEL_CACHE[key] = MoGeModel.from_pretrained(name).to(device).eval()
    return _MODEL_CACHE[key], device


def run_moge(rgb: np.ndarray, model, device, fov_x=None, resolution_level=9):
    import torch
    t = torch.tensor(rgb / 255.0, dtype=torch.float32, device=device).permute(2, 0, 1)
    out = model.infer(t, fov_x=fov_x, resolution_level=resolution_level,
                      use_fp16=(device == "cuda"))
    res = {k: v.cpu().numpy() for k, v in out.items()}
    if "normal" not in res:
        raise RuntimeError("Model không có normal head – hãy dùng bản *-normal (vd. moge-2-vitl-normal)")
    return res


# ----------------------------------------------------------------------------- hình học
def measure_from_pointmap(points, normals, mask, known_ceiling=None, refine_up=True) -> tuple[RoomResult, dict]:
    """Đo 2 lượt. Lượt 1 lấy hướng "lên" = pháp tuyến mặt sàn; nhưng mảng sàn lộ ra thường nhỏ
    (giường, tủ che) nên pháp tuyến lệch 1-3°, làm đường góc tường vẽ bị nghiêng và chiều cao sai.
    Lượt 2: tính lại hướng lên bằng TẤT CẢ mặt phẳng lớn: song song pháp tuyến sàn + trần,
    vuông góc pháp tuyến các bức tường (fit RANSAC từng tường), rồi đo lại với hướng mới."""
    res, dbg = _measure_once(points, normals, mask, known_ceiling)
    if not refine_up:
        return res, dbg
    try:
        up2, info = _refine_up(points, normals, mask, dbg)
    except Exception as e:  # thiếu dữ liệu → giữ kết quả lượt 1
        return res, dbg
    if up2 is None:
        return res, dbg
    res2, dbg2 = _measure_once(points, normals, mask, known_ceiling, up_fixed=up2, floor_ref=info["floor_pts"])
    res2.notes.append(f"Đã hiệu chỉnh hướng thẳng đứng {info['angle']:.1f}° theo sàn + trần + {info['n_walls']} tường")
    dbg2["up_angle_fix"] = info["angle"]
    return res2, dbg2


def _refine_up(points, normals, mask, dbg, max_angle=6.0):
    valid = mask & np.isfinite(points).all(-1) & (np.linalg.norm(normals, axis=-1) > 0.5)
    P = points[valid].astype(np.float64)
    Nn = normals[valid].astype(np.float64)
    rng = np.random.default_rng(1)
    if len(P) > MAX_POINTS:
        idx = rng.choice(len(P), MAX_POINTS, replace=False)
        P, Nn = P[idx], Nn[idx]
    up, d, ceil = dbg["up"], dbg["d"], dbg["ceiling"]
    h = P @ up + d
    horiz = np.abs(Nn @ up) > UP_DOT
    floor_pts = P[horiz & (np.abs(h) < 0.05)]
    if len(floor_pts) < 300:
        return None, None

    def plane(q):
        if len(q) > 30000:
            q = q[rng.choice(len(q), 30000, replace=False)]
        return fit_plane_ransac(q, thresh=0.02, rng=rng)[0]

    hor = [plane(floor_pts)]
    if ceil:
        cp = P[horiz & (np.abs(h - ceil) < 0.1)]
        if len(cp) > 500:
            hor.append(plane(cp))
    ab = np.stack([P @ dbg["e1"], P @ dbg["e2"]], -1) @ dbg["R"].T
    nab = np.stack([Nn @ dbg["e1"], Nn @ dbg["e2"]], -1) @ dbg["R"].T
    walls = []
    for ax, name in ((0, "a"), (1, "b")):
        for side, v in zip(("min", "max"), dbg["raw_bounds"][name]):
            if not dbg["seen"][f"{name}_{side}"]:
                continue
            sel = (np.abs(nab[:, ax]) > 0.8) & (np.abs(ab[:, ax] - v) < 0.1) & (h > 0.3)
            if ceil:
                sel &= h < ceil - 0.1
            if sel.sum() > 500:
                walls.append(plane(P[sel]))
    if not walls:
        return None, None
    # hướng u: song song sàn/trần (u·n lớn), vuông góc tường (u·n = 0)
    M = sum(np.outer(n, n) for n in hor) - sum(np.outer(n, n) for n in walls)
    u = np.linalg.eigh(M)[1][:, -1]
    if u @ up < 0:
        u = -u
    ang = math.degrees(math.acos(min(1.0, abs(float(u @ up)))))
    if ang > max_angle:
        return None, None
    return u, dict(floor_pts=floor_pts, angle=ang, n_walls=len(walls))


def _measure_once(points, normals, mask, known_ceiling=None, up_fixed=None, floor_ref=None) -> tuple[RoomResult, dict]:
    notes = []
    valid = mask & np.isfinite(points).all(-1) & (np.linalg.norm(normals, axis=-1) > 0.5)
    P = points[valid].astype(np.float64)
    Nn = normals[valid].astype(np.float64)
    if len(P) > MAX_POINTS:
        idx = np.random.default_rng(0).choice(len(P), MAX_POINTS, replace=False)
        P, Nn = P[idx], Nn[idx]

    # 1) Sàn: mặt ngang nằm DƯỚI camera (OpenCV: y dương = phía dưới)
    up_guess = np.array([0.0, -1.0, 0.0])
    horiz = np.abs(Nn @ up_guess) > UP_DOT
    floor_cand = P[horiz & (P[:, 1] > 0.2)]
    if len(floor_cand) < 500:
        raise RuntimeError("Không thấy đủ mặt sàn trong ảnh – hãy chụp lùi lại / nghiêng xuống để thấy sàn")
    if up_fixed is not None:  # lượt 2: hướng lên đã hiệu chỉnh, sàn = trung vị độ cao các điểm sàn lượt 1
        n = np.asarray(up_fixed, np.float64)
        d = -float(np.median(floor_ref @ n))
    else:
        n, d, _ = fit_plane_ransac(floor_cand)
    if n @ up_guess < 0:  # cho n hướng lên
        n, d = -n, -d
    # Mặt ngang LỚN NHẤT có thể là mặt giường/nệm (giường che gần hết sàn) chứ không phải sàn.
    # Sàn thật là mặt ngang THẤP NHẤT có đủ điểm → tìm cụm điểm ngang nằm dưới mặt vừa fit, fit lại.
    rel = floor_cand @ n + d
    low = [] if up_fixed is not None else [(p, c) for p, c in hist_peaks(rel, min_frac=0.005, with_counts=True) if p < -LOWER_FLOOR_MIN]
    if low:
        top = float(np.histogram(rel, bins=np.arange(rel.min(), rel.max() + HIST_BIN, HIST_BIN))[0].max())
        low = [(p, c) for p, c in low if c >= max(LOWER_FLOOR_FRAC * top, 100)]
    if low:
        p_low = min(p for p, _ in low)
        sub = floor_cand[np.abs(rel - p_low) < 0.08]
        if len(sub) >= 300:
            n2, d2, _ = fit_plane_ransac(sub)
            if n2 @ up_guess < 0:
                n2, d2 = -n2, -d2
            if n2 @ n > 0.95:  # vẫn song song mặt cũ → chấp nhận
                notes.append(f"Mặt ngang lớn nhất cao {-p_low:.2f} m so với sàn thật (giường/nệm) → đã dùng mặt thấp hơn làm sàn")
                n, d = n2, d2
    up = n
    cam_h = float(d)  # khoảng cách có dấu từ gốc camera tới sàn (n·0 + d)
    height_above_floor = P @ up + d   # độ cao mỗi điểm so với sàn

    # 2) Trần: mặt ngang cao hơn camera
    is_h = np.abs(Nn @ up) > UP_DOT
    ceil_vals = height_above_floor[is_h & (height_above_floor > cam_h + 0.2)]
    ceiling = None
    if len(ceil_vals) > 300:
        pk = hist_peaks(ceil_vals, min_frac=0.05)
        if pk:
            ceiling = max(pk, key=lambda v: (np.abs(ceil_vals - v) < HIST_BIN).sum())
    if ceiling is None:
        notes.append("Không thấy trần trong ảnh → không đo được chiều cao")
    elif ceiling < 1.5:
        notes.append("Trần < 1.5 m: có thể ảnh là bản vẽ/ảnh chụp từ trên xuống")

    # 3) Hệ toạ độ 2D trên mặt sàn
    e1 = np.cross(up, [0.0, 0.0, 1.0])
    if np.linalg.norm(e1) < 1e-6:
        e1 = np.cross(up, [1.0, 0.0, 0.0])
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(up, e1)

    is_wall = (np.abs(Nn @ up) < WALL_DOT) & (height_above_floor > 0.3)
    if ceiling:
        is_wall &= height_above_floor < ceiling - 0.1
    W = P[is_wall]
    WN = Nn[is_wall]
    if len(W) < 500:
        raise RuntimeError("Không thấy đủ tường trong ảnh")
    w2 = np.stack([W @ e1, W @ e2], 1)
    n2 = np.stack([WN @ e1, WN @ e2], 1)
    n2 /= np.linalg.norm(n2, axis=1, keepdims=True) + 1e-9

    # 4) Hướng Manhattan: góc normal tường mod 90°, lấy mode
    ang = np.degrees(np.arctan2(n2[:, 1], n2[:, 0])) % 90.0
    hist, edges = np.histogram(ang, bins=90, range=(0, 90))
    hist = hist + np.roll(hist, 1) + np.roll(hist, -1)  # vòng tròn
    theta = math.radians((edges[np.argmax(hist)] + 0.5))
    R = np.array([[math.cos(theta), math.sin(theta)], [-math.sin(theta), math.cos(theta)]])
    wr = w2 @ R.T
    nr = n2 @ R.T

    # điểm sàn chiếu 2D (để làm biên dự phòng khi thiếu tường)
    is_floor = is_h & (np.abs(height_above_floor) < 0.05)
    F = P[is_floor]
    fr = np.stack([F @ e1, F @ e2], 1) @ R.T if len(F) else np.zeros((0, 2))

    # Chỉ dùng điểm tường ở CAO (> 1.4 m): đồ đạc (sofa, tủ, bàn) thường thấp hơn
    wall_h = height_above_floor[is_wall]
    high = wall_h > min(1.4, 0.55 * ceiling) if ceiling else wall_h > 1.4

    bounds, seen = {}, {}
    for ax, name in ((0, "a"), (1, "b")):
        sel = (np.abs(nr[:, ax]) > 0.9) & high   # tường vuông góc với trục này
        vals = wr[sel, ax]
        pk = hist_peaks(vals, min_frac=0.03, with_counts=True) if len(vals) > 200 else []
        # Bỏ các mảng tường nhỏ (thường là tường phòng bên cạnh nhìn qua cửa / ô trống):
        # chỉ giữ đỉnh có >= 25% số điểm của bức tường lớn nhất trên trục này.
        top = max((c for _, c in pk), default=0)
        peaks = [p for p, c in pk if c >= 0.25 * top]
        fa = fr[:, ax] if len(fr) else np.zeros(0)
        floor_lo, floor_hi = (np.percentile(fa, [1, 99]) if len(fa) > 100 else (None, None))

        # Tường thật là biên của phòng: KHÔNG được có nhiều sàn nằm phía sau nó.
        def beyond(p, side):
            if len(fa) == 0:
                return 0.0
            return float(((fa < p - 0.15) if side == "min" else (fa > p + 0.15)).mean())

        lo_c = [p for p in peaks if beyond(p, "min") < 0.03]
        hi_c = [p for p in peaks if beyond(p, "max") < 0.03]
        lo = min(lo_c) if lo_c else None
        hi = max(hi_c) if hi_c else None
        if lo is not None and hi is not None and hi - lo < 0.8:  # cùng 1 bức tường
            mid = np.median(fa) if len(fa) else 0.0
            if lo > mid:
                lo = None
            else:
                hi = None
        seen[f"{name}_min"] = lo is not None
        seen[f"{name}_max"] = hi is not None
        bounds[name] = [lo, hi]

    # Cạnh thiếu tường → lấy biên XA NHẤT còn nhìn thấy (mép ảnh) làm số TỐI THIỂU.
    # "Phần chắc chắn thuộc phòng" = sàn + các bức tường đã nhận + vị trí người chụp (0,0).
    # Không dùng tường nhìn qua ô trống/cửa (phòng khác) để khỏi đo lố.
    struct = [fr, np.zeros((1, 2))]
    if ceiling:  # trần cũng là của phòng → kéo được tới mép ảnh
        Cp = P[is_h & (np.abs(height_above_floor - ceiling) < 0.1)]
        struct.append(np.stack([Cp @ e1, Cp @ e2], 1) @ R.T)
    for ax, name in ((0, "a"), (1, "b")):
        for v in bounds[name]:
            if v is not None:
                struct.append(wr[np.abs(wr[:, ax] - v) < 0.08])
    S2 = np.concatenate(struct)
    for ax, name in ((0, "a"), (1, "b")):
        lo_vis, hi_vis = np.percentile(S2[:, ax], [0.5, 99.5])
        lo_vis, hi_vis = min(lo_vis, 0.0), max(hi_vis, 0.0)  # người chụp đứng trong phòng
        if bounds[name][0] is None:
            bounds[name][0] = float(lo_vis)
        if bounds[name][1] is None:
            bounds[name][1] = float(hi_vis)
        bounds[name] = tuple(bounds[name])

    def span(b):
        return None if b[0] is None or b[1] is None else float(b[1] - b[0])

    a_len, b_len = span(bounds["a"]), span(bounds["b"])
    complete = all(seen.values())
    if not complete:
        miss = [k for k, v in seen.items() if not v]
        notes.append(f"Tường chưa thấy trong ảnh: {miss} → cạnh đó lấy tới mép ảnh, là số TỐI THIỂU (phòng có thể lớn hơn). "
                     "Chụp thêm 1 ảnh từ góc đối diện để đo đủ.")
    width_min = not (seen["a_min"] and seen["a_max"])
    length_min = not (seen["b_min"] and seen["b_max"])

    # 5) Chỉnh tỉ lệ bằng số đo đã biết
    scale = 1.0
    if known_ceiling and ceiling:
        scale = known_ceiling / ceiling
        notes.append(f"Đã chỉnh tỉ lệ theo trần thật {known_ceiling} m (hệ số {scale:.3f})")

    def sc(v):
        return None if v is None else round(v * scale, 3)

    width, length, height = sc(a_len), sc(b_len), sc(ceiling)
    area = round(width * length, 2) if width and length else None
    e = DEFAULT_SIDE_ERR
    area_rng = [round(area * (1 - e) ** 2, 1), round(area * (1 + e) ** 2, 1)] if area else None
    if area and (width_min or length_min):
        area_rng[1] = None  # chưa biết cận trên

    def fmt(v, is_min):
        return "?" if v is None else (f"≥ {v:.2f}" if is_min else f"{v:.2f}")
    summary = (f"{fmt(width, width_min)} × {fmt(length, length_min)} m"
               + (f", cao {height:.2f} m" if height else "")
               + (f", sàn {'≥ ' if (width_min or length_min) else ''}{area} m²" if area else ""))

    result = RoomResult(width_m=width, length_m=length, height_m=height, floor_area_m2=area,
                        camera_height_m=round(cam_h * scale, 3), walls_seen=seen, complete=complete,
                        width_is_min=width_min, length_is_min=length_min, summary=summary,
                        scale_factor=round(scale, 4), area_range_m2=area_rng, notes=notes)
    debug = dict(wall_2d=wr * scale, floor_2d=fr * scale, bounds={k: (None if v[0] is None else v[0] * scale,
                                                                   None if v[1] is None else v[1] * scale)
                                                               for k, v in bounds.items()}, seen=seen,
                 # hình học để vẽ chú thích lên ảnh (đơn vị CHƯA nhân scale)
                 up=up, d=float(d), e1=e1, e2=e2, R=R, ceiling=ceiling, scale=scale,
                 raw_bounds={k: tuple(v) for k, v in bounds.items()})
    return result, debug


def draw_topdown(debug: dict, path: str, px_per_m=80):
    """Ảnh nhìn từ trên xuống: xám = sàn, xanh = tường, khung đỏ = kết quả."""
    pts = np.concatenate([debug["floor_2d"], debug["wall_2d"]])
    lo, hi = np.percentile(pts, 0.5, axis=0) - 0.5, np.percentile(pts, 99.5, axis=0) + 0.5
    size = ((hi - lo) * px_per_m).astype(int) + 1
    img = np.full((size[1], size[0], 3), 255, np.uint8)

    def to_px(p):
        q = ((p - lo) * px_per_m).astype(int)
        return q[:, 0].clip(0, size[0] - 1), (size[1] - 1 - q[:, 1]).clip(0, size[1] - 1)

    x, y = to_px(debug["floor_2d"]); img[y, x] = (200, 200, 200)
    x, y = to_px(debug["wall_2d"]); img[y, x] = (200, 120, 30)
    (a0, a1), (b0, b1) = debug["bounds"]["a"], debug["bounds"]["b"]
    if None not in (a0, a1, b0, b1):
        c = np.array([[a0, b0], [a1, b0], [a1, b1], [a0, b1]])
        x, y = to_px(c)
        cv2.polylines(img, [np.stack([x, y], 1).astype(np.int32)], True, (0, 0, 255), 2)
    x, y = to_px(np.zeros((1, 2)))  # vị trí camera
    cv2.circle(img, (int(x[0]), int(y[0])), 6, (0, 160, 0), -1)
    cv2.imwrite(path, img)


# ----------------------------------------------------------------------------- vật tham chiếu
def point_at(points, mask, u, v, r=3):
    """Điểm 3D tại toạ độ ảnh CHUẨN HOÁ (u, v ∈ [0,1]) – lấy trung vị vùng lân cận cho bớt nhiễu.
    Nếu điểm rơi vào vùng không hợp lệ (mép vật, cửa sổ...) thì nới rộng vùng tìm."""
    H, W = mask.shape
    x, y = int(round(u * (W - 1))), int(round(v * (H - 1)))
    for rad in (r, 2 * r, 4 * r):
        ys, xs = slice(max(0, y - rad), y + rad + 1), slice(max(0, x - rad), x + rad + 1)
        P = points[ys, xs].reshape(-1, 3)
        ok = mask[ys, xs].reshape(-1) & np.isfinite(P).all(1)
        if ok.sum() >= 3:
            return np.median(P[ok], 0)
    return None


def scale_from_refs(points, mask, refs):
    """refs: list dict {p1:[u,v], p2:[u,v], length_m} (u,v chuẩn hoá 0..1 theo ảnh đã xoay đúng chiều).
    Trả (hệ số tỉ lệ, chi tiết từng vật). Hệ số = trung vị có trọng số (vật dài nặng ký hơn)."""
    ratios, weights, info = [], [], []
    for r in refs:
        a = point_at(points, mask, *r["p1"])
        b = point_at(points, mask, *r["p2"])
        if a is None or b is None:
            info.append({**r, "error": "điểm chạm không có độ sâu hợp lệ"})
            continue
        pred = float(np.linalg.norm(a - b))
        if pred < 0.05:
            info.append({**r, "error": "2 điểm quá gần nhau"})
            continue
        ratios.append(r["length_m"] / pred)
        weights.append(r["length_m"])
        info.append({**r, "model_length_m": round(pred, 3), "ratio": round(r["length_m"] / pred, 4)})
    if not ratios:
        return 1.0, info
    o = np.argsort(ratios)
    rs, ws = np.array(ratios)[o], np.array(weights)[o]
    return float(rs[np.searchsorted(np.cumsum(ws), ws.sum() / 2)]), info


# ----------------------------------------------------------------------------- marker ArUco (giấy in)
ARUCO_DICT = "DICT_4X4_50"


def detect_aruco(path):
    """Tìm marker ArUco trên ảnh GỐC (độ phân giải đầy đủ cho chính xác).
    Trả list {id, corners: 4x2 toạ độ CHUẨN HOÁ 0..1 theo ảnh đã xoay đúng chiều}."""
    from PIL import ImageOps
    img = np.asarray(ImageOps.exif_transpose(Image.open(path)).convert("L"))
    h, w = img.shape
    d = cv2.aruco.getPredefinedDictionary(getattr(cv2.aruco, ARUCO_DICT))
    prm = cv2.aruco.DetectorParameters()
    prm.cornerRefinementMethod = cv2.aruco.CORNER_REFINE_SUBPIX
    corners, ids, _ = cv2.aruco.ArucoDetector(d, prm).detectMarkers(img)
    if ids is None:
        return []
    return [{"id": int(i), "corners": (c.reshape(4, 2) + 0.5) / [w, h]} for i, c in zip(ids.ravel(), corners)]


def scale_from_marker(points, mask, intrinsics, corners, size_m):
    """Hệ số tỉ lệ từ 1 marker cạnh size_m (m).
    Không lấy điểm 3D ngay tại góc marker (dễ nhiễu): fit mặt phẳng từ các điểm BÊN TRONG marker,
    rồi cắt tia camera qua 4 góc với mặt phẳng đó → 4 góc 3D → 4 cạnh. Hệ số = size / cạnh trung bình."""
    H, W = mask.shape
    poly = (np.asarray(corners) * [W, H]).astype(np.float32)
    cen = poly.mean(0)
    inner = (cen + (poly - cen) * 0.8).astype(np.int32)        # bỏ 20% sát mép
    m = np.zeros((H, W), np.uint8)
    cv2.fillPoly(m, [inner], 1)
    sel = m.astype(bool) & mask & np.isfinite(points).all(-1)
    q = points[sel].astype(np.float64)
    if len(q) < 30:
        return None, {"error": "marker quá nhỏ trong ảnh"}
    c0 = q.mean(0)
    n = np.linalg.svd(q - c0, full_matrices=False)[2][-1]
    K = np.asarray(intrinsics, np.float64)
    P = []
    for u, v in corners:
        ray = np.array([(u - K[0, 2]) / K[0, 0], (v - K[1, 2]) / K[1, 1], 1.0])
        t = (n @ c0) / (n @ ray)
        P.append(ray * t)
    P = np.array(P)
    edges = [float(np.linalg.norm(P[i] - P[(i + 1) % 4])) for i in range(4)]
    e = float(np.mean(edges))
    return size_m / e, {"canh_model_m": [round(x, 4) for x in edges], "he_so": round(size_m / e, 4),
                        "lech_canh_%": round((max(edges) - min(edges)) / e * 100, 1)}


def refs_from_pixels(path, refs_px):
    """Đổi refs theo PIXEL ảnh gốc (x1,y1,x2,y2,len) → toạ độ chuẩn hoá."""
    from PIL import ImageOps
    w, h = ImageOps.exif_transpose(Image.open(path)).size
    return [{"p1": [x1 / w, y1 / h], "p2": [x2 / w, y2 / h], "length_m": L}
            for x1, y1, x2, y2, L in refs_px]


# ----------------------------------------------------------------------------- API chính
def measure_image(path, model_name="Ruicheng/moge-2-vitl-normal", known_ceiling=None,
                  fov_x=None, resolution_level=9, max_side=1024, debug_png=None,
                  refs=None) -> RoomResult:
    """refs: vật tham chiếu, list {p1:[u,v], p2:[u,v], length_m} với u,v chuẩn hoá 0..1."""
    rgb = load_image(path, max_side)
    fov_src = "user"
    if fov_x is None:
        fov_x = fov_from_exif(path)
        fov_src = "exif" if fov_x else "predicted"
    model, device = load_model(model_name)
    t0 = time.time()
    out = run_moge(rgb, model, device, fov_x=fov_x, resolution_level=resolution_level)
    dt = time.time() - t0
    if fov_x is None:  # FOV model tự đoán, suy ra từ intrinsics chuẩn hoá (cx = 0.5)
        fx = float(out["intrinsics"][0, 0])
        fov_x = math.degrees(2 * math.atan(0.5 / fx))
    ref_scale, ref_info = 1.0, []
    if refs:
        # Chỉnh tỉ lệ TRƯỚC khi đo: các ngưỡng hình học (3 cm, 1.4 m...) là theo mét thật
        ref_scale, ref_info = scale_from_refs(out["points"], out["mask"], refs)
        out["points"] = out["points"] * ref_scale
    res, dbg = measure_from_pointmap(out["points"], out["normal"], out["mask"], known_ceiling)
    if refs:
        res.scale_factor = round(res.scale_factor * ref_scale, 4)
        res.references = ref_info
        res.notes.append(f"Đã chỉnh tỉ lệ theo {sum('ratio' in i for i in ref_info)} vật tham chiếu "
                         f"(hệ số {ref_scale:.3f}: model đã đo {'nhỏ' if ref_scale > 1 else 'lớn'} hơn thực tế "
                         f"{abs(ref_scale - 1) * 100:.0f}%)")
        if res.area_range_m2:  # đã có số đo thật → thu hẹp khoảng sai số
            e = REF_SIDE_ERR
            lo = round(res.floor_area_m2 * (1 - e) ** 2, 1)
            res.area_range_m2 = [lo, None if res.area_range_m2[1] is None
                                 else round(res.floor_area_m2 * (1 + e) ** 2, 1)]
    res.fov_x_deg, res.fov_source, res.inference_s = round(fov_x, 1), fov_src, round(dt, 2)
    if debug_png:
        draw_topdown(dbg, debug_png)
    return res
