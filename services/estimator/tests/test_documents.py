"""PDF báo giá / hợp đồng / biên bản: dựng được, có font tiếng Việt nhúng, có nội dung chính."""

import io

import pdfplumber
from fastapi.testclient import TestClient
from pypdf import PdfReader

from estimator.main import app

client = TestClient(app)

PARTIES = {
    "project": {"name": "Nhà anh An – phòng ngủ", "address": "Cầu Giấy, Hà Nội"},
    "contractor": {"name": "Hoàn thiện Thợ Giỏi", "representative": "Nguyễn Văn Thợ", "tax_code": "0101234567",
                   "address": "Hà Đông, Hà Nội"},
    "client": {"name": "Anh An", "phone": "+84901234567"},
}
M3 = {"min": 1, "median": 2, "max": 3}
QUOTE = {
    "version": 2, "status": "approved", "price_tier": "median", "amount_vnd": 6629521,
    "totals": {"pre_tax": {"min": 1, "median": 6026837, "max": 3}, "vat": {"min": 1, "median": 602684, "max": 3},
               "total": M3},
    "lines": [{"room": "Phòng ngủ", "surface": "floor", "work": "tile", "norm_code": "AK.51280",
               "norm_name": "Lát nền gạch ≤ 0,36 m²", "quantity": "6.61", "unit": "m2"}],
    "terms": {"payment_plan": [{"name": "Đặt cọc khi ký", "percent": 30}, {"name": "Còn lại", "percent": 70}],
              "warranty_months": 12, "valid_days": 15, "exclusions": "Không gồm điện nước", "notes": ""},
    "warnings": ["Đơn giá tạm 'labor_4_0' (chưa có văn bản công bố)"],
    "sent_at": "2026-12-12T01:00:00.000Z", "valid_until": "2026-12-27T01:00:00.000Z",
    "approved_at": "2026-12-12T02:00:00.000Z", "snapshot_hash": "a" * 64,
}


def text_of(pdf: bytes) -> str:
    r = PdfReader(io.BytesIO(pdf))
    return "\n".join(p.extract_text() for p in r.pages)


def fonts_of(pdf: bytes) -> set[str]:
    r = PdfReader(io.BytesIO(pdf))
    out = set()
    for p in r.pages:
        for f in (p["/Resources"].get("/Font") or {}).values():
            out.add(str(f.get_object()["/BaseFont"]))
    return out


def test_quote_pdf():
    r = client.post("/documents/quote", json={**PARTIES, "quote": QUOTE})
    assert r.status_code == 200 and r.headers["content-type"] == "application/pdf"
    t = text_of(r.content)
    assert "BÁO GIÁ THI CÔNG HOÀN THIỆN" in t and "6.629.521 đ" in t and "AK.51280" in t
    assert "Đơn giá tạm" in t and "27/12/2026" in t
    assert "thợ xác nhận thay" not in t
    assert "Hoàn thiện Thợ Giỏi" in t and "MST: 0101234567" in t
    assert any("BeVietnamPro" in f for f in fonts_of(r.content))  # font tiếng Việt được nhúng


def test_on_behalf_pdf():
    """F1 [3]: in ngày đồng ý riêng cho đúng mục, giữ mốc hệ thống."""
    confirmation = {"confirmed_on": "2026-12-09"}
    quote = {**QUOTE, "on_behalf": confirmation}
    result = client.post("/documents/quote", json={**PARTIES, "quote": quote})
    text = " ".join(text_of(result.content).split())
    assert "Ghi nhận duyệt ngày 12/12/2026 (thợ xác nhận thay, khách đồng ý ngày 09/12/2026)" in text
    assert QUOTE["snapshot_hash"] in text.replace(" ", "")

    contract = {**PARTIES, "quote": quote,
                "contract": {"signed_at": QUOTE["approved_at"], "amount_vnd": 6629521,
                             "change_orders_vnd": 0, "total_vnd": 6629521},
                "change_orders": [{"seq": 1, "reason": "Đổi gạch", "delta_vnd": 0,
                                   "on_behalf": {"confirmed_on": "2026-12-10"}}],
                "milestones": [{"seq": 1, "name": "Đặt cọc", "amount_vnd": 1988856, "status": "confirmed",
                                "on_behalf": {"confirmed_on": "2026-12-11"}}]}
    text = " ".join(text_of(client.post("/documents/contract", json=contract).content).split())
    assert text.count("thợ xác nhận thay") == 3
    assert "Đổi gạch (thợ xác nhận thay, khách đồng ý ngày 10/12/2026)" in text
    assert "Đặt cọc (thợ xác nhận thay, khách đồng ý ngày 11/12/2026)" in text

    handover = {**PARTIES, "status": "warranty", "handed_over_at": "2026-12-12T04:00:00Z",
                "handover_on_behalf": confirmation, "punch_items": []}
    text = " ".join(text_of(client.post("/documents/acceptance", json=handover).content).split())
    assert "Ngày bàn giao: 12/12/2026 (thợ xác nhận thay, khách đồng ý ngày 09/12/2026)" in text


