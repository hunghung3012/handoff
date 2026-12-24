"""C5 [2]: kiểm tra multipart và lỗi tạo ảnh, không gọi mạng."""

import base64
from email.parser import BytesParser
from email.policy import default
from functools import partial

import httpx
import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from assistant import main
from assistant.config import Settings
from assistant.images import ImageGenError, create_image_generator
from assistant.models import ImageRequest


def photo(data, mime="image/png"):
    return {"data_b64": base64.b64encode(data).decode(), "mime": mime}


@pytest.fixture
def body():
    return {
        "context": {"project_name": "Nhà mẫu"},
        "proposal": [{"room_id": "r1", "surface": "floor", "work": "tile",
                      "resource_id": "tile_floor", "material_id": "g01"}],
        "room_photo": photo(b"room", "image/jpeg"),
        "surfaces": [{"surface": "floor", "material_name": "Gạch G01", "description": "vân đá"}],
        "furniture": {"mode": "keep_some", "keep": ["sofa"]},
    }


@pytest.fixture
def settings(monkeypatch):
    for key in Settings.model_fields:
        monkeypatch.delenv(key.upper(), raising=False)
    s = Settings(_env_file=None, cockpit_api_key="test-cockpit", internal_key="test-internal")
    assert s.image_generator == "placeholder"
    s.image_generator = "cockpit"
    monkeypatch.setattr(main, "get_settings", lambda: s)
    return s


def mock_http(monkeypatch, handler):
    transport = httpx.MockTransport(handler)
    monkeypatch.setattr(httpx, "Client", partial(httpx.Client, transport=transport))


def multipart(request):
    """C5 [2]: đọc từng phần theo thứ tự, giữ cả các file trùng tên trường."""
    header = f"Content-Type: {request.headers['content-type']}\r\n\r\n".encode()
    message = BytesParser(policy=default).parsebytes(header + request.content)
    assert message.get_content_type() == "multipart/form-data"
    fields, files = {}, []
    for part in message.iter_parts():
        name = part.get_param("name", header="content-disposition")
        data = part.get_payload(decode=True)
        if part.get_filename():
            files.append((name, part.get_content_type(), data))
        else:
            fields[name] = data.decode()
    return fields, files


@pytest.mark.parametrize("kind", ["cockpit", "bridge"])
def test_image_edit(monkeypatch, settings, body, kind):
    """C5 [2]: kiểm tra từ endpoint đến HTTP, tách khoá và model ảnh khỏi chat."""
    settings.image_generator = kind
    if kind == "cockpit":
        body["surfaces"][0]["swatch"] = photo(b"tile")
        body["surfaces"].append({"surface": "wall", "material_name": "Sơn",
                                 "swatch": photo(b"paint", "image/webp")})
    else:
        settings.image_timeout_s = 95
        body["surfaces"][0]["swatch"] = photo(b"tile")  # bridge chỉ nhận 1 ảnh: ảnh mẫu bị bỏ
    result = photo(b"edited")["data_b64"]

    def handler(request):
        assert request.method == "POST"
        fields, files = multipart(request)
        prompt = fields.pop("prompt")
        assert "Gạch G01" in prompt and "vân đá" in prompt and "sofa" in prompt
        if kind == "cockpit":
            assert str(request.url) == "http://localhost:63888/v1/images/edits"
            assert request.headers["authorization"] == "Bearer test-cockpit"
            assert request.extensions["timeout"]["read"] == 180
            assert fields == {"model": "gpt-image-2.5", "size": "auto", "n": "1"}
            assert files == [("image[]", "image/jpeg", b"room"), ("image[]", "image/png", b"tile"),
                             ("image[]", "image/webp", b"paint")]
        else:
            assert str(request.url) == "http://localhost:8004/v1/images/edits"
            assert request.headers["authorization"] == "Bearer test-internal"
            assert request.extensions["timeout"]["read"] == 95
            assert fields == {"model": "gpt-image-2", "size": "auto", "n": "1"}
            assert files == [("image", "image/jpeg", b"room")]
        return httpx.Response(200, json={"data": [{"b64_json": result}]})

    mock_http(monkeypatch, handler)
    response = TestClient(main.app).post("/images/generate", json=body,
                                        headers={"X-Internal-Key": settings.internal_key})
    assert response.status_code == 200
    data = response.json()
    assert data["image_b64"] == result and data["placeholder"] is False
    assert data["generator"] == kind and data["caption"]


