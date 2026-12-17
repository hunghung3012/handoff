"""B6 đánh giá tình trạng tường từ 1 ảnh (bản thử nghiệm độc lập, chưa gắn dự án).

Model: ViT-B/16 phân 8 lớp khuyết tật, train trên BD3 + MBDD2025 (docs/03-services/wall-condition-model.md).
Interface `WallAssessor`: đổi model = viết class mới cùng interface, không sửa API.

Ảnh dự án thường chụp cả mảng tường, còn ảnh train là ảnh cận một chỗ lỗi. Vì vậy ngoài nhãn cho cả ảnh,
ảnh được chia lưới `grid × grid` ô và phân loại từng ô, để thợ thấy chỗ nào nghi có lỗi.
Kết quả chỉ là gợi ý: thợ phải xác nhận trước khi dùng (AGENTS.md luật 5).
"""

from __future__ import annotations

import hashlib
import threading
from abc import ABC, abstractmethod
from collections.abc import Callable, Sequence
from pathlib import Path

from .measure import MeasureError, local_photos
from .models import (
    WallClassProb,
    WallConditionRequest,
    WallConditionResponse,
    WallFinding,
    WallTile,
)
from .pipeline.errors import ModelUnavailable

# Nhãn model (đúng thứ tự đầu ra của checkpoint) → tên tiếng Việt hiện cho thợ.
LABELS_VI: dict[str, str] = {
    "Algae": "Rêu, tảo, nấm mốc",
    "Dampness": "Ẩm, thấm nước",
    "Major_Crack": "Nứt lớn",
    "Minor_Crack": "Nứt nhỏ (nứt chân chim)",
    "Normal": "Bình thường",
    "Peeling": "Bong tróc sơn",
    "Spalling": "Bong vỡ lớp vữa, bê tông",
    "Stain": "Ố bẩn, loang màu",
}
NORMAL = "Normal"
# Dưới ngưỡng này coi là "không chắc": không đưa vào danh sách lỗi, app hiện để thợ tự xem.
# GIÁ TRỊ TẠM, chưa hiệu chỉnh trên ảnh công trình thật (xem doc model, mục Hạn chế).
MIN_CONFIDENCE = 0.6
TOP_K = 3
# Tiền xử lý giống lúc train (notebook bd3-train, cell 4 + cell 5): ảnh được ép về 512×512 khi chia tập,
# rồi Resize(256) → CenterCrop(224) → chuẩn hoá ImageNet.
TRAIN_SQUARE = 512
RESIZE = 256
CROP = 224


class WallConditionError(MeasureError):
    """Ảnh không đánh giá được (hỏng, không tải được). API trả 422."""


class WallAssessor(ABC):
    @abstractmethod
    def assess(self, req: WallConditionRequest) -> WallConditionResponse: ...


# ----------------------------------------------------------------------------- phần thuần (test không cần torch)
def tile_boxes(width: int, height: int, grid: int) -> list[tuple[int, int, tuple[int, int, int, int]]]:
    """Chia ảnh thành grid × grid ô phủ kín ảnh. Trả (hàng, cột, (x0, y0, x1, y1) theo pixel)."""
    if grid < 1:
        raise ValueError("grid phải ≥ 1")
    xs = [round(width * i / grid) for i in range(grid + 1)]
    ys = [round(height * i / grid) for i in range(grid + 1)]
    return [(r, c, (xs[c], ys[r], xs[c + 1], ys[r + 1])) for r in range(grid) for c in range(grid)]


def _top(probs: Sequence[float], names: Sequence[str], k: int = TOP_K) -> list[WallClassProb]:
    order = sorted(range(len(names)), key=lambda i: probs[i], reverse=True)[:k]
    return [WallClassProb(label=names[i], label_vi=LABELS_VI.get(names[i], names[i]), p=round(probs[i], 4)) for i in order]


