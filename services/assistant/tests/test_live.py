"""Gọi LLM thật + catalog thật (estimator đang chạy). uv run pytest -m live -s"""

import os

import pytest

from assistant.config import get_settings

pytestmark = [pytest.mark.live, pytest.mark.skipif(not (os.environ.get("GEMINI_API_KEY") or get_settings().gemini_api_key),
                                                     reason="cần GEMINI_API_KEY")]


def test_live_suggests_real_catalog_products():
    from conftest import CTX

    from assistant.main import advisor
    from assistant.models import ChatRequest

    r = advisor("ha-noi").chat(ChatRequest(context=CTX, text=(
        "Phân khúc trung bình. Phòng khách lát gạch vân đá sáng 60x60. WC lát sàn chống trơn, ốp tường gạch trắng.")))
    print(r.model_dump_json(indent=1))
    assert r.stage in ("review", "gather")
    if r.stage == "review":
        assert r.proposal and all(":" in i.material_id for i in r.proposal)