@pytest.mark.parametrize(("failure", "code"), [
    (httpx.ConnectError("private"), "unavailable"), (httpx.ReadTimeout("private"), "timeout"),
    (400, "rejected"), (422, "rejected"), (401, "unavailable"), (429, "unavailable"),
    (500, "unavailable"), (504, "timeout"), (408, "timeout"),
    (httpx.Response(200, text="private"), "unavailable"),
    (httpx.Response(200, json={"data": []}), "unavailable"),
    (httpx.Response(200, json={"data": [{"b64_json": "???"}]}), "unavailable"),
])
def test_image_failure_no_fallback(monkeypatch, settings, body, failure, code):
    """C5 [2]: chỉ gửi một lần, không chuyển DeepSeek hoặc bridge, không lộ nội dung lỗi."""
    calls = []

    def handler(request):
        calls.append(str(request.url))
        if isinstance(failure, Exception):
            raise failure
        if isinstance(failure, int):
            return httpx.Response(failure, text="private")
        return failure

    mock_http(monkeypatch, handler)
    with pytest.raises(ImageGenError) as error:
        create_image_generator("cockpit", settings).generate(ImageRequest(**body))
    assert error.value.code == code and "private" not in str(error.value)
    assert calls == ["http://localhost:63888/v1/images/edits"]


@pytest.mark.parametrize(("upstream", "status", "detail"), [
    (503, 503, "không khả dụng"), (504, 504, "quá thời gian"), (400, 422, "từ chối"),
])
def test_image_http_errors(monkeypatch, settings, body, upstream, status, detail):
    """C5 [2]: gateway nhận đúng mã HTTP và lý do tiếng Việt."""
    mock_http(monkeypatch, lambda _: httpx.Response(upstream, text="private"))
    response = TestClient(main.app).post("/images/generate", json=body,
                                        headers={"X-Internal-Key": settings.internal_key})
    assert response.status_code == status and detail in response.json()["detail"]
    assert "private" not in response.text


def test_invalid_inputs_never_sent(monkeypatch, settings, body):
    """C5 [2]: chặn ảnh hỏng, thiếu khoá và chỉ dẫn chưa qua bộ lọc [3b]."""
    mock_http(monkeypatch, lambda _: pytest.fail("Không được gửi yêu cầu"))
    generator = create_image_generator("cockpit", settings)
    for fields in ({"room_photo": None}, {"room_photo": {"mime": "image/png", "data_b64": "!"}},
                   {"base_image": photo(b"last"), "changes": [{"target": "wall", "action": "change"}]}):
        with pytest.raises(ImageGenError) as error:
            generator.generate(ImageRequest(**(body | fields)))
        assert error.value.code == "rejected"
    settings.cockpit_api_key = ""
    with pytest.raises(ImageGenError) as error:
        create_image_generator("cockpit", settings).generate(ImageRequest(**body))
    assert error.value.code == "unavailable"


@pytest.mark.parametrize("changes", [
    [{"target": "unknown", "action": "remove"}], [{"target": "floor", "action": "draw"}],
    [{"target": "wall", "action": "change", "value": "x" * 61}],
    [{"target": "furniture", "action": "keep"}] * 7,
])
def test_change_schema(body, changes):
    """C5 [2]: giữ đúng cấu trúc và giới hạn của chỉ dẫn chỉnh phòng."""
    with pytest.raises(ValidationError):
        ImageRequest(**body, changes=changes)
