"""Interface đo phòng. Đổi cách đo = viết class mới cùng interface, không sửa API."""

from __future__ import annotations

import base64
import binascii
import os
import re
import tempfile
import urllib.error
import urllib.request
from abc import ABC, abstractmethod
from contextlib import contextmanager
from pathlib import Path

from .models import MeasureRequest, MeasureResponse


class MeasureError(ValueError):
    """Ảnh không đo được (không thấy sàn/tường, ảnh hỏng...). API trả 422."""


class Measurer(ABC):
    @abstractmethod
    def measure(self, req: MeasureRequest) -> MeasureResponse: ...


class MockMeasurer(Measurer):
    """Trả số của phòng thực nghiệm 'phong2' (2.73 × 2.42 × 2.27 m) để app/gateway làm trước."""

    def measure(self, req: MeasureRequest) -> MeasureResponse:
        length = req.scale.known_length_m if req.scale.known_side == "dai" else None
        return MeasureResponse(
            length_m=round(length or 2.73, 3),
            width_m=2.44,
            height_m=2.30,
            error_pct=1.0,
            mode="mock",
            notes=["Kết quả giả lập. Đặt MEASURER=moge để đo thật"],
        )


_DATA_URL = re.compile(r"^data:[\w/+.-]*;base64,(.*)$", re.DOTALL)


MAX_DOWNLOAD_BYTES = 50 * 1024 * 1024
DOWNLOAD_TIMEOUT_S = 60


def _download(url: str) -> bytes:
    """Tải ảnh gốc từ URL ký (Cloudinary, ADR-0007). Giới hạn dung lượng và thời gian."""
    try:
        with urllib.request.urlopen(url, timeout=DOWNLOAD_TIMEOUT_S) as r:
            data = r.read(MAX_DOWNLOAD_BYTES + 1)
    except (urllib.error.URLError, TimeoutError) as e:
        raise MeasureError(f"Không tải được ảnh: {e}") from e
    if len(data) > MAX_DOWNLOAD_BYTES:
        raise MeasureError("Ảnh quá 50 MB")
    return data


@contextmanager
def local_photos(photos: list[str]):
    """Ảnh có thể là URL http(s) (gateway gửi URL ký), data URL base64 hoặc đường dẫn file
    → luôn trả đường dẫn file (detect_aruco, EXIF cần file gốc). File tạm bị xoá sau khi đo."""
    tmp: list[str] = []

    def save(data: bytes) -> str:
        fd, path = tempfile.mkstemp(prefix="handoff-", suffix=_ext(data))
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        tmp.append(path)
        return path

    try:
        paths = []
        for i, p in enumerate(photos):
            if p.startswith(("https://", "http://")):
                paths.append(save(_download(p)))
                continue
            m = _DATA_URL.match(p)
            if not m:
                if not Path(p).is_file():
                    raise MeasureError(f"Không thấy file ảnh: {p}")
                paths.append(p)
                continue
            try:
                data = base64.b64decode(m.group(1), validate=True)
            except binascii.Error as e:
                raise MeasureError(f"Ảnh {i + 1}: base64 hỏng") from e
            paths.append(save(data))
        yield paths
    finally:
        for t in tmp:
            Path(t).unlink(missing_ok=True)


def _ext(data: bytes) -> str:
    if data[:3] == b"\xff\xd8\xff":
        return ".jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return ".png"
    if data[4:12] in (b"ftypheic", b"ftypheix", b"ftypmif1", b"ftyphevc", b"ftypmsf1"):
        return ".heic"
    return ".img"


class MoGeMeasurer(Measurer):
    """Đo thật: MoGe-2 cho từng ảnh → ghép cặp vuông góc → chỉnh tỉ lệ theo marker / cạnh đã biết.
    Thuật toán ở pipeline/ (port nguyên từ room_measure). Model nạp lần đầu gọi, giữ trong process."""

    # Sai số ±%/cạnh khi có thang đo. Thực nghiệm phong2 (marker/biết dài): < 2%. GIÁ TRỊ TẠM,
    # cập nhật khi có thêm phòng thử.
    ERROR_PCT_WITH_SCALE = 2.0
    ERROR_PCT_NO_SCALE = 10.0

    def __init__(self, model_name: str, cache_dir: Path | None, infer=None, geom=None, revision: str | None = None):
        if geom is None:
            from .pipeline import room_measure as geom
        if infer is None:
            from .pipeline.moge_infer import MoGeInfer

            infer = MoGeInfer(model_name, cache_dir, revision=revision)
        self.geom, self.infer = geom, infer

    def measure(self, req: MeasureRequest) -> MeasureResponse:
        from .pipeline.pairs import PairInput, measure_pair

        s = req.scale
        known = (s.known_side, s.known_length_m) if s.known_length_m else None
        with local_photos(req.photos) as paths:
            try:
                r = measure_pair(
                    PairInput(paths[0], "ảnh 1"),
                    PairInput(paths[1], "ảnh 2"),
                    self.infer,
                    self.geom,
                    marker_m=s.marker_mm / 1000 if s.marker_mm else None,
                    known=known,
                )
            except RuntimeError as e:
                raise MeasureError(str(e)) from e
        if r.height_m is None:
            raise MeasureError("Không thấy trần trong cả 2 ảnh → không đo được chiều cao. Chụp lùi lại.")
        notes = list(r.notes)
        if s.marker_mm and (r.scale_how is None or "marker" not in r.scale_how):
            notes.insert(0, "Không tìm thấy marker trong ảnh nào" + (", đã dùng cạnh đã biết" if known else ""))
        return MeasureResponse(
            length_m=r.length_m,
            width_m=r.width_m,
            height_m=r.height_m,
            error_pct=self.ERROR_PCT_WITH_SCALE if r.scale_how else self.ERROR_PCT_NO_SCALE,
            mode="moge",
            scale_how=r.scale_how,
            notes=notes,
        )


_measurers: dict[str, Measurer] = {}


def get_measurer(kind: str) -> Measurer:
    if kind not in _measurers:
        if kind == "mock":
            _measurers[kind] = MockMeasurer()
        elif kind == "moge":
            from .config import get_settings

            st = get_settings()
            _measurers[kind] = MoGeMeasurer(
                st.moge_model, Path(st.moge_cache_dir) if st.moge_cache_dir else None, revision=st.moge_revision
            )
        else:
            raise NotImplementedError(f"Không có measurer '{kind}'")
    return _measurers[kind]
