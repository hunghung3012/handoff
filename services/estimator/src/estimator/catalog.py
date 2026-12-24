"""Đọc định mức và bảng giá từ file mẫu hoặc catalog Postgres."""

import json
from dataclasses import dataclass, field, replace
from datetime import date
from decimal import Decimal
from functools import lru_cache
from pathlib import Path

from .materials import Category, Material
from .models import DEFAULT_REGION

REGION_NAMES = {"ha-noi": "Hà Nội", "ho-chi-minh": "TP Hồ Chí Minh", "da-nang": "Đà Nẵng", "hai-phong": "Hải Phòng"}


@dataclass(frozen=True)
class WorkItem:
    """C2 [1.5]: một mã có thể chọn trên nhiều bề mặt hoặc nhập tay."""

    code: str
    label: str
    group: str
    kind: str
    unit: str
    surfaces: tuple[str, ...]
    common_rank: int | None
    search: str
    note: str | None


@dataclass(frozen=True)
class TradeOrder:
    """F1 [5]: vị trí thi công tách khỏi thứ tự hiển thị trong danh mục."""

    groups: dict[str, int]
    prefixes: dict[str, int]
    fallback: int

    def step(self, code: str, group: str | None) -> int:
        """F1 [5]: tiền tố cụ thể nhất thắng, kể cả khi bước đó đứng sau."""
        prefix = max((p for p in self.prefixes if code.startswith(p)), key=len, default=None)
        if prefix is not None:
            return self.prefixes[prefix]
        return self.groups.get(group, self.fallback) if group else self.fallback


@lru_cache
def load_trade_order(data_dir: Path) -> TradeOrder:
    """F1 [5]: nạp một lần, chỉ khi lập lịch, dùng cho cả catalog file và DB."""
    path = data_dir / "schedule" / "trade-order.json"
    steps = json.loads(path.read_text(encoding="utf-8"))
    groups: dict[str, int] = {}
    prefixes: dict[str, int] = {}
    for index, step in enumerate(steps):
        for key, mapping in (("groups", groups), ("prefixes", prefixes)):
            for value in step.get(key, []):
                if not value or value in mapping:
                    raise ValueError(f"trade-order.json: {key} trống hoặc lặp {value!r}")
                mapping[value] = index
    fallbacks = [i for i, step in enumerate(steps) if step.get("fallback")]
    if len(fallbacks) != 1:
        raise ValueError("trade-order.json cần đúng một bước cuối phần thô")
    return TradeOrder(groups, prefixes, fallbacks[0])


@dataclass(frozen=True)
class NormResource:
    id: str
    kind: str
    unit: str
    coef: Decimal


@dataclass(frozen=True)
class Norm:
    code: str
    name: str
    unit: str
    verified: bool
    resources: tuple[NormResource, ...]
    other_material_pct: Decimal
    other_machine_pct: Decimal = Decimal(0)
    # False: có tài nguyên trong văn bản chưa ánh xạ được → không dùng để tính (thiếu tiền).
    complete: bool = True
    issues: tuple[str, ...] = ()


@dataclass(frozen=True)
class PriceOrigin:
    """C2 [1.3]: giữ kỳ và nguồn thật của từng đơn giá khi ghép nhiều kỳ."""

    period: str
    basis: str
    borrowed_from: str | None
    note: str
    doc_no: str | None


@dataclass(frozen=True)
class PriceTable:
    region: str
    period: str
    as_of: date
    source: str
    verified: bool
    prices: dict[str, dict[str, Decimal]]
    # Giá từng tài nguyên chưa có nguồn công bố: id → lý do (báo giá phải cảnh báo).
    provisional: dict[str, str] = field(default_factory=dict)
    origins: dict[str, PriceOrigin] = field(default_factory=dict)


