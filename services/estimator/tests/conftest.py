import pytest

from estimator import main
from estimator.config import get_settings


@pytest.fixture(autouse=True)
def _sample_catalog_for_api_tests(request, monkeypatch):
    """Máy dev có CATALOG_SOURCE=db trong .env; test API/công thức vẫn dùng catalog mẫu data/ (số vàng cố định).
    test_catalog_db.py tự mở catalog DB."""
    if request.node.path.name == "test_catalog_db.py":
        yield
        return
    monkeypatch.setenv("CATALOG_SOURCE", "files")
    get_settings.cache_clear()
    main.get_catalog.cache_clear()
    yield
    get_settings.cache_clear()
    main.get_catalog.cache_clear()
