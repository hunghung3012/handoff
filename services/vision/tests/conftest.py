import pytest

from vision import measure
from vision.config import get_settings


@pytest.fixture(autouse=True)
def _mock_measurer_unless_slow(request, monkeypatch):
    """Máy dev có MEASURER=moge trong .env; test API thường vẫn dùng mock. Test @slow giữ nguyên."""
    if request.node.get_closest_marker("slow"):
        yield
        return
    monkeypatch.setenv("MEASURER", "mock")
    get_settings.cache_clear()
    measure._measurers.clear()
    yield
    get_settings.cache_clear()
    measure._measurers.clear()
