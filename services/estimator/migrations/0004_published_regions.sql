-- C1 [3.1]: công bố giá từ file Excel không có số trang, giữ vị trí dòng nguyên văn để truy nguồn.
ALTER TABLE {schema}.materials ADD COLUMN source_ref text;
-- Nhóm giữ nguyên đơn vị công bố (dây điện, ống nước…): chỉ xem và thêm vào Của tôi.
ALTER TABLE {schema}.material_categories ADD COLUMN keep_unit boolean NOT NULL DEFAULT false;
