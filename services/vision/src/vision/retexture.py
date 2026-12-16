"""C3: xem trước vật liệu trên ảnh phòng. Đổi cách làm = class mới cùng interface, không sửa API."""

from __future__ import annotations

import base64
from abc import ABC, abstractmethod
from pathlib import Path

from .measure import local_photos
from .models import AppliedSurface, RetextureRequest, RetextureResponse
from .textures import TextureLibrary

# Tên bề mặt API (tiếng Anh, như Surface của gateway) ↔ tên trong pipeline port từ room_measure.
PIPELINE_NAME = {"floor": "san", "wall": "tuong", "ceiling": "tran"}
SURFACE_VI = {"floor": "sàn", "wall": "tường", "ceiling": "trần"}


class RetextureError(ValueError):
    """Ảnh hoặc lựa chọn không dán được (không thấy bề mặt, mẫu sai bề mặt...). API trả 422."""


class Retexturer(ABC):
    def __init__(self, library: TextureLibrary):
        self.library = library

    def check(self, req: RetextureRequest) -> dict[str, object]:
        """Kiểm tra mẫu tồn tại và đúng bề mặt. Trả {surface: Texture}."""
        out = {}
        for surface, tid in req.surfaces.picked().items():
            t = self.library.get(tid)
            if t is None:
                raise RetextureError(f"Không có mẫu bề mặt '{tid}'")
            if surface not in t.surfaces:
                raise RetextureError(f"Mẫu {tid} ({t.name}) không dùng cho {SURFACE_VI[surface]}")
            out[surface] = t
        return out

    @abstractmethod
    def retexture(self, req: RetextureRequest) -> RetextureResponse: ...


class MockRetexturer(Retexturer):
    """Không có MoGe (CI, máy chưa cài extra ml): trả lại ảnh gốc làm cả 'trước' và 'sau'."""

    def retexture(self, req: RetextureRequest) -> RetextureResponse:
        picked = self.check(req)
        with local_photos([req.photo]) as paths:
            data = Path(paths[0]).read_bytes()
        b64 = base64.b64encode(data).decode()
        return RetextureResponse(
            before_jpeg_b64=b64,
            after_jpeg_b64=b64,
            applied=[AppliedSurface(surface=s, texture_id=t.id, coverage_pct=0.0) for s, t in picked.items()],
            mode="mock",
            notes=["Kết quả giả lập (ảnh giữ nguyên). Đặt MEASURER=moge hoặc RETEXTURER=moge để dán thật"],
        )


class MoGeRetexturer(Retexturer):
    """MoGe-2 (dùng chung MoGeInfer + cache với /measure) → mặt phẳng sàn/tường/trần → dán texture đúng tỉ lệ."""

    MIN_COVERAGE_PCT = 0.5

    def __init__(self, library: TextureLibrary, infer=None, geom=None):
        super().__init__(library)
        self._infer, self._geom = infer, geom

    def _deps(self):
        if self._geom is None:
            from .pipeline import room_measure

            self._geom = room_measure
        if self._infer is None:
            from .measure import get_measurer

            self._infer = get_measurer("moge").infer  # 1 model, 1 cache cho cả đo và retexture
        return self._infer, self._geom

    def retexture(self, req: RetextureRequest) -> RetextureResponse:
        import numpy as np
        from PIL import Image

        from .pipeline import retexture_core as core

        picked = self.check(req)
        infer, geom = self._deps()
        with local_photos([req.photo]) as paths:
            try:
                g = infer(paths[0])
                rgb = geom.load_image(paths[0], 1024)
            except OSError as e:
                raise RetextureError(f"Không đọc được ảnh: {e}") from e
        try:
            _room, dbg = geom.measure_from_pointmap(g["points"], g["normal"], g["mask"])
        except RuntimeError as e:
            raise RetextureError(str(e)) from e
        if rgb.shape[:2] != g["points"].shape[:2]:
            raise RetextureError("Kích thước ảnh và kết quả MoGe không khớp")
        surf = core.surfaces({**g, "rgb": rgb}, dbg)
        choice = {}
        for s, t in picked.items():
            tex = np.asarray(Image.open(self.library.image_path(t)).convert("RGB")).astype(np.float32)
            choice[PIPELINE_NAME[s]] = (tex, t.cover_cm)
        img, masks = core.retexture(rgb, surf, choice)

        total = rgb.shape[0] * rgb.shape[1]
        applied, notes = [], []
        for s, t in picked.items():
            m = masks.get(PIPELINE_NAME[s])
            pct = round(float(m.sum()) * 100 / total, 1) if m is not None else 0.0
            if pct < self.MIN_COVERAGE_PCT:
                notes.append(f"Không thấy {SURFACE_VI[s]} trong ảnh, chưa dán {t.name}")
                continue
            applied.append(AppliedSurface(surface=s, texture_id=t.id, coverage_pct=pct))
        if not applied:
            raise RetextureError("Không tìm thấy bề mặt đã chọn trong ảnh. Chụp lùi lại cho thấy sàn, tường, trần.")
        notes.append("Vân vật liệu theo kích thước MoGe (chưa chỉnh thang đo), lệch khoảng 5%. Ảnh chỉ để xem trước.")
        return RetextureResponse(
            before_jpeg_b64=_jpeg_b64(rgb),
            after_jpeg_b64=_jpeg_b64(img),
            width=int(rgb.shape[1]),
            height=int(rgb.shape[0]),
            applied=applied,
            mode="moge",
            notes=notes,
        )


def _jpeg_b64(arr) -> str:
    import io

    from PIL import Image

    buf = io.BytesIO()
    Image.fromarray(arr).save(buf, format="JPEG", quality=90)
    return base64.b64encode(buf.getvalue()).decode()


_retexturers: dict[str, Retexturer] = {}


def get_retexturer(kind: str, library: TextureLibrary) -> Retexturer:
    if kind not in _retexturers:
        if kind == "mock":
            _retexturers[kind] = MockRetexturer(library)
        elif kind == "moge":
            _retexturers[kind] = MoGeRetexturer(library)
        else:
            raise NotImplementedError(f"Không có retexturer '{kind}'")
    return _retexturers[kind]

