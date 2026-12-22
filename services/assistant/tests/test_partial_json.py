"""C5 [2]: ReplyWatcher đọc JSON dở dang của công cụ reply."""

from __future__ import annotations

import json

import pytest

from assistant.llm.partial_json import ReplyWatcher

SAMPLES = [
    {"stage": "review", "message": "Phòng khách dùng gạch **60x60** vân đá.\nWC chống trơn 😀 \"đẹp\"",
     "items": [{"room_id": "r1", "material_id": "m1"}]},
    {"items": [{"room_id": "r1"}], "message": "Danh sách đứng trước lời nhắn: ổn \\ ổn", "stage": "review"},
    {"stage": "gather", "message": "Anh/chị chọn phân khúc nào?",
     "questions": [{"id": "q1", "text": "Phân khúc", "options": ["Trung bình", "Cao"]}]},
    {"stage": "gather", "message": "Chỉ có chữ, \t tab é và \\u."},
]


def feed_all(watcher: ReplyWatcher, pieces: list[str]):
    text, pending = "", []
    for p in pieces:
        r = watcher.feed(p)
        text += r.text
        pending += r.pending
    return text, pending


@pytest.mark.parametrize("sample", SAMPLES)
@pytest.mark.parametrize("ensure_ascii", [False, True])
def test_char_by_char_rebuilds_message(sample, ensure_ascii):
    raw = json.dumps(sample, ensure_ascii=ensure_ascii)
    text, pending = feed_all(ReplyWatcher(), list(raw))
    assert text == sample["message"]
    assert len(pending) == len(set(pending))  # mỗi khối báo 1 lần


@pytest.mark.parametrize("cut", range(1, 60))
def test_any_two_piece_split(cut):
    raw = json.dumps(SAMPLES[0], ensure_ascii=False)
    text, pending = feed_all(ReplyWatcher(), [raw[:cut], raw[cut:]])
    assert text == SAMPLES[0]["message"]
    assert pending == ["materials"]


def test_one_lump_deepseek_style():
    text, pending = feed_all(ReplyWatcher(), [json.dumps(SAMPLES[2], ensure_ascii=False)])
    assert text == SAMPLES[2]["message"] and pending == ["inquiry"]


def test_items_before_message_reports_pending_first():
    raw = json.dumps(SAMPLES[1], ensure_ascii=False)
    w = ReplyWatcher()
    order = []
    for ch in raw:
        r = w.feed(ch)
        order += [("pending", b) for b in r.pending] + ([("text",)] if r.text else [])
    assert order[0] == ("pending", "materials")
    assert w.text == SAMPLES[1]["message"]


def test_never_repeats_sent_text():
    w = ReplyWatcher()
    assert w.feed('{"message":"Xin ch').text == "Xin ch"
    assert w.feed('').text == ""
    assert w.feed('ào"').text == "ào"
    assert w.text == "Xin chào"


def test_garbage_is_ignored():
    w = ReplyWatcher()
    assert w.feed("[").text == "" and w.feed("1,").pending == []


def test_custom_blocks_for_import():
    w = ReplyWatcher({"mapping": "import_table"}, review_block=None)
    _, pending = feed_all(w, list('{"message":"Đã ghép cột","mapping":{"a":"b"},"stage":"review"}'))
    assert pending == ["import_table"]
