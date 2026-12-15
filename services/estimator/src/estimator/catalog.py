"""Đọc định mức và bảng giá từ data/. Định mức: CWICR (TT 12/2021/TT-BXD)."""

import json
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal
from pathlib import Path

from .materials import Category, Material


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
class PriceTable:
    region: str
    period: str
    as_of: date
    source: str
    verified: bool
    prices: dict[str, dict[str, Decimal]]
    # Giá từng tài nguyên chưa có nguồn công bố: id → lý do (báo giá phải cảnh báo).
    provisional: dict[str, str] = field(default_factory=dict)


class Catalog:
    def __init__(self, data_dir: Path | None = None):
        self.norms: dict[str, Norm] = {}
        self.surface_map: dict[str, str] = {}
        self.work_labels: dict[str, str] = {}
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
        """Catalog thật trong Postgres (ADR-0006). Đọc 1 lần lúc khởi động (dữ liệu nhỏ, ít đổi)."""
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
        for rid, name in conn.execute(f"SELECT id, name FROM {schema}.resources").fetchall():
            cat.resource_names[rid] = name
        for surface, work, code, label in conn.execute(
            f"SELECT surface, work, norm_code, label FROM {schema}.works"
        ).fetchall():
            cat.surface_map[f"{surface}:{work}"] = code
            cat.work_labels[f"{surface}:{work}"] = label
        for did, title, doc_no, issued_on, url in conn.execute(
            f"SELECT id, title, doc_no, issued_on, url FROM {schema}.documents"
        ).fetchall():
            cat.documents[did] = {"id": did, "title": title, "doc_no": doc_no,
                                  "issued_on": issued_on.isoformat() if issued_on else None, "url": url}
        for cid, name, rid, unit, sort in conn.execute(
            f"SELECT id, name, resource_id, unit, sort FROM {schema}.material_categories ORDER BY sort"
        ).fetchall():
            cat.material_categories[cid] = Category(id=cid, name=name, unit=unit, match="", sort=sort, resource_id=rid)
        for r in conn.execute(
            f"""SELECT id, category_id, published_price_id, document_id, page, name, brand, spec, size_label, source_unit,
                       source_price, unit, unit_price, conversion, vat_included, verified, issues
                FROM {schema}.materials"""
        ).fetchall():
            cat.materials[r[0]] = Material(
                id=r[0], category_id=r[1], published_price_id=r[2], document_id=r[3], page=r[4], name=r[5], brand=r[6],
                spec=r[7], size_label=r[8], source_unit=r[9], source_price=Decimal(r[10]), unit=r[11],
                unit_price=Decimal(r[12]) if r[12] is not None else None, conversion=r[13], vat_included=r[14],
                verified=r[15], issues=tuple(r[16]),
            )
        tables = conn.execute(f"SELECT id, region, period, as_of FROM {schema}.price_tables").fetchall()
        for tid, region, period, as_of in tables:
            prices: dict[str, dict[str, Decimal]] = {}
            provisional: dict[str, str] = {}
            sources = set()
            for rid, mn, md, mx, basis, verified, note, doc_no in conn.execute(
                f"""SELECT p.resource_id, p.min, p.median, p.max, p.basis, p.verified, p.note, d.doc_no
                    FROM {schema}.prices p LEFT JOIN {schema}.documents d ON d.id = p.document_id
                    WHERE p.price_table_id = %s""",
                (tid,),
            ).fetchall():
                prices[rid] = {"min": Decimal(mn), "median": Decimal(md), "max": Decimal(mx)}
                if basis == "provisional":
                    provisional[rid] = note
                elif doc_no:
                    sources.add(doc_no)
            cat.price_tables.append(PriceTable(
                region=region, period=period, as_of=as_of,
                source="Công bố giá " + ", ".join(sorted(sources)) if sources else "chưa có nguồn",
                verified=True, prices=prices, provisional=provisional,
            ))
        return cat

    def _load(self, data_dir: Path) -> None:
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
        return f"Công bố giá {d.get('doc_no') or d['title']}" + (f", tr. {m.page}" if m.page else "")

    def find_norm(self, surface: str, work: str, code: str | None) -> Norm | None:
        code = code or self.surface_map.get(f"{surface}:{work}")
        return self.norms.get(code) if code else None

    def price_table(self, region: str, period: str | None) -> PriceTable | None:
        tables = [t for t in self.price_tables if t.region == region]
        if period:
            tables = [t for t in tables if t.period == period]
        return max(tables, key=lambda t: t.as_of) if tables else None
