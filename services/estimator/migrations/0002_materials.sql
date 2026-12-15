-- C1: danh mục vật liệu chọn được (dựng từ published_prices theo quy tắc material_categories trong catalog.json).
-- Script import xoá rồi ghi lại cả 2 bảng trong 1 transaction (idempotent).

CREATE TABLE {schema}.material_categories (
  id text PRIMARY KEY,                       -- vd. gach-lat-nen
  name text NOT NULL,
  resource_id text REFERENCES {schema}.resources(id),  -- tài nguyên định mức mà nhóm này thay giá; NULL = chỉ để xem
  unit text NOT NULL,                        -- đơn vị quy đổi (= đơn vị tài nguyên): m2, lít, kg
  sort int NOT NULL
);

CREATE TABLE {schema}.materials (
  id text PRIMARY KEY,                       -- <nhóm>:<sha1 dòng công bố>[:10], ổn định qua các lần nhập lại
  category_id text NOT NULL REFERENCES {schema}.material_categories(id) ON DELETE CASCADE,
  published_price_id bigint REFERENCES {schema}.published_prices(id) ON DELETE CASCADE,
  document_id text REFERENCES {schema}.documents(id),
  page int,
  name text NOT NULL,
  brand text,
  spec text,
  size_label text,                           -- vd. 600x600 mm (gạch), 1220x2440x9 mm (tấm)
  source_unit text,                          -- đơn vị ghi trong công bố
  source_price numeric NOT NULL CHECK (source_price > 0),
  unit text NOT NULL,
  unit_price numeric CHECK (unit_price > 0), -- NULL: không quy đổi được về unit → xem được, không chọn được
  conversion text NOT NULL,                  -- cách quy đổi, hiện cho người dùng
  vat_included boolean NOT NULL,
  verified boolean NOT NULL,
  issues jsonb NOT NULL DEFAULT '[]',
  search text NOT NULL                       -- chữ thường không dấu (tên, hãng, quy cách)
);
CREATE INDEX materials_category ON {schema}.materials (category_id);
