"""Interface đo phòng. Đổi cách đo = viết class mới cùng interface, không sửa API."""

from abc import ABC, abstractmethod

from .models import MeasureRequest, MeasureResponse


class Measurer(ABC):
    @abstractmethod
    def measure(self, req: MeasureRequest) -> MeasureResponse: ...


class MockMeasurer(Measurer):
    """Trả số của phòng thực nghiệm 'phong2' (2.73 × 2.42 × 2.27 m) để app/gateway làm trước."""

    def measure(self, req: MeasureRequest) -> MeasureResponse:
        length = req.scale.known_length_m or 2.73
        return MeasureResponse(
            length_m=round(length, 3),
            width_m=2.44,
            height_m=2.30,
            error_pct=1.0,
            mode="mock",
            notes=["Kết quả giả lập. Port MoGe-2 theo docs/03-services/vision.md"],
        )


def get_measurer(kind: str) -> Measurer:
    if kind == "mock":
        return MockMeasurer()
    raise NotImplementedError("MoGeMeasurer chưa port. Xem src/vision/pipeline/README.md")
