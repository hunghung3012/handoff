"""C6 [5b]: đọc ảnh chụp bảng giá thành bảng nháp."""

import pytest
from fastapi.testclient import TestClient

from assistant import main
from assistant.image_table import ReadImageRequest, read_image_table
from assistant.llm.base import Completion, LLMError, ToolCall
from assistant.llm.fake import FakeProvider

PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP4z8DwHwAFAAIBpdXkXwAAAABJRU5ErkJggg=="


def table(**args):
    return Completion(None, [ToolCall("table", args)])


def test_reads_rows_and_keeps_only_real_uncertain_cells():
    llm = FakeProvider([table(
        rows=[["Tên hàng", "ĐVT", "Đơn giá"], [], ["Gạch 60x60", "m2", "185.000"], ["Keo", None, "12500"]],
        uncertain=[{"row": 2, "col": 2}, {"row": 9, "col": 0}, {"row": 0, "col": 7}, "x"],
    )])
    r = read_image_table(llm, ReadImageRequest(filename="bg.jpg", image_b64=PNG))
    s = r.sheets[0]
    assert r.kind == "image" and s.name == "Ảnh"
    assert s.rows == [["Tên hàng", "ĐVT", "Đơn giá"], ["Gạch 60x60", "m2", "185.000"], ["Keo", "", "12500"]]
    assert s.row_numbers == [1, 2, 3]
    assert s.uncertain == [[1, 2]], "dòng trống bị bỏ thì chỉ số ô không chắc dời theo; ô không có thật bị bỏ"
    assert r.model == "fake:fake-1"
    # Ảnh đi kèm tin nhắn gửi model.
    _, msgs, tools = llm.calls[0]
    assert msgs[0].images[0].data_b64 == PNG and [t.name for t in tools] == ["table"]


def test_limits_size_and_no_tool_is_error():
    big = [[str(i)] * 30 for i in range(500)]
    r = read_image_table(FakeProvider([table(rows=big)]), ReadImageRequest(filename="a.png", image_b64=PNG))
    assert r.truncated and len(r.sheets[0].rows) == 400 and len(r.sheets[0].rows[0]) == 20
    with pytest.raises(LLMError):
        read_image_table(FakeProvider([Completion("không đọc được", [])]), ReadImageRequest(filename="a.png", image_b64=PNG))


def test_endpoint(monkeypatch):
    client = TestClient(main.app)
    monkeypatch.setattr(main, "_provider", FakeProvider([table(rows=[["A", "1"]], note="ảnh mờ")]))
    r = client.post("/material-import/read-image", json={"filename": "a.jpg", "mime": "image/jpeg", "image_b64": PNG})
    assert r.status_code == 200 and r.json()["sheets"][0]["rows"] == [["A", "1"]] and r.json()["note"] == "ảnh mờ"

    def boom(*_a):
        raise LLMError("quá tải", retryable=True)

    monkeypatch.setattr(main, "_provider", FakeProvider(boom))
    r = client.post("/material-import/read-image", json={"filename": "a.jpg", "image_b64": PNG})
    assert r.status_code == 503 and "quá tải" in r.json()["detail"]


def test_uncertain_cells_reach_import_prompt():
    from assistant.import_agent import Document, _doc_block

    doc = Document.model_validate({"filename": "chup.jpg", "kind": "image", "sheets": [
        {"name": "Ảnh", "rows": [["Tên", "Giá"], ["Gạch", "18?.000"]], "file_id": "f1", "file_name": "chup.jpg",
         "table_index": 0, "row_numbers": [1, 2], "uncertain": [[1, 1], [9, 9]]}]})
    text = _doc_block(doc)
    assert "CHƯA CHẮC" in text and "R2 cột 1" in text and "R10" not in text