def test_contract_pdf_has_schedule_and_change_orders():
    body = {**PARTIES, "quote": QUOTE,
            "contract": {"signed_at": "2026-12-12T02:00:00.000Z", "amount_vnd": 6629521,
                         "change_orders_vnd": 1454440, "total_vnd": 8083961},
            "milestones": [{"seq": 1, "name": "Đặt cọc khi ký", "percent": 30, "amount_vnd": 1988856, "status": "due"}],
            "change_orders": [{"seq": 1, "reason": "Lát thêm ban công", "delta_vnd": 1454440}]}
    r = client.post("/documents/contract", json=body)
    t = text_of(r.content)
    assert "HỢP ĐỒNG THI CÔNG HOÀN THIỆN" in t and "1.988.856 đ" in t and "8.083.961 đ" in t
    assert "Lát thêm ban công" in t and "CHỦ NHÀ" in t


def test_acceptance_pdf():
    body = {**PARTIES, "status": "warranty", "progress_pct": "100.00", "handed_over_at": "2026-12-12T03:00:00.000Z",
            "warranty_until": "2027-12-12T03:00:00.000Z", "contract_total_vnd": 8083961,
            "punch_items": [{"seq": 1, "note": "Sơn loang góc trần", "status": "closed", "fix_note": "Sơn lại"}]}
    t = text_of(client.post("/documents/acceptance", json=body).content)
    assert "BIÊN BẢN NGHIỆM THU" in t and "Sơn loang góc trần" in t and "12/12/2027" in t

def test_logo_download_failure_does_not_block_pdf():
    body = {**PARTIES, "contractor": {**PARTIES["contractor"], "logo_url": "https://127.0.0.1:9/khong-co.png"},
            "quote": QUOTE}
    r = client.post("/documents/quote", json=body)
    assert r.status_code == 200 and "BÁO GIÁ" in text_of(r.content)


def test_quote_pdf_prints_chosen_materials_with_price_source():
    q = {**QUOTE, "lines": [{**QUOTE["lines"][0], "materials": [
        {"name": "Gạch lát ceramic 60*60 cm", "brand": "NPG Hưng Yên", "size_label": "600x600 mm",
         "source": "Công bố giá 03.02/2026/CBGVL-SXD, tr. 65", "custom": False, "verified": True},
        {"name": "Keo dán Viglacera", "source": "Giá thợ nhập: đại lý", "custom": True, "verified": False},
    ]}]}
    r = client.post("/documents/quote", json={**PARTIES, "quote": q})
    assert r.status_code == 200, r.text
    t = " ".join(text_of(r.content).split())
    assert "Vật liệu: Gạch lát ceramic 60*60 cm (NPG Hưng Yên, 600x600 mm)" in t
    assert "nguồn giá: Công bố giá 03.02/2026/CBGVL-SXD, tr. 65" in t
    assert "nguồn giá: Giá thợ nhập: đại lý" in t and "chưa kiểm chứng" not in t


def test_quote_pdf_prints_title_intro_and_schedule():
    """Trường như Proposal của app cũ: tên báo giá, lời giới thiệu, thời gian thi công dự kiến."""
    q = {**QUOTE, "terms": {**QUOTE["terms"], "title": "Sơn lại phòng ngủ", "intro": "Kính gửi anh Nam, em gửi báo giá.",
                            "start_date": "2027-01-05", "end_date": "2027-01-20"}}
    t = text_of(client.post("/documents/quote", json={**PARTIES, "quote": q}).content)
    assert "Sơn lại phòng ngủ" in t and "Kính gửi anh Nam" in t and "05/01/2027 – 20/01/2027" in t


def test_vnd_words():
    from estimator.documents import vnd_words

    assert vnd_words(1500000) == "Một triệu năm trăm nghìn đồng"
    assert vnd_words(1000005) == "Một triệu không trăm linh năm đồng"
    assert vnd_words(1010000) == "Một triệu không trăm mười nghìn đồng"
    assert vnd_words(21) == "Hai mươi mốt đồng"
    assert vnd_words(115) == "Một trăm mười lăm đồng"
    assert vnd_words(2_000_000_000) == "Hai tỷ đồng"
    assert vnd_words(0) == "Không đồng"