def build_response(
    *,
    width: int,
    height: int,
    grid: int,
    names: Sequence[str],
    overall_probs: Sequence[float],
    tile_probs: Sequence[Sequence[float]],
    mode: str,
    model: str | None,
) -> WallConditionResponse:
    """Gộp xác suất của cả ảnh và từng ô thành kết quả cho app. Không quyết định thay thợ."""
    if len(names) != len(overall_probs):
        raise ValueError("số lớp không khớp xác suất")
    boxes = tile_boxes(width, height, grid) if grid > 1 else []
    if len(boxes) != len(tile_probs):
        raise ValueError("số ô không khớp xác suất")

    overall = _top(overall_probs, names)
    tiles: list[WallTile] = []
    for (r, c, (x0, y0, x1, y1)), probs in zip(boxes, tile_probs, strict=True):
        best = _top(probs, names, 1)[0]
        tiles.append(
            WallTile(
                row=r,
                col=c,
                box=[round(x0 / width, 4), round(y0 / height, 4), round(x1 / width, 4), round(y1 / height, 4)],
                label=best.label,
                label_vi=best.label_vi,
                confidence=best.p,
                uncertain=best.p < MIN_CONFIDENCE,
            )
        )

    # Lỗi = nhãn khác "Bình thường", đủ tin cậy, ở cả ảnh hoặc ở ít nhất 1 ô.
    found: dict[str, WallFinding] = {}

    def add(label: str, conf: float, tile: tuple[int, int] | None) -> None:
        if label == NORMAL or conf < MIN_CONFIDENCE:
            return
        f = found.setdefault(label, WallFinding(label=label, label_vi=LABELS_VI.get(label, label), max_confidence=0.0))
        f.max_confidence = max(f.max_confidence, conf)
        if tile is None:
            f.whole_image = True
        else:
            f.tiles.append([tile[0], tile[1]])

    add(overall[0].label, overall[0].p, None)
    for t in tiles:
        add(t.label, t.confidence, (t.row, t.col))
    findings = sorted(found.values(), key=lambda f: f.max_confidence, reverse=True)

    notes = ["Kết quả là gợi ý của model, thợ cần xem lại ảnh và xác nhận trước khi dùng."]
    if overall[0].p < MIN_CONFIDENCE:
        notes.append(f"Model không chắc về cả ảnh (dưới {MIN_CONFIDENCE:.0%}). Nên chụp cận vào chỗ nghi có lỗi.")
    return WallConditionResponse(
        mode=mode,
        model=model,
        width=width,
        height=height,
        grid=grid,
        overall=overall,
        overall_uncertain=overall[0].p < MIN_CONFIDENCE,
        tiles=tiles,
        findings=findings,
        notes=notes,
    )


