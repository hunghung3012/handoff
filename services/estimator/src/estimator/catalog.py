"""Đọc định mức và bảng giá từ data/. Định mức: CWICR (TT 12/2021/TT-BXD)."""

import json
from dataclasses import dataclass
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


@dataclass(frozen=True)
class PriceTable:
    region: str
    period: str
    as_of: date
    source: str
    verified: bool
    prices: dict[str, dict[str, Decimal]]


class Catalog:
    def __init__(self, data_dir: Path):
        self.norms: dict[str, Norm] = {}
        self.surface_map: dict[str, str] = {}
        self.price_tables: list[PriceTable] = []
        self._load(data_dir)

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