def test_receipt_pdf():
    """G4 [6]: biên nhận cũ thiếu method, biên nhận hỗn hợp và biên nhận chỉ có tiền mặt."""
    body = {
        "code": "HD7K2Q9X", "description": "Đợt 2: xong phần sơn phòng khách",
        "requested_vnd": 1500000, "received_vnd": 1600000, "over_vnd": 100000, "over_status": "refunded",
        "over_note": "Đã hoàn tiền mặt", "paid_at": "2026-12-17T02:15:30.000Z", "issued_at": "2026-12-17T02:16:00.000Z",
        "payee_name": "NGUYEN VAN THO", "bank_name": "MB Bank", "account_no": "0123456789",
        "contractor": PARTIES["contractor"],
        "transactions": [
            {"transaction_at": "2026-12-17T02:10:00.000Z", "gateway": "MBBank", "provider": "sepay", "provider_tx_id": "92704",
             "reference_code": "FT24012345678", "content": "HD7K2Q9X chuyen tien", "amount_vnd": 1000000},
            {"transaction_at": "2026-12-17T02:15:30.000Z", "gateway": "MBBank", "provider": "sepay", "provider_tx_id": "92705",
             "reference_code": None, "content": "HD7K2Q9X", "amount_vnd": 600000},
        ],
        "fingerprint": "b" * 64,
    }
    r = client.post("/documents/receipt", json=body)
    assert r.status_code == 200, r.text
    t = text_of(r.content)
    for s in ("BIÊN NHẬN THANH TOÁN", "HD7K2Q9X", "FT24012345678", "17/12/2026 09:15:30", "Số tiền cần chuyển",
              "Số tiền thực nhận (2 lần chuyển)", "1.600.000 VNĐ", "Số tiền chênh lệch", "100.000 VNĐ", "Dư",
              "Một triệu năm trăm nghìn đồng", "Một triệu sáu trăm nghìn đồng", "không thay thế hoá đơn GTGT"):
        assert s in t, s
    cash = {
        "method": "cash", "transaction_at": body["paid_at"], "gateway": "Tiền mặt",
        "provider": "cash", "provider_tx_id": "cash-internal-id",
        "content": "Nhận tại công trình", "amount_vnd": 500000,
    }
    exact = {**body, "received_vnd": 1500000, "over_vnd": 0, "over_status": None, "over_note": None,
             "transactions": [body["transactions"][0], cash]}
    mixed = client.post("/documents/receipt", json=exact)
    assert mixed.status_code == 200, mixed.text
    te = text_of(mixed.content)
    assert "Số tiền chênh lệch 0 VNĐ" in te and "Chênh lệch Đủ" in te
    assert "cash-internal-id" not in te
    with pdfplumber.open(io.BytesIO(mixed.content)) as pdf:
        header, transfer_row, cash_row = pdf.pages[0].extract_tables()[0]
    method = header.index("Hình thức")
    ref = header.index("Mã giao dịch")
    assert transfer_row[method] == "Chuyển khoản" and "FT24012345678" in transfer_row[ref]
    assert cash_row[method] == "Tiền mặt" and cash_row[ref] == "–"
    assert cash_row[header.index("Nội dung")] == cash["content"]

    # G4 [2]: địa điểm nằm dưới ghi chú trong cùng ô, chỉ với tiền mặt.
    located = {**exact, "transactions": [
        {**body["transactions"][0], "location_text": "Hà Nội"},
        {**cash, "content": "Cọc", "location_text": "Ô A & B"},
    ]}
    receipt = client.post("/documents/receipt", json=located)
    assert receipt.status_code == 200, receipt.text
    with pdfplumber.open(io.BytesIO(receipt.content)) as pdf:
        header, transfer_row, cash_row = pdf.pages[0].extract_tables()[0]
    content = header.index("Nội dung")
    assert "Tại:" not in transfer_row[content]
    assert cash_row[content] == "Cọc\nTại: Ô A & B"

    cash_only = {**exact, "contractor": None, "transactions": [{**cash, "amount_vnd": 1500000}]}
    tc = text_of(client.post("/documents/receipt", json=cash_only).content)
    assert "Bên nhận tiền: NGUYEN VAN THO" in tc and "Tiền mặt" in tc
    assert "CHUYỂN KHOẢN" not in tc and "SePay" not in tc and "Tài khoản nhận" not in tc

    short = {**body, "received_vnd": 1000000, "remaining_vnd": 500000, "over_vnd": 0, "over_status": None}
    ts = text_of(client.post("/documents/receipt", json=short).content)
    assert "Số tiền chênh lệch 500.000 VNĐ" in ts and "Chênh lệch Thiếu" in ts
