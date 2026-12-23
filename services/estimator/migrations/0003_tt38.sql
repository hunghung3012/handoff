-- C2 [1.1]: định mức TT38 dùng chung cho các bảng giá theo thành phố.
ALTER TABLE {schema}.prices
  DROP CONSTRAINT prices_basis_check,
  ADD CONSTRAINT prices_basis_check CHECK (
    basis IN ('published', 'provisional', 'borrowed', 'nearest', 'computed', 'reference', 'estimated')
  ),
  ADD COLUMN borrowed_from text,
  ADD CHECK ((basis = 'borrowed') = (borrowed_from IS NOT NULL));

ALTER TABLE {schema}.documents ADD COLUMN region text;

-- C1 có thể chưa nạp hoặc đang dựng lại toàn bộ material_categories.
-- Kiểm mã nhóm theo catalog.json khi nạp TT38, tránh FK vòng với resource_id.
ALTER TABLE {schema}.resources ADD COLUMN category_id text;

CREATE TABLE {schema}.work_groups (
  id text PRIMARY KEY,
  name text NOT NULL,
  sort int NOT NULL
);

CREATE TABLE {schema}.work_items (
  norm_code text PRIMARY KEY REFERENCES {schema}.norms(code) ON DELETE CASCADE,
  label text NOT NULL,
  grp text NOT NULL REFERENCES {schema}.work_groups(id),
  kind text NOT NULL CHECK (kind IN ('new', 'repair')),
  unit text NOT NULL,
  surfaces text[] NOT NULL CHECK (surfaces <@ ARRAY['floor','wall','ceiling']),
  common_rank int UNIQUE CHECK (common_rank > 0),
  has_estimated boolean NOT NULL,
  search text NOT NULL,
  note text
);
