"""Đọc định mức và bảng giá từ data/. Định mức: CWICR (TT 12/2021/TT-BXD)."""

import json
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal
from pathlib import Path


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

    def find_norm(self, surface: str, work: str, code: str | None) -> Norm | None:
        code = code or self.surface_map.get(f"{surface}:{work}")
        return self.norms.get(code) if code else None

    def price_table(self, region: str, period: str | None) -> PriceTable | None:
        tables = [t for t in self.price_tables if t.region == region]
        if period:
            tables = [t for t in tables if t.period == period]
        return max(tables, key=lambda t: t.as_of) if tables else None