# ----------------------------------------------------------------------------- mock (CI, máy không có torch)
class MockWallAssessor(WallAssessor):
    """Kết quả cố định (nứt nhỏ ở ô giữa) để gateway/app làm trước khi có model."""

    NAMES = tuple(LABELS_VI)

    def assess(self, req: WallConditionRequest) -> WallConditionResponse:
        def one_hot(label: str, p: float) -> list[float]:
            rest = (1 - p) / (len(self.NAMES) - 1)
            return [p if n == label else rest for n in self.NAMES]

        boxes = tile_boxes(1000, 1000, req.grid) if req.grid > 1 else []
        mid = (req.grid // 2, req.grid // 2)
        tiles = [one_hot("Minor_Crack", 0.82) if (r, c) == mid else one_hot(NORMAL, 0.9) for r, c, _ in boxes]
        res = build_response(
            width=1000,
            height=1000,
            grid=req.grid,
            names=self.NAMES,
            overall_probs=one_hot("Minor_Crack", 0.71),
            tile_probs=tiles,
            mode="mock",
            model=None,
        )
        res.notes.insert(0, "Kết quả giả lập. Đặt WALL_ASSESSOR=vit để chạy model thật")
        return res


# ----------------------------------------------------------------------------- model thật (cần extra ml)
Classifier = Callable[[list], list[list[float]]]  # danh sách ảnh PIL → xác suất từng lớp


class VitClassifier:
    """Nạp checkpoint ViT-B/16 một lần, giữ trong process. Khoá 1 luồng (CPU, tránh nạp 2 lần)."""

    def __init__(self, model_path: Path, sha256: str | None):
        self.model_path, self.sha256 = model_path, (sha256 or "").lower() or None
        self._lock = threading.Lock()
        self._model = None
        self._tf = None
        self.class_names: list[str] = []
        self.arch = "vit_b_16"

    def _load(self) -> None:
        if self._model is not None:
            return
        if not self.model_path.is_file():
            raise ModelUnavailable(
                f"Không thấy trọng số model tường: {self.model_path}. Xem services/vision/models/wall_quality/README.md"
            )
        if self.sha256:
            h = hashlib.sha256()
            with self.model_path.open("rb") as f:
                for chunk in iter(lambda: f.read(1 << 20), b""):
                    h.update(chunk)
            if h.hexdigest() != self.sha256:
                raise ModelUnavailable(f"Trọng số model tường sai phiên bản (sha256 {h.hexdigest()[:12]}…), cần {self.sha256[:12]}…")
        try:
            import torch
            from torch import nn
            from torchvision import models, transforms
        except ImportError as e:  # máy chưa uv sync --extra ml
            raise ModelUnavailable("Thiếu torch/torchvision: chạy uv sync --extra ml") from e

        ckpt = torch.load(self.model_path, map_location="cpu", weights_only=True)
        if ckpt.get("arch") != "vit_b_16":
            raise ModelUnavailable(f"Checkpoint kiến trúc '{ckpt.get('arch')}', code chỉ hỗ trợ vit_b_16")
        names = list(ckpt["class_names"])
        unknown = set(names) - set(LABELS_VI)
        if unknown:
            raise ModelUnavailable(f"Checkpoint có lớp chưa có tên tiếng Việt: {sorted(unknown)}")
        model = models.vit_b_16(weights=None)
        model.heads.head = nn.Linear(model.heads.head.in_features, len(names))
        model.load_state_dict(ckpt["model_state_dict"], strict=True)
        model.eval()
        self._tf = transforms.Compose(
            [
                transforms.Resize(RESIZE),
                transforms.CenterCrop(CROP),
                transforms.ToTensor(),
                transforms.Normalize(ckpt["mean"], ckpt["std"]),
            ]
        )
        self.class_names, self._model, self._torch = names, model, torch

    def __call__(self, images: list) -> list[list[float]]:
        from PIL import Image

        with self._lock:
            self._load()
            torch = self._torch
            batch = torch.stack(
                [self._tf(im.resize((TRAIN_SQUARE, TRAIN_SQUARE), Image.BICUBIC)) for im in images]
            )
            with torch.inference_mode():
                return self._model(batch).softmax(1).tolist()

    def ensure_loaded(self) -> list[str]:
        with self._lock:
            self._load()
        return self.class_names


def open_rgb(path: str):
    """Mở ảnh, xoay theo EXIF (ảnh điện thoại), đổi về RGB. Hỗ trợ HEIC nếu có pillow-heif."""
    from PIL import Image, ImageOps, UnidentifiedImageError

    try:
        import pillow_heif

        pillow_heif.register_heif_opener()
    except ImportError:
        pass
    try:
        with Image.open(path) as im:
            return ImageOps.exif_transpose(im).convert("RGB")
    except (UnidentifiedImageError, OSError) as e:
        raise WallConditionError("Không đọc được ảnh (file hỏng hoặc không phải ảnh)") from e


class VitWallAssessor(WallAssessor):
    def __init__(self, classifier: VitClassifier):
        self.classifier = classifier

    def assess(self, req: WallConditionRequest) -> WallConditionResponse:
        names = self.classifier.ensure_loaded()  # thiếu model/torch → 503 trước khi đụng tới ảnh
        with local_photos([req.photo]) as (path,):
            im = open_rgb(path)
        w, h = im.size
        crops = [im.crop(box) for _, _, box in tile_boxes(w, h, req.grid)] if req.grid > 1 else []
        probs = self.classifier([im, *crops])
        return build_response(
            width=w,
            height=h,
            grid=req.grid,
            names=names,
            overall_probs=probs[0],
            tile_probs=probs[1:],
            mode="vit",
            model=f"{self.classifier.arch}@{(self.classifier.sha256 or 'unpinned')[:12]}",
        )


_assessors: dict[str, WallAssessor] = {}


def get_wall_assessor(kind: str) -> WallAssessor:
    if kind not in _assessors:
        if kind == "mock":
            _assessors[kind] = MockWallAssessor()
        elif kind == "vit":
            from .config import get_settings

            st = get_settings()
            _assessors[kind] = VitWallAssessor(VitClassifier(Path(st.wall_model_path), st.wall_model_sha256))
        else:
            raise NotImplementedError(f"Không có wall assessor '{kind}'")
    return _assessors[kind]
