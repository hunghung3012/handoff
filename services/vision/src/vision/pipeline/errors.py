"""Lỗi của pipeline đo không cần torch để import (main.py dùng cả khi MEASURER=mock)."""


class ModelUnavailable(Exception):  # không phải RuntimeError: measure_pair đổi RuntimeError thành lỗi ảnh (422)
    """Không nạp được trọng số MoGe (chưa tải, mất mạng, sai phiên bản): lỗi phía server, không phải do ảnh."""
