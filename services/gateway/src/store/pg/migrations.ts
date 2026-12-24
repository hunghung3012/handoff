import { sql, type Kysely } from 'kysely';

/**
 * Migration của schema nghiệp vụ (mặc định `app`). Thêm bảng/cột: THÊM migration mới vào cuối mảng,
 * không sửa migration đã chạy. Chạy tự động khi gateway khởi động với STORAGE_MODE=postgres,
 * hoặc tay: pnpm db:migrate. Bảng `_migrations` ghi migration đã chạy.
 */
export const MIGRATIONS: { name: string; up: (s: string) => string }[] = [
  {
    name: '0001_core',
    up: (s) => `
      CREATE TABLE ${s}.clients (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        name text NOT NULL,
        phone_e164 text,
        email_lower text,
        linked_uid text,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE UNIQUE INDEX clients_contractor_phone ON ${s}.clients (contractor_id, phone_e164) WHERE phone_e164 IS NOT NULL;
      CREATE UNIQUE INDEX clients_contractor_email ON ${s}.clients (contractor_id, email_lower) WHERE email_lower IS NOT NULL;

      CREATE TABLE ${s}.projects (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        client_id uuid NOT NULL REFERENCES ${s}.clients(id),
        client_uid text,
        name text NOT NULL,
        address text NOT NULL,
        region text NOT NULL,
        status text NOT NULL CHECK (status IN ('surveying','quoted','contracted','in_progress','acceptance','warranty','closed','cancelled')),
        contract jsonb,
        progress jsonb,
        handed_over_at timestamptz,
        warranty_until timestamptz,
        closed_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX projects_contractor ON ${s}.projects (contractor_id);
      CREATE INDEX projects_client_uid ON ${s}.projects (client_uid);

      CREATE TABLE ${s}.rooms (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        position int NOT NULL,
        name text NOT NULL,
        measurement_id uuid
      );
      CREATE INDEX rooms_project ON ${s}.rooms (project_id, position);

      CREATE TABLE ${s}.invites (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        contractor_id text NOT NULL,
        client_id uuid NOT NULL REFERENCES ${s}.clients(id),
        phone_e164 text,
        email_lower text,
        status text NOT NULL CHECK (status IN ('pending','accepted','declined','revoked')),
        responded_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX invites_phone ON ${s}.invites (phone_e164, status);
      CREATE INDEX invites_email ON ${s}.invites (email_lower, status);
      CREATE INDEX invites_project ON ${s}.invites (project_id);

      CREATE TABLE ${s}.measurements (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        room_id uuid NOT NULL REFERENCES ${s}.rooms(id) ON DELETE CASCADE,
        status text NOT NULL CHECK (status IN ('processing','awaiting_confirmation','confirmed','failed')),
        source text NOT NULL CHECK (source IN ('photo','manual')),
        length_m numeric CHECK (length_m > 0),
        width_m numeric CHECK (width_m > 0),
        height_m numeric CHECK (height_m > 0),
        ai_result jsonb,
        notes jsonb NOT NULL DEFAULT '[]',
        openings jsonb NOT NULL DEFAULT '[]',
        areas jsonb,
        error text,
        created_by text NOT NULL,
        confirmed_by text,
        confirmed_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX measurements_project ON ${s}.measurements (project_id);

      CREATE TABLE ${s}.estimates (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        items jsonb NOT NULL,
        markup jsonb NOT NULL,
        result jsonb NOT NULL,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX estimates_project ON ${s}.estimates (project_id);

      CREATE TABLE ${s}.quotes (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        version int NOT NULL,
        status text NOT NULL CHECK (status IN ('draft','sent','approved','rejected','revision_requested','expired','superseded')),
        estimate_id uuid NOT NULL REFERENCES ${s}.estimates(id),
        price_tier text NOT NULL CHECK (price_tier IN ('min','median','max')),
        lines jsonb NOT NULL,
        totals jsonb NOT NULL,
        warnings jsonb NOT NULL DEFAULT '[]',
        terms jsonb NOT NULL,
        amount_vnd bigint NOT NULL CHECK (amount_vnd >= 0),
        sent_at timestamptz,
        valid_until timestamptz,
        responded_at timestamptz,
        client_note text,
        approved_at timestamptz,
        approved_by text,
        snapshot_hash text,
        previous_id uuid REFERENCES ${s}.quotes(id),
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (project_id, version)
      );

      CREATE TABLE ${s}.change_orders (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        seq int NOT NULL,
        status text NOT NULL CHECK (status IN ('draft','sent','approved','rejected','cancelled')),
        reason text NOT NULL,
        lines jsonb NOT NULL,
        photos jsonb NOT NULL DEFAULT '[]',
        delta jsonb NOT NULL,
        delta_vnd bigint NOT NULL,
        warnings jsonb NOT NULL DEFAULT '[]',
        sent_at timestamptz,
        responded_at timestamptz,
        client_note text,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (project_id, seq)
      );

      CREATE TABLE ${s}.milestones (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        quote_id uuid REFERENCES ${s}.quotes(id),
        change_order_id uuid REFERENCES ${s}.change_orders(id),
        seq int NOT NULL,
        name text NOT NULL,
        percent numeric,
        amount_vnd bigint NOT NULL,
        trigger jsonb NOT NULL,
        retention boolean,
        status text NOT NULL CHECK (status IN ('upcoming','due','overdue','client_paid','confirmed')),
        due_at timestamptz,
        paid_at timestamptz,
        paid_note text,
        proof_photos jsonb NOT NULL DEFAULT '[]',
        confirmed_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX milestones_project ON ${s}.milestones (project_id, seq);

      CREATE TABLE ${s}.progress_updates (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        changes jsonb NOT NULL,
        overall_pct numeric NOT NULL,
        note text,
        photos jsonb NOT NULL DEFAULT '[]',
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX progress_updates_project ON ${s}.progress_updates (project_id);

      CREATE TABLE ${s}.punch_items (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        seq int NOT NULL,
        status text NOT NULL CHECK (status IN ('open','fixed','closed')),
        note text NOT NULL,
        location text,
        photo text,
        fix_note text,
        fix_photo text,
        fixed_at timestamptz,
        closed_at timestamptz,
        reopen_count int NOT NULL DEFAULT 0,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (project_id, seq)
      );
    `,
  },
  {
    // ADR-0007: ảnh ở Cloudinary, metadata ở đây.
    name: '0002_photos',
    up: (s) => `
      CREATE TABLE ${s}.photos (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        room_id uuid REFERENCES ${s}.rooms(id) ON DELETE SET NULL,
        kind text NOT NULL CHECK (kind IN ('measure','survey','progress','handover')),
        public_id text NOT NULL,
        version int NOT NULL,
        width int,
        height int,
        bytes int NOT NULL,
        format text NOT NULL,
        sha256 text NOT NULL,
        uploaded_by text NOT NULL,
        taken_at timestamptz,
        has_marker boolean,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (project_id, sha256)
      );
      CREATE INDEX photos_project ON ${s}.photos (project_id, kind);
      ALTER TABLE ${s}.measurements ADD COLUMN photo_ids jsonb;
    `,
  },
  {
    // A2: hồ sơ thợ; id = uid tài khoản (Firebase sau này), logo ở Cloudinary.
    name: '0003_contractors',
    up: (s) => `
      CREATE TABLE ${s}.contractors (
        id text PRIMARY KEY,
        display_name text NOT NULL,
        phone_e164 text,
        email_lower text,
        company_name text,
        address text,
        tax_code text,
        logo jsonb,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz NOT NULL DEFAULT now()
      );
    `,
  },
  {
    // UI đổi "Phòng" → "Khu vực" (glossary): thêm loại khu vực, bảng vẫn là rooms.
    name: '0004_room_kind',
    up: (s) => `
      ALTER TABLE ${s}.rooms ADD COLUMN kind text NOT NULL DEFAULT 'other'
        CHECK (kind IN ('bedroom','living','kitchen','wc','balcony','corridor','stairs','other'));
    `,
  },
  {
    // Vị trí dự án trên bản đồ (chọn ghim / GPS / tìm địa chỉ).
    name: '0005_project_location',
    up: (s) => `
      ALTER TABLE ${s}.projects
        ADD COLUMN lat double precision CHECK (lat BETWEEN -90 AND 90),
        ADD COLUMN lng double precision CHECK (lng BETWEEN -180 AND 180),
        ADD COLUMN place_source text CHECK (place_source IN ('map','gps','search')),
        ADD CONSTRAINT projects_lat_lng_together CHECK ((lat IS NULL) = (lng IS NULL));
    `,
  },
  {
    // Tài khoản Firebase ↔ vai trò (server giữ, không tin custom claim do client).
    name: '0006_users',
    up: (s) => `
      CREATE TABLE ${s}.users (
        id text PRIMARY KEY,
        role text NOT NULL CHECK (role IN ('contractor','client')),
        phone_e164 text,
        email_lower text,
        display_name text,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz NOT NULL DEFAULT now()
      );
    `,
  },
  {
    // Kiểu địa điểm dùng chung (ADR-0008): jsonb {lat, lng, addressText, placeId?, provider?, source} có CHECK.
    // Bảng nào cần vị trí thì thêm cột kiểu ${s}.place. Chuyển lat/lng/place_source của projects sang projects.location.
    name: '0007_place',
    up: (s) => `
      CREATE DOMAIN ${s}.place AS jsonb CHECK (
        VALUE IS NULL OR (
          jsonb_typeof(VALUE) = 'object'
          AND CASE WHEN jsonb_typeof(VALUE->'lat') = 'number' AND jsonb_typeof(VALUE->'lng') = 'number'
                   THEN (VALUE->>'lat')::float8 BETWEEN -90 AND 90 AND (VALUE->>'lng')::float8 BETWEEN -180 AND 180
                   ELSE false END
          AND jsonb_typeof(VALUE->'addressText') = 'string' AND length(VALUE->>'addressText') BETWEEN 1 AND 300
          AND coalesce(VALUE->>'source', '') IN ('map','gps','search','manual')
          AND (NOT VALUE ? 'placeId' OR jsonb_typeof(VALUE->'placeId') = 'string')
          AND (NOT VALUE ? 'provider' OR VALUE->>'provider' IN ('mapbox','nominatim','fake'))
        )
      );
      ALTER TABLE ${s}.projects ADD COLUMN location ${s}.place;
      UPDATE ${s}.projects
        SET location = jsonb_build_object('lat', lat, 'lng', lng, 'addressText', left(address, 300), 'source', coalesce(place_source, 'map'))
        WHERE lat IS NOT NULL;
      ALTER TABLE ${s}.projects
        DROP CONSTRAINT projects_lat_lng_together,
        DROP COLUMN lat,
        DROP COLUMN lng,
        DROP COLUMN place_source;
      ALTER TABLE ${s}.contractors ADD COLUMN office_location ${s}.place;
    `,
  },
  {
    // C1: vật liệu thợ tự nhập (giá đại lý…), dùng như sản phẩm catalog khi lập dự toán.
    name: '0008_contractor_materials',
    up: (s) => `
      CREATE TABLE ${s}.contractor_materials (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        category_id text NOT NULL,
        name text NOT NULL CHECK (length(name) BETWEEN 1 AND 200),
        brand text,
        spec text,
        unit text NOT NULL,
        unit_price_vnd bigint NOT NULL CHECK (unit_price_vnd > 0),
        note text,
        photo jsonb,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz
      );
      CREATE INDEX contractor_materials_contractor ON ${s}.contractor_materials (contractor_id);
    `,
  },
  {
    // C3: xem trước vật liệu (retexture). Ảnh trước/sau là ảnh dự án kind 'preview' (ADR-0007).
    name: '0009_previews',
    up: (s) => `
      ALTER TABLE ${s}.photos DROP CONSTRAINT photos_kind_check;
      ALTER TABLE ${s}.photos ADD CONSTRAINT photos_kind_check
        CHECK (kind IN ('measure','survey','progress','handover','preview'));
      CREATE TABLE ${s}.previews (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        room_id uuid REFERENCES ${s}.rooms(id) ON DELETE SET NULL,
        source_photo_id uuid NOT NULL REFERENCES ${s}.photos(id),
        surfaces jsonb NOT NULL,
        status text NOT NULL CHECK (status IN ('processing','done','failed')),
        before_photo_id uuid REFERENCES ${s}.photos(id),
        after_photo_id uuid REFERENCES ${s}.photos(id),
        applied jsonb NOT NULL DEFAULT '[]',
        notes jsonb NOT NULL DEFAULT '[]',
        mode text,
        error text,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        finished_at timestamptz
      );
      CREATE INDEX previews_project ON ${s}.previews (project_id, created_at);
    `,
  },
  {
    // F1, H1: ảnh tiến độ và ảnh punch list lên Cloudinary như ảnh dự án (ADR-0007): lưu id ảnh thay vì chuỗi.
    // Cột chuỗi cũ giữ lại (đổi tên legacy_*) để không mất dữ liệu, chỉ đọc.
    name: '0010_progress_punch_photo_ids',
    up: (s) => `
      ALTER TABLE ${s}.progress_updates RENAME COLUMN photos TO legacy_photos;
      ALTER TABLE ${s}.progress_updates ADD COLUMN photo_ids jsonb NOT NULL DEFAULT '[]';
      ALTER TABLE ${s}.punch_items RENAME COLUMN photo TO legacy_photo;
      ALTER TABLE ${s}.punch_items RENAME COLUMN fix_photo TO legacy_fix_photo;
      ALTER TABLE ${s}.punch_items
        ADD COLUMN photo_id uuid REFERENCES ${s}.photos(id) ON DELETE SET NULL,
        ADD COLUMN fix_photo_id uuid REFERENCES ${s}.photos(id) ON DELETE SET NULL;
    `,
  },
  {
    // F3: phát sinh giảm trừ vào các đợt chưa trả (estimator /payments/deduct). Đợt bị trừ hết → waived.
    name: '0011_milestone_deductions',
    up: (s) => `
      ALTER TABLE ${s}.milestones DROP CONSTRAINT milestones_status_check;
      ALTER TABLE ${s}.milestones ADD CONSTRAINT milestones_status_check
        CHECK (status IN ('upcoming','due','overdue','client_paid','confirmed','waived'));
      ALTER TABLE ${s}.milestones
        ADD COLUMN original_amount_vnd bigint,
        ADD COLUMN adjustments jsonb;
      ALTER TABLE ${s}.milestones ADD CONSTRAINT milestones_amount_nonneg CHECK (amount_vnd >= 0);
      ALTER TABLE ${s}.change_orders ADD COLUMN deduction jsonb;
    `,
  },
  {
    // G2 ảnh chuyển khoản (kind 'payment') và F3 ảnh phát sinh lên Cloudinary: lưu id ảnh thay vì chuỗi (ADR-0007).
    name: '0012_payment_change_order_photo_ids',
    up: (s) => `
      ALTER TABLE ${s}.photos DROP CONSTRAINT photos_kind_check;
      ALTER TABLE ${s}.photos ADD CONSTRAINT photos_kind_check
        CHECK (kind IN ('measure','survey','progress','handover','preview','payment'));
      ALTER TABLE ${s}.milestones RENAME COLUMN proof_photos TO legacy_proof_photos;
      ALTER TABLE ${s}.milestones ADD COLUMN proof_photo_ids jsonb NOT NULL DEFAULT '[]';
      ALTER TABLE ${s}.change_orders RENAME COLUMN photos TO legacy_photos;
      ALTER TABLE ${s}.change_orders ADD COLUMN photo_ids jsonb NOT NULL DEFAULT '[]';
    `,
  },
  {
    // A2: khu vực giá mặc định + chuyên môn của thợ.
    name: '0013_contractor_region_specialties',
    up: (s) => `
      ALTER TABLE ${s}.contractors
        ADD COLUMN price_region text,
        ADD COLUMN specialties jsonb;
    `,
  },
  {
    // C4: tên phương án của dự toán để so sánh.
    name: '0014_estimate_name',
    up: (s) => `ALTER TABLE ${s}.estimates ADD COLUMN name text CHECK (length(name) BETWEEN 1 AND 60);`,
  },
  {
    // H3: yêu cầu bảo hành (khách báo trong hạn, thợ nhận / từ chối / xử lý, khách xác nhận).
    name: '0015_warranty_claims',
    up: (s) => `
      CREATE TABLE ${s}.warranty_claims (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        seq int NOT NULL,
        status text NOT NULL CHECK (status IN ('open','accepted','rejected','resolved','closed')),
        note text NOT NULL CHECK (length(note) BETWEEN 1 AND 2000),
        location text,
        photo_id uuid REFERENCES ${s}.photos(id) ON DELETE SET NULL,
        visit_at timestamptz,
        contractor_note text,
        resolve_note text,
        resolve_photo_id uuid REFERENCES ${s}.photos(id) ON DELETE SET NULL,
        reject_reason text,
        reopen_count int NOT NULL DEFAULT 0,
        resolved_at timestamptz,
        closed_at timestamptz,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (project_id, seq)
      );
    `,
  },
  {
    // H4: khách đánh giá thợ, 1 đánh giá / dự án.
    name: '0016_reviews',
    up: (s) => `
      CREATE TABLE ${s}.reviews (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL UNIQUE REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        contractor_id text NOT NULL,
        client_uid text NOT NULL,
        rating int NOT NULL CHECK (rating BETWEEN 1 AND 5),
        quality int CHECK (quality BETWEEN 1 AND 5),
        punctuality int CHECK (punctuality BETWEEN 1 AND 5),
        communication int CHECK (communication BETWEEN 1 AND 5),
        comment text CHECK (length(comment) <= 2000),
        reply text CHECK (length(reply) <= 2000),
        replied_at timestamptz,
        updated_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX reviews_contractor ON ${s}.reviews (contractor_id);
    `,
  },
  {
    // C5: hội thoại trợ lý vật liệu (tin nhắn + danh sách đề xuất dạng jsonb, đọc / ghi cả cụm).
    name: '0017_assistant_conversations',
    up: (s) => `
      CREATE TABLE ${s}.assistant_conversations (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        created_by text NOT NULL,
        title text,
        status text NOT NULL CHECK (status IN ('active','finalized')),
        stage text NOT NULL CHECK (stage IN ('gather','review','offer_image','done')),
        messages jsonb NOT NULL DEFAULT '[]',
        proposal jsonb NOT NULL DEFAULT '[]',
        image_photo_id uuid REFERENCES ${s}.photos(id) ON DELETE SET NULL,
        finalized_at timestamptz,
        updated_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX assistant_conversations_project ON ${s}.assistant_conversations (project_id, created_at);
    `,
  },
  {
    // A3: danh bạ khách như app cũ (địa chỉ, ghi chú, sửa được); hồ sơ của chính khách (địa chỉ tự khai).
    name: '0018_client_contact_fields',
    up: (s) => `
      ALTER TABLE ${s}.clients
        ADD COLUMN address text CHECK (length(address) <= 300),
        ADD COLUMN note text CHECK (length(note) <= 1000),
        ADD COLUMN updated_at timestamptz;
      ALTER TABLE ${s}.users ADD COLUMN address text CHECK (length(address) <= 300);
    `,
  },
  {
    // G4: yêu cầu chuyển khoản VietQR + giao dịch ngân hàng (webhook SePay). Chưa gắn đợt thanh toán.
    name: '0019_bank_transfers',
    up: (s) => `
      CREATE TABLE ${s}.transfer_requests (
        id uuid PRIMARY KEY,
        created_by text NOT NULL,
        project_id uuid REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        milestone_id uuid REFERENCES ${s}.milestones(id) ON DELETE SET NULL,
        code text NOT NULL UNIQUE,
        amount_vnd bigint NOT NULL CHECK (amount_vnd > 0),
        description text NOT NULL CHECK (length(description) <= 200),
        bank jsonb NOT NULL,
        qr_payload text NOT NULL,
        status text NOT NULL CHECK (status IN ('pending','partial','paid','overpaid','cancelled')),
        received_vnd bigint NOT NULL DEFAULT 0,
        remaining_vnd bigint NOT NULL,
        over_vnd bigint NOT NULL DEFAULT 0,
        paid_at timestamptz,
        cancelled_at timestamptz,
        updated_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX transfer_requests_creator ON ${s}.transfer_requests (created_by, created_at);
      CREATE TABLE ${s}.bank_transactions (
        id uuid PRIMARY KEY,
        provider text NOT NULL CHECK (provider IN ('sepay','simulator')),
        provider_tx_id text NOT NULL,
        gateway text NOT NULL,
        account_number text NOT NULL,
        direction text NOT NULL CHECK (direction IN ('in','out')),
        amount_vnd bigint NOT NULL CHECK (amount_vnd > 0),
        content text NOT NULL,
        reference_code text,
        transaction_at timestamptz NOT NULL,
        code text,
        request_id uuid REFERENCES ${s}.transfer_requests(id) ON DELETE SET NULL,
        match text NOT NULL CHECK (match IN ('matched','unmatched','ignored')),
        note text,
        raw jsonb NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (provider, provider_tx_id)
      );
      CREATE INDEX bank_transactions_request ON ${s}.bank_transactions (request_id);
      CREATE INDEX bank_transactions_match ON ${s}.bank_transactions (match, created_at);
    `,
  },
  {
    // G4: chuyển dư vẫn 'paid' + sổ tiền thừa; chuyển thiếu sinh QR mới đúng phần còn thiếu.
    name: '0020_transfer_overpayment_qr_amount',
    up: (s) => `
      ALTER TABLE ${s}.transfer_requests
        ADD COLUMN overpayment jsonb,
        ADD COLUMN qr_amount_vnd bigint;
      UPDATE ${s}.transfer_requests SET qr_amount_vnd = CASE WHEN status = 'partial' THEN remaining_vnd ELSE amount_vnd END;
      UPDATE ${s}.transfer_requests
        SET overpayment = jsonb_build_object('status', 'open', 'amountVnd', over_vnd), status = 'paid'
        WHERE status = 'overpaid';
      ALTER TABLE ${s}.transfer_requests
        ALTER COLUMN qr_amount_vnd SET NOT NULL,
        DROP CONSTRAINT transfer_requests_status_check,
        ADD CONSTRAINT transfer_requests_status_check CHECK (status IN ('pending','partial','paid','cancelled'));
    `,
  },
  {
    // Số 12–13: thuộc tính vật liệu thợ + nguồn giá; phiên nhập vật liệu từ file (theo mẫu / qua AI).
    name: '0021_material_attributes_imports',
    up: (s) => `
      ALTER TABLE ${s}.contractor_materials
        ADD COLUMN code text CHECK (length(code) <= 60),
        ADD COLUMN color text CHECK (length(color) <= 60),
        ADD COLUMN origin text CHECK (length(origin) <= 60),
        ADD COLUMN supplier text CHECK (length(supplier) <= 120),
        ADD COLUMN quoted_at date,
        ADD COLUMN price_source text NOT NULL DEFAULT 'manual' CHECK (price_source IN ('manual','document','user','catalog')),
        ADD COLUMN price_ref text,
        ADD COLUMN source text NOT NULL DEFAULT 'manual' CHECK (source IN ('manual','template','ai')),
        ADD COLUMN import_batch_id uuid;
      CREATE TABLE ${s}.material_imports (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        mode text NOT NULL CHECK (mode IN ('template','ai')),
        filename text NOT NULL,
        file_sha256 text NOT NULL,
        status text NOT NULL CHECK (status IN ('open','committed')),
        document jsonb,
        messages jsonb NOT NULL DEFAULT '[]',
        ai_state jsonb,
        ready boolean NOT NULL DEFAULT false,
        rows jsonb NOT NULL DEFAULT '[]',
        errors jsonb NOT NULL DEFAULT '[]',
        prompt_version text,
        model text,
        batch_id uuid,
        committed_at timestamptz,
        result jsonb,
        updated_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX material_imports_contractor ON ${s}.material_imports (contractor_id, created_at);
    `,
  },
  {
    // B6: tình trạng khu vực từ ảnh tường (model ViT ở vision, ADR-0012). Ảnh là ảnh dự án kind 'survey'.
    name: '0022_room_conditions',
    up: (s) => `
      CREATE TABLE ${s}.room_conditions (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        room_id uuid NOT NULL UNIQUE REFERENCES ${s}.rooms(id) ON DELETE CASCADE,
        unchecked_labels jsonb NOT NULL DEFAULT '[]',
        confirmed_at timestamptz,
        confirmed_by text,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz
      );
      CREATE INDEX room_conditions_project ON ${s}.room_conditions (project_id);
      CREATE TABLE ${s}.room_condition_photos (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        room_id uuid NOT NULL REFERENCES ${s}.rooms(id) ON DELETE CASCADE,
        condition_id uuid NOT NULL REFERENCES ${s}.room_conditions(id) ON DELETE CASCADE,
        photo_id uuid NOT NULL REFERENCES ${s}.photos(id),
        batch_id uuid NOT NULL,
        status text NOT NULL CHECK (status IN ('processing','done','failed')),
        result jsonb,
        model text,
        error text,
        removed_at timestamptz,
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        started_at timestamptz,
        finished_at timestamptz
      );
      CREATE INDEX room_condition_photos_project ON ${s}.room_condition_photos (project_id, created_at);
    `,
  },
  {
    // C7: đại lý / cửa hàng thợ đã lưu từ kết quả tìm cửa hàng (bản chụp, ADR-0014).
    name: '0023_saved_shops',
    up: (s) => `
      CREATE TABLE ${s}.saved_shops (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        provider text NOT NULL CHECK (length(provider) <= 20),
        place_key text NOT NULL CHECK (length(place_key) <= 300),
        cid text CHECK (cid ~ '^[0-9]{1,30}$'),
        name text NOT NULL CHECK (length(name) BETWEEN 1 AND 200),
        address text NOT NULL DEFAULT '' CHECK (length(address) <= 300),
        lat double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
        lng double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
        phone text CHECK (length(phone) <= 40),
        website text CHECK (length(website) <= 500),
        category text CHECK (length(category) <= 120),
        rating numeric(2,1) CHECK (rating BETWEEN 0 AND 5),
        rating_count int NOT NULL DEFAULT 0 CHECK (rating_count >= 0),
        note text CHECK (length(note) <= 500),
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz,
        UNIQUE (contractor_id, place_key)
      );
    `,
  },
  {
    // C7: giờ mở cửa của đại lý đã lưu (bản chụp), để tab Đã lưu vẫn hiện đang mở / đã đóng.
    name: '0024_saved_shop_hours',
    up: (s) => `ALTER TABLE ${s}.saved_shops ADD COLUMN opening_hours jsonb;`,
  },
  {
    // C6 [1]: lịch sử giá vật liệu thợ. Mốc đầu cho vật liệu đang có = giá hiện tại.
    name: '0025_material_price_history',
    up: (s) => `
      CREATE TABLE ${s}.material_price_history (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        material_id uuid NOT NULL REFERENCES ${s}.contractor_materials(id) ON DELETE CASCADE,
        unit_price_vnd bigint NOT NULL CHECK (unit_price_vnd > 0),
        price_source text NOT NULL CHECK (price_source IN ('manual','document','user','catalog')),
        price_ref text,
        quoted_at date,
        supplier text,
        via text NOT NULL CHECK (via IN ('manual','template','ai','catalog')),
        import_batch_id uuid,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX material_price_history_material ON ${s}.material_price_history (material_id, created_at);
      INSERT INTO ${s}.material_price_history
        (id, contractor_id, material_id, unit_price_vnd, price_source, price_ref, quoted_at, supplier, via, import_batch_id, created_at)
      SELECT gen_random_uuid(), contractor_id, id, unit_price_vnd, price_source, price_ref, quoted_at, supplier,
             CASE WHEN price_source = 'catalog' THEN 'catalog' ELSE source END, import_batch_id, coalesce(updated_at, created_at)
      FROM ${s}.contractor_materials;
    `,
  },
  {
    // E7 [1]: cuộc chat, tin nhắn và tệp đính kèm.
    name: '0026_chats',
    up: (s) => `
      CREATE TABLE ${s}.chat_conversations (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        client_id uuid NOT NULL UNIQUE REFERENCES ${s}.clients(id) ON DELETE CASCADE,
        contractor_last_read_seq bigint NOT NULL DEFAULT 0,
        client_last_read_seq bigint NOT NULL DEFAULT 0,
        last_message_seq bigint NOT NULL DEFAULT 0,
        last_message_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX chat_conversations_contractor ON ${s}.chat_conversations (contractor_id, last_message_at DESC);
      CREATE TABLE ${s}.chat_messages (
        id uuid PRIMARY KEY,
        seq bigserial UNIQUE,
        conversation_id uuid NOT NULL REFERENCES ${s}.chat_conversations(id) ON DELETE CASCADE,
        sender_uid text NOT NULL,
        sender_role text NOT NULL CHECK (sender_role IN ('contractor','client')),
        client_msg_id text NOT NULL CHECK (length(client_msg_id) BETWEEN 1 AND 64),
        text text CHECK (length(text) <= 4000),
        reply_to_id uuid REFERENCES ${s}.chat_messages(id),
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (conversation_id, sender_uid, client_msg_id)
      );
      CREATE INDEX chat_messages_conv_seq ON ${s}.chat_messages (conversation_id, seq);
      CREATE TABLE ${s}.chat_attachments (
        id uuid PRIMARY KEY,
        conversation_id uuid NOT NULL REFERENCES ${s}.chat_conversations(id) ON DELETE CASCADE,
        message_id uuid REFERENCES ${s}.chat_messages(id),
        uploaded_by text NOT NULL,
        kind text NOT NULL CHECK (kind IN ('image','audio','file')),
        public_id text NOT NULL,
        resource_type text NOT NULL CHECK (resource_type IN ('image','video','raw')),
        version bigint NOT NULL,
        format text NOT NULL,
        bytes int NOT NULL CHECK (bytes > 0),
        width int, height int, duration_ms int,
        file_name text CHECK (length(file_name) <= 200),
        mime text,
        sha256 text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE INDEX chat_attachments_message ON ${s}.chat_attachments (message_id);
    `,
  },
  {
    // G4 [1]: phát sinh nhập số tiền. Các phát sinh cũ đều theo hạng mục.
    name: '0027_manual_change_orders',
    up: (s) => `
      ALTER TABLE ${s}.change_orders
        ADD COLUMN kind text NOT NULL DEFAULT 'items' CHECK (kind IN ('items','manual')),
        ADD COLUMN title text CHECK (length(title) <= 200),
        ADD COLUMN exported_at timestamptz,
        ADD COLUMN transfer_request_id uuid;
    `,
  },
  {
    // G4 [1]: bằng chứng nhận tiền mặt và tin hệ thống thanh toán.
    name: '0028_cash_proof_system_messages',
    up: (s) => `
      ALTER TABLE ${s}.bank_transactions
        DROP CONSTRAINT bank_transactions_provider_check,
        ADD CONSTRAINT bank_transactions_provider_check CHECK (provider IN ('sepay','simulator','cash')),
        ADD COLUMN proof jsonb;
      ALTER TABLE ${s}.chat_messages
        DROP CONSTRAINT chat_messages_sender_role_check,
        ADD CONSTRAINT chat_messages_sender_role_check CHECK (sender_role IN ('contractor','client','system')),
        ADD COLUMN system jsonb;
    `,
  },
  {
    // G4: idempotency lớp 2: cùng 1 giao dịch ngân hàng (mã tham chiếu của ngân hàng trên 1 tài khoản) chỉ ghi 1 lần,
    // kể cả khi SePay đồng bộ lại với id khác. Lớp 1 vẫn là UNIQUE (provider, provider_tx_id).
    name: '0029_bank_tx_reference_unique',
    up: (s) => `
      CREATE UNIQUE INDEX bank_transactions_bank_ref ON ${s}.bank_transactions (account_number, reference_code)
        WHERE provider = 'sepay' AND reference_code IS NOT NULL AND reference_code <> '';
    `,
  },
  {
    /** C6 [1]: lưu từng file, giữ document trên phiên làm bảng gộp cho /source và AI. */
    name: '0030_material_import_files',
    up: (s) => `
      CREATE TABLE ${s}.material_import_files (
        id uuid PRIMARY KEY,
        import_id uuid NOT NULL REFERENCES ${s}.material_imports(id) ON DELETE CASCADE,
        position int NOT NULL CHECK (position >= 0),
        name text NOT NULL,
        mime text,
        size_bytes int CHECK (size_bytes > 0),
        storage_url text,
        storage_public_id text,
        thumbnail_url text,
        status text NOT NULL CHECK (status IN ('uploaded','extracting','ready','failed')),
        error text,
        document jsonb,
        created_at timestamptz NOT NULL DEFAULT now(),
        UNIQUE (import_id, position)
      );
      INSERT INTO ${s}.material_import_files (id, import_id, position, name, status, document, created_at)
        SELECT gen_random_uuid(), id, 0, filename, 'ready', document, created_at
        FROM ${s}.material_imports WHERE document IS NOT NULL AND document <> 'null'::jsonb;
    `,
  },
  {
    /** B1 [2.2]: khóa vùng dự án cũ sau khi chuyển toàn bộ Hà Nội sang Đà Nẵng. */
    name: '0031_project_region_source',
    up: (s) => `
      ALTER TABLE ${s}.projects ADD COLUMN region_source text NOT NULL DEFAULT 'address'
        CHECK (region_source IN ('address', 'manual'));
      UPDATE ${s}.projects SET region_source = 'manual',
        region = CASE WHEN region = 'ha-noi' THEN 'da-nang' ELSE region END;
    `,
  },
  {
    // C8: từ khoá tìm gần đây ở Thị trường (không lưu giá) + vật liệu lưu từ Thị trường (source / via = 'market').
    name: '0032_market_searches',
    up: (s) => `
      CREATE TABLE ${s}.market_searches (
        id uuid PRIMARY KEY,
        contractor_id text NOT NULL,
        query text NOT NULL CHECK (length(query) BETWEEN 1 AND 100),
        query_key text NOT NULL,
        searched_at timestamptz NOT NULL,
        UNIQUE (contractor_id, query_key)
      );
      ALTER TABLE ${s}.contractor_materials DROP CONSTRAINT contractor_materials_source_check,
        ADD CONSTRAINT contractor_materials_source_check CHECK (source IN ('manual','template','ai','market'));
      ALTER TABLE ${s}.material_price_history DROP CONSTRAINT material_price_history_via_check,
        ADD CONSTRAINT material_price_history_via_check CHECK (via IN ('manual','template','ai','catalog','market'));
    `,
  },
  {
    /** F1 [1]: nhật ký theo ngày và nhãn ảnh. 0033 dành cho B4. */
    name: '0034_progress_day',
    up: (s) => `
      ALTER TABLE ${s}.progress_updates
        ADD COLUMN work_date date,
        ADD COLUMN workers int CHECK (workers BETWEEN 0 AND 100),
        ADD COLUMN photo_tags jsonb NOT NULL DEFAULT '[]';
    `,
  },
  {
    /** F1 [3]: xác nhận thay và nguồn yêu cầu sửa báo giá đã gửi. */
    name: '0035_on_behalf',
    up: (s) => `
      ALTER TABLE ${s}.quotes ADD COLUMN on_behalf jsonb,
        ADD COLUMN revised_by text CHECK (revised_by = 'contractor');
      ALTER TABLE ${s}.change_orders ADD COLUMN on_behalf jsonb;
      ALTER TABLE ${s}.milestones ADD COLUMN on_behalf jsonb;
      ALTER TABLE ${s}.projects ADD COLUMN handover_on_behalf jsonb;
    `,
  },
  {
    /** F1 [6]: ngày tính cả hai đầu, % đọc từ dự án. */
    name: '0036_schedules',
    up: (s) => `
      CREATE TABLE ${s}.schedules (
        id uuid PRIMARY KEY,
        project_id uuid NOT NULL UNIQUE REFERENCES ${s}.projects(id) ON DELETE CASCADE,
        quote_id uuid NOT NULL REFERENCES ${s}.quotes(id),
        work_sunday boolean NOT NULL,
        workers int NOT NULL CHECK (workers BETWEEN 1 AND 100),
        created_by text NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        revision int NOT NULL DEFAULT 1
      );
      CREATE TABLE ${s}.schedule_tasks (
        id uuid PRIMARY KEY,
        schedule_id uuid NOT NULL REFERENCES ${s}.schedules(id) ON DELETE CASCADE,
        ref text NOT NULL,
        kind text NOT NULL CHECK (kind IN ('line','free','change_order')),
        line_index int CHECK (line_index >= 0),
        change_order_id uuid REFERENCES ${s}.change_orders(id),
        name text NOT NULL,
        start_date date NOT NULL,
        end_date date NOT NULL CHECK (end_date >= start_date),
        workers int NOT NULL CHECK (workers BETWEEN 1 AND 100),
        labor_cong numeric CHECK (labor_cong >= 0),
        day_kind text NOT NULL CHECK (day_kind IN ('work','wait')),
        basis text NOT NULL CHECK (basis IN ('norm','default','manual')),
        done_at timestamptz,
        sort int NOT NULL,
        created_at timestamptz NOT NULL DEFAULT now(),
        CHECK ((kind = 'line') = (line_index IS NOT NULL)),
        CHECK ((kind = 'change_order') = (change_order_id IS NOT NULL)),
        UNIQUE (schedule_id, ref),
        UNIQUE (schedule_id, line_index),
        UNIQUE (schedule_id, change_order_id)
      );
    `,
  },
];

/** Tạo schema nếu chưa có rồi chạy các migration chưa chạy, mỗi cái trong 1 transaction. */
export async function migrate(db: Kysely<unknown>, schema: string): Promise<string[]> {
  if (!/^[a-z_][a-z0-9_]*$/.test(schema)) throw new Error(`Tên schema không hợp lệ: ${schema}`);
  await sql.raw(`CREATE SCHEMA IF NOT EXISTS ${schema}`).execute(db);
  await sql
    .raw(`CREATE TABLE IF NOT EXISTS ${schema}._migrations (name text PRIMARY KEY, run_at timestamptz NOT NULL DEFAULT now())`)
    .execute(db);
  const done = new Set(
    (await sql.raw<{ name: string }>(`SELECT name FROM ${schema}._migrations`).execute(db)).rows.map((r) => r.name),
  );
  const ran: string[] = [];
  for (const m of MIGRATIONS) {
    if (done.has(m.name)) continue;
    await db.transaction().execute(async (trx) => {
      await sql.raw(m.up(schema)).execute(trx);
      await sql`INSERT INTO ${sql.table(`${schema}._migrations`)} (name) VALUES (${m.name})`.execute(trx);
    });
    ran.push(m.name);
  }
  return ran;
}
