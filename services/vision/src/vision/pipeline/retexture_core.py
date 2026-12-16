# Port từ D:\GraduationProject\DATN\room_measure\retexture.py (bản 2026-11-29).
# GIỮ NGUYÊN thuật toán phân vùng + UV + dán texture. Khác bản gốc:
#   - bỏ CLI main(), get_geometry (dùng MoGeInfer có cache), quote() (tiền chỉ tính ở estimator, AGENTS.md luật 1),
#     phần 3D (material_box, export_3d_all);
#   - retexture() nhận sẵn {bề_mặt: (ảnh texture float32 HxWx3, cover_cm)} thay vì materials.json + thư mục gốc.
# Sửa thuật toán thì sửa cả bản gốc / ghi vào docs/03-services/vision.md.
"""Dán vật liệu thật lên ảnh phòng ĐÚNG TỈ LỆ, không cần AI sinh ảnh.

1. MoGe-2 → point map (mét) + normal; room_measure tìm sàn, trần, các bức tường (hệ Manhattan).
2. Mỗi pixel thuộc sàn / tường / trần có toạ độ thật trên mặt phẳng đó (mét) → toạ độ texture (UV).
   cover_cm = 1 ảnh texture phủ bao nhiêu cm, nên viên gạch 60x60 cm hiện ra đúng 60x60 cm.
3. Giữ ánh sáng ảnh gốc: nhân texture với độ sáng (đã làm mờ) của ảnh gốc.
Đồ đạc không bị dán vì không nằm trên mặt phẳng sàn/tường/trần.
"""

import cv2
import numpy as np

from .room_measure import UP_DOT, WALL_DOT

WALL_TOL = 0.12      # điểm cách mặt phẳng tường < 12 cm → thuộc tường
FLOOR_TOL = 0.06     # cách mặt sàn < 6 cm
CEIL_TOL = 0.10
SS = 2               # siêu lấy mẫu (khử răng cưa vân gạch ở xa)
HOLE_MAX = 0.03      # lỗ nhỏ hơn 3% ảnh nằm GỌN trong bề mặt (đồ treo tường, ổ điện...) → lấp luôn


def surfaces(g, dbg):
    """Trả dict tên_bề_mặt ('san' | 'tuong' | 'tran') -> (mask HxW, U, V), U,V là toạ độ thật (mét)."""
    P, N, M = g["points"], g["normal"], g["mask"]
    valid = M & np.isfinite(P).all(-1) & (np.linalg.norm(N, axis=-1) > 0.5)
    P = np.nan_to_num(P)
    up, d, e1, e2, R = dbg["up"], dbg["d"], dbg["e1"], dbg["e2"], dbg["R"]
    h = P @ up + d                                   # cao so với sàn
    ab = np.stack([P @ e1, P @ e2], -1) @ R.T        # toạ độ trên mặt sàn theo 2 trục tường
    a, b = ab[..., 0], ab[..., 1]
    nu = N @ up
    nab = np.stack([N @ e1, N @ e2], -1) @ R.T
    horiz, vert = np.abs(nu) > UP_DOT, np.abs(nu) < WALL_DOT

    out = {"san": (valid & horiz & (np.abs(h) < FLOOR_TOL), a, b)}
    if dbg["ceiling"]:
        out["tran"] = [valid & horiz & (np.abs(h - dbg["ceiling"]) < CEIL_TOL), a, b]

    wall = np.zeros_like(valid)
    U = np.zeros_like(a)
    for ax, name, other in ((0, "a", b), (1, "b", a)):
        for side, v in zip(("min", "max"), dbg["raw_bounds"][name]):
            if not dbg["seen"][f"{name}_{side}"]:
                continue  # tường không thấy → không dán
            pos = ab[..., ax]
            m = valid & vert & (np.abs(nab[..., ax]) > 0.7) & (np.abs(pos - v) < WALL_TOL) & (h > -0.05)
            if dbg["ceiling"]:
                m &= h < dbg["ceiling"] + 0.05
            wall |= m
            U = np.where(m, other, U)
    out["tuong"] = (wall, U, h)
    if "tran" in out:  # dải sát mép trần (normal bị nhoè ở góc tường-trần) → coi là trần
        out["tran"][0] = out["tran"][0] | (valid & (h > dbg["ceiling"] - 0.25) & ~wall)
    return out


def clean(mask):
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    m = cv2.morphologyEx(mask.astype(np.uint8), cv2.MORPH_OPEN, k)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k)
    H, W = m.shape
    n, lab, st, _ = cv2.connectedComponentsWithStats((1 - m).astype(np.uint8), connectivity=4)
    for i in range(1, n):
        x, y, w, h, area = st[i]
        if area < HOLE_MAX * H * W and x > 0 and y > 0 and x + w < W and y + h < H:
            m[lab == i] = 1
    return m.astype(bool)


def fill_uv(X, known, todo):
    """Nội suy toạ độ UV cho pixel vừa lấp (không có toạ độ tin cậy) từ pixel lân cận."""
    if not todo.any():
        return X
    lo, hi = X[known].min(), X[known].max()
    x8 = np.where(known, (X - lo) / (hi - lo + 1e-9), 0).astype(np.float32)
    r = cv2.inpaint(x8, todo.astype(np.uint8), 5, cv2.INPAINT_TELEA)
    return np.where(todo, r * (hi - lo) + lo, X)


def sample_texture(tex, cover_cm, U, V):
    th, tw = tex.shape[:2]
    mx = (U * 100.0 / cover_cm * tw) % tw
    my = (-V * 100.0 / cover_cm * th) % th       # V hướng lên → ảnh hướng xuống
    return cv2.remap(tex, mx.astype(np.float32), my.astype(np.float32),
                     cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)


def up2(x):
    H, W = x.shape[:2]
    return cv2.resize(x.astype(np.float32), (W * SS, H * SS), interpolation=cv2.INTER_LINEAR)


def shading(rgb, mask):
    """Độ sáng thấp tần của ảnh gốc trong vùng, chuẩn hoá ~1 → giữ bóng đổ/ánh đèn, bỏ hoa văn cũ."""
    L = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY).astype(np.float32)
    m = mask.astype(np.float32)
    sig = max(rgb.shape[:2]) / 40
    num = cv2.GaussianBlur(L * m, (0, 0), sig)
    den = cv2.GaussianBlur(m, (0, 0), sig) + 1e-6
    s = num / den
    ref = np.percentile(s[mask], 90) if mask.any() else 1.0
    return np.clip(s / (ref + 1e-6), 0.35, 1.15)


def retexture(rgb, surf, choice):
    """choice: {'san'|'tuong'|'tran': (texture float32 HxWx3, cover_cm)}. Trả (ảnh uint8, {bề_mặt: mask})."""
    H, W = rgb.shape[:2]
    res = rgb.astype(np.float32)
    masks = {}
    for name, picked in choice.items():
        if not picked or name not in surf:
            continue
        m0, U, V = surf[name]
        m = clean(m0)
        U, V = fill_uv(U, m0, m & ~m0), fill_uv(V, m0, m & ~m0)
        if m.sum() < 100:
            continue
        tex, cover_cm = picked
        t = sample_texture(tex, cover_cm, up2(U), up2(V))
        t = cv2.resize(t, (W, H), interpolation=cv2.INTER_AREA)          # siêu lấy mẫu → khử răng cưa
        t *= shading(rgb, m)[..., None]
        alpha = cv2.GaussianBlur(m.astype(np.float32), (0, 0), 0.8)[..., None]
        res = res * (1 - alpha) + t * alpha
        masks[name] = m
    return np.clip(res, 0, 255).astype(np.uint8), masks
