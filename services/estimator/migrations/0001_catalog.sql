-- Schema catalog (ADR-0006): định mức, tài nguyên, bảng giá. Estimator đọc; script import ghi.
-- {schema} được thay bằng tên schema (mặc định catalog). Không sửa file đã chạy: thêm file mới.

CREATE TABLE {schema}.documents (
  id text PRIMARY KEY,                       -- vd. tt12-2021-pl2, hn-cbg-2026q3-pl1
  kind text NOT NULL CHECK (kind IN ('norm', 'material_price', 'labor_price', 'machine_price', 'internal')),
  title text NOT NULL,
  issuer text NOT NULL,
  doc_no text,
  issued_on date,
  url text,
  file_sha256 text,
  note text
);

-- Tài nguyên dùng trong định mức (vật liệu, nhân công theo bậc, máy).
CREATE TABLE {schema}.resources (
  id text PRIMARY KEY,
  name text NOT NULL,
  kind text NOT NULL CHECK (kind IN ('material', 'labor', 'machine')),
  unit text NOT NULL,
  note text
);

CREATE TABLE {schema}.norms (
  code text PRIMARY KEY,                     -- mã định mức, vd. AK.51240
  document_id text NOT NULL REFERENCES {schema}.documents(id),
  chapter text NOT NULL,                     -- nhóm: AK.51 (lát), AK.84 (sơn)...
  name text NOT NULL,
  unit text NOT NULL,
  work_composition text,
  verified boolean NOT NULL DEFAULT false,   -- đã đối chiếu văn bản gốc chưa
  issues jsonb NOT NULL DEFAULT '[]',        -- chỗ nghi lỗi khi nhập (tên trộn chữ, dòng thiếu tên...)
  params jsonb NOT NULL DEFAULT '{}',        -- tham số phân loại (vd. diện tích viên gạch ≤ m²)
  other_material_pct numeric NOT NULL DEFAULT 0,
  other_machine_pct numeric NOT NULL DEFAULT 0
);

CREATE TABLE {schema}.norm_resources (
  norm_code text NOT NULL REFERENCES {schema}.norms(code) ON DELETE CASCADE,
  seq int NOT NULL,
  resource_id text NOT NULL REFERENCES {schema}.resources(id),
  source_name text NOT NULL,                 -- tên trong văn bản gốc
  unit text NOT NULL,
  coef numeric NOT NULL CHECK (coef > 0),
  PRIMARY KEY (norm_code, seq)
);

-- Công việc chọn được theo bề mặt (C2): (surface, work) → mã định mức mặc định.
CREATE TABLE {schema}.works (
  surface text NOT NULL CHECK (surface IN ('floor', 'wall', 'ceiling')),
  work text NOT NULL,
  norm_code text NOT NULL REFERENCES {schema}.norms(code),
  label text NOT NULL,
  PRIMARY KEY (surface, work)
);

-- Dòng giá nguyên văn trong công bố giá (để truy nguồn, và làm catalog vật liệu C1).
CREATE TABLE {schema}.published_prices (
  id bigserial PRIMARY KEY,
  document_id text NOT NULL REFERENCES {schema}.documents(id) ON DELETE CASCADE,
  page int NOT NULL,
  grp text,
  name text NOT NULL,
  unit text,
  standard text,
  spec text,
  manufacturer text,
  origin text,
  price_vnd numeric,                         -- NULL: không đọc được số
  raw jsonb NOT NULL
);
CREATE INDEX published_prices_doc ON {schema}.published_prices (document_id);

CREATE TABLE {schema}.price_tables (
  id text PRIMARY KEY,                       -- vd. ha-noi-2026q3
  region text NOT NULL,
  period text NOT NULL,
  as_of date NOT NULL,
  note text,
  UNIQUE (region, period)
);

-- Giá tài nguyên dùng để tính: min/median/max (đồng / đơn vị định mức).
CREATE TABLE {schema}.prices (
  price_table_id text NOT NULL REFERENCES {schema}.price_tables(id) ON DELETE CASCADE,
  resource_id text NOT NULL REFERENCES {schema}.resources(id),
  min numeric NOT NULL CHECK (min >= 0),
  median numeric NOT NULL CHECK (median >= min),
  max numeric NOT NULL CHECK (max >= median),
  basis text NOT NULL CHECK (basis IN ('published', 'provisional')),
  document_id text REFERENCES {schema}.documents(id),
  sample_size int NOT NULL DEFAULT 0,
  verified boolean NOT NULL DEFAULT false,
  note text NOT NULL,                        -- cách tính / lý do tạm
  sources jsonb NOT NULL DEFAULT '[]',       -- [{page, name, manufacturer, unit, price}] đã dùng
  PRIMARY KEY (price_table_id, resource_id)
);