class Catalog:
    def __init__(self, data_dir: Path | None = None):
        self.norms: dict[str, Norm] = {}
        self.surface_map: dict[str, str] = {}
        self.work_labels: dict[str, str] = {}
        self.work_groups: dict[str, str] = {}
        self.work_items: dict[str, WorkItem] = {}
        self.resource_categories: dict[str, str | None] = {}
        self.resource_names: dict[str, str] = {}
        self.price_tables: list[PriceTable] = []
        # C1: danh mục vật liệu chọn được (theo thứ tự nhóm) + văn bản nguồn để hiện "Sở XD HN … trang …".
        self.material_categories: dict[str, Category] = {}
        self.materials: dict[str, Material] = {}
        self.documents: dict[str, dict] = {}
        self.source = "files"
        if data_dir is not None:
            self._load(data_dir)

    @classmethod
    def from_db(cls, conn, schema: str = "catalog") -> "Catalog":
        """C2 [1.3–1.5]: đọc catalog, nguồn từng giá và nhóm việc trong Postgres."""
        cat = cls()
        cat.source = "db"
        res: dict[str, list[NormResource]] = {}
        for code, rid, kind, unit, coef in conn.execute(
            f"""SELECT nr.norm_code, nr.resource_id, r.kind, nr.unit, nr.coef
                FROM {schema}.norm_resources nr JOIN {schema}.resources r ON r.id = nr.resource_id
                ORDER BY nr.norm_code, nr.seq"""
        ).fetchall():
            res.setdefault(code, []).append(NormResource(rid, kind, unit, Decimal(coef)))
        for code, name, unit, verified, issues, om, oh in conn.execute(
            f"SELECT code, name, unit, verified, issues, other_material_pct, other_machine_pct FROM {schema}.norms"
        ).fetchall():
            cat.norms[code] = Norm(
                code=code, name=name, unit=unit, verified=verified, resources=tuple(res.get(code, ())),
                other_material_pct=Decimal(om), other_machine_pct=Decimal(oh),
                complete=not any(i.startswith("chưa ánh xạ") for i in issues), issues=tuple(issues),
            )
        for rid, name, cid in conn.execute(f"SELECT id, name, category_id FROM {schema}.resources").fetchall():
            cat.resource_names[rid] = name
            cat.resource_categories[rid] = cid
        cat.work_groups = dict(conn.execute(f"SELECT id, name FROM {schema}.work_groups ORDER BY sort").fetchall())
        for code, label, group, kind, unit, surfaces, rank, search, note in conn.execute(
            f"SELECT norm_code, label, grp, kind, unit, surfaces, common_rank, search, note FROM {schema}.work_items"
        ).fetchall():
            cat.work_items[code] = WorkItem(code, label, group, kind, unit, tuple(surfaces), rank, search, note)
        for surface, work, code, label in conn.execute(
            f"SELECT surface, work, norm_code, label FROM {schema}.works"
        ).fetchall():
            cat.surface_map[f"{surface}:{work}"] = code
            cat.work_labels[f"{surface}:{work}"] = label
        for did, title, doc_no, issued_on, url, region, issuer in conn.execute(
            f"SELECT id, title, doc_no, issued_on, url, region, issuer FROM {schema}.documents"
        ).fetchall():
            cat.documents[did] = {"id": did, "title": title, "doc_no": doc_no,
                                  "issued_on": issued_on.isoformat() if issued_on else None, "url": url,
                                  "region": region, "issuer": issuer}
        for cid, name, rid, unit, sort, keep in conn.execute(
            f"SELECT id, name, resource_id, unit, sort, keep_unit FROM {schema}.material_categories ORDER BY sort"
        ).fetchall():
            cat.material_categories[cid] = Category(id=cid, name=name, unit=unit, match="", sort=sort, resource_id=rid, keep_unit=keep)
        for r in conn.execute(
            f"""SELECT id, category_id, published_price_id, document_id, page, name, brand, spec, size_label, source_unit,
                       source_price, unit, unit_price, conversion, vat_included, verified, issues, source_ref
                FROM {schema}.materials"""
        ).fetchall():
            cat.materials[r[0]] = Material(
                id=r[0], category_id=r[1], published_price_id=r[2], document_id=r[3], page=r[4], name=r[5], brand=r[6],
                spec=r[7], size_label=r[8], source_unit=r[9], source_price=Decimal(r[10]), unit=r[11],
                unit_price=Decimal(r[12]) if r[12] is not None else None, conversion=r[13], vat_included=r[14],
                verified=r[15], issues=tuple(r[16]), source_ref=r[17],
            )
        tables = conn.execute(f"SELECT id, region, period, as_of FROM {schema}.price_tables").fetchall()
        for tid, region, period, as_of in tables:
            prices: dict[str, dict[str, Decimal]] = {}
            provisional: dict[str, str] = {}
            origins = {}
            sources = set()
            for rid, mn, md, mx, basis, borrowed_from, note, doc_no in conn.execute(
                f"""SELECT p.resource_id, p.min, p.median, p.max, p.basis, p.borrowed_from, p.note, d.doc_no
                    FROM {schema}.prices p LEFT JOIN {schema}.documents d ON d.id = p.document_id
                    WHERE p.price_table_id = %s""",
                (tid,),
            ).fetchall():
                prices[rid] = {"min": Decimal(mn), "median": Decimal(md), "max": Decimal(mx)}
                origins[rid] = PriceOrigin(period, basis, borrowed_from, note, doc_no)
                if basis == "provisional":
                    provisional[rid] = note
                elif doc_no:
                    sources.add(doc_no)
            cat.price_tables.append(PriceTable(
                region=region, period=period, as_of=as_of,
                source="Công bố giá " + ", ".join(sorted(sources)) if sources else "chưa có nguồn",
                verified=True, prices=prices, provisional=provisional, origins=origins,
            ))
        return cat

    def _load(self, data_dir: Path) -> None:
        """C2 [1.4, 1.5]: giữ mẫu Hà Nội và dùng cùng số minh họa cho vùng mặc định."""
        self._load_materials(data_dir)
        for path in sorted((data_dir / "norms").glob("*.json")):
            raw = json.loads(path.read_text(encoding="utf-8"))
            for n in raw["norms"]:
                self.norms[n["code"]] = Norm(
                    code=n["code"],
                    name=n["name"],
                    unit=n["unit"],
                    verified=bool(n.get("verified", False)),
                    resources=tuple(
                        NormResource(r["id"], r["kind"], r["unit"], Decimal(r["coef"]))
                        for r in n["resources"]
                    ),
                    other_material_pct=Decimal(n.get("other_material_pct", "0")),
                )
            self.surface_map.update(raw.get("surface_map", {}))
        self.work_groups["sample"] = "Việc mẫu"
        for rank, norm in enumerate(self.norms.values(), 1):
            surfaces = tuple(k.split(":")[0] for k, v in self.surface_map.items() if v == norm.code)
            self.work_items[norm.code] = WorkItem(
                norm.code, norm.name, "sample", "new", norm.unit, surfaces, rank, norm.name, None,
            )
        for path in sorted((data_dir / "prices").glob("*.json")):
            raw = json.loads(path.read_text(encoding="utf-8"))
            self.price_tables.append(
                PriceTable(
                    region=raw["region"],
                    period=raw["period"],
                    as_of=date.fromisoformat(raw["as_of"]),
                    source=raw["source"],
                    verified=bool(raw.get("verified", False)),
                    prices={
                        k: {t: Decimal(v[t]) for t in ("min", "median", "max")}
                        for k, v in raw["prices"].items()
                    },
                )
            )

        if not any(t.region == DEFAULT_REGION for t in self.price_tables):
            self.price_tables.extend([
                replace(t, region=DEFAULT_REGION, source=f"Mẫu dùng chung từ Hà Nội. {t.source}")
                for t in self.price_tables if t.region == "ha-noi" and not t.verified
            ])

    def _load_materials(self, data_dir: Path) -> None:
        for path in sorted((data_dir / "materials").glob("*.json")):
            raw = json.loads(path.read_text(encoding="utf-8"))
            for i, c in enumerate(raw.get("categories", [])):
                self.material_categories[c["id"]] = Category.from_config(c, len(self.material_categories) + i)
            for d in raw.get("documents", []):
                self.documents[d["id"]] = d
            for m in raw.get("materials", []):
                self.materials[m["id"]] = Material(
                    id=m["id"], category_id=m["category_id"], published_price_id=None, document_id=m.get("document_id"),
                    page=m.get("page"), name=m["name"], brand=m.get("brand"), spec=m.get("spec"),
                    size_label=m.get("size_label"), source_unit=m.get("source_unit"),
                    source_price=Decimal(m["source_price"]), unit=m["unit"],
                    unit_price=Decimal(m["unit_price"]) if m.get("unit_price") is not None else None,
                    conversion=m["conversion"], vat_included=bool(m.get("vat_included", False)),
                    verified=bool(m["verified"]), issues=tuple(m.get("issues", ())),
                )

    def source_label(self, m: Material) -> str:
        """'Sở XD … 03.02/2026/CBGVL-SXD, tr. 67' — nguồn giá hiện cho thợ và khách."""
        d = self.documents.get(m.document_id or "")
        if not d:
            return "Công bố giá"
        return f"Công bố giá {d.get('doc_no') or d['title']}" + (
            f", {m.source_ref}" if m.source_ref else f", tr. {m.page}" if m.page else "")

    def region_documents(self, region: str) -> set[str] | None:
        """C1 [3.3]: công bố giá của khu vực. Chế độ files không ghi khu vực → không lọc."""
        if self.source != "db":
            return None
        return {i for i, d in self.documents.items() if d.get("region") == region}

    def published_document(self, region: str) -> dict | None:
        """C1 [3.3]: công bố mới nhất có vật liệu của khu vực, để app ghi nguồn đầu danh sách."""
        used = {m.document_id for m in self.materials.values()}
        docs = [self.documents[i] for i in (self.region_documents(region) or ()) if i in used]
        return max(docs, key=lambda d: d.get("issued_on") or "", default=None)

    def find_norm(self, surface: str, work: str, code: str | None) -> Norm | None:
        """C2 [1.4]: nhận mã tường minh, mã trong work hoặc khóa cũ theo bề mặt."""
        code = code or (work if work in self.norms else self.surface_map.get(f"{surface}:{work}"))
        return self.norms.get(code) if code else None

    def work_key(self, surface: str, code: str) -> str:
        """C2 [1.5]: dùng cùng khóa chọn việc cho mã TT38 và tám việc cũ."""
        for key, mapped in self.surface_map.items():
            if mapped == code and key.startswith(surface + ":"):
                return key.split(":", 1)[1]
        return code

    def work_label(self, surface: str, norm: Norm) -> str:
        """C2 [1.4]: giữ nhãn cũ theo từng bề mặt dù gọi bằng mã."""
        key = f"{surface}:{self.work_key(surface, norm.code)}"
        item = self.work_items.get(norm.code)
        return self.work_labels.get(key, item.label if item else norm.name)

    def matches_category(self, rid: str, category: Category) -> bool:
        """C2 [1.4]: nhiều cỡ dùng chung một nhóm, mẫu và TT12 vẫn tra theo resource_id."""
        if self.work_items and rid in self.resource_categories:
            return self.resource_categories[rid] == category.id
        return category.resource_id == rid

    def price_table(self, region: str, period: str | None) -> PriceTable | None:
        """C2 [1.3]: lấy giá gần nhất cho từng tài nguyên, không vượt kỳ được yêu cầu."""
        tables = sorted(
            (t for t in self.price_tables if t.region == region),
            key=lambda t: (t.as_of, t.period), reverse=True,
        )
        if period:
            start = next((i for i, t in enumerate(tables) if t.period == period), len(tables))
            tables = tables[start:]
        if not tables:
            return None
        if len(tables) == 1:
            return tables[0]
        prices = {}
        provisional = {}
        origins = {}
        sources = set()
        for table in tables:
            for rid, price in table.prices.items():
                if rid in prices:
                    continue
                prices[rid] = price
                if rid in table.provisional:
                    provisional[rid] = table.provisional[rid]
                if rid in table.origins:
                    origin = origins[rid] = table.origins[rid]
                    if origin.doc_no:
                        sources.add(origin.doc_no)
        source = "Công bố giá " + ", ".join(sorted(sources)) if sources else tables[0].source
        return replace(tables[0], prices=prices, provisional=provisional, origins=origins, source=source)
