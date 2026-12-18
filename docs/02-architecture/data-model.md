# Mô hình dữ liệu (PostgreSQL, schema `app`)

ADR-0006. Bảng thật + ràng buộc: `services/gateway/src/store/pg/migrations.ts`. Danh sách dưới là tên trường
ở API (camelCase); cột trong DB là snake_case, mỗi collection = 1 bảng, `rooms` là bảng riêng.

Tiền: số nguyên **đồng** (`int`). Khối lượng: chuỗi decimal (`"12.50"`) để không mất chính xác.
Thời gian: ISO 8601 UTC.

Place (kiểu địa điểm dùng chung, Postgres DOMAIN `place` trên jsonb, ADR-0008):
`{lat, lng, addressText, placeId?, provider?(mapbox|nominatim|fake), source(map|gps|search|manual)}`

```
users/{uid}                  role(contractor|client), phoneE164?, emailLower?, displayName? (uid Firebase; vai trò chọn 1 lần)
contractors/{uid}            displayName, phoneE164?, emailLower?, companyName?, address?, officeLocation?:Place, taxCode?,
                             logo?{publicId,version,format}, priceRegion? (khu vực giá mặc định), specialties[]? (chuyên môn),
                             createdAt, updatedAt
contractor_materials/{id}    contractorId, categoryId (nhóm C1), name, brand?, spec?, unit (theo nhóm), unitPriceVnd (chưa VAT),
                             note? (nguồn giá), photo?{publicId,version,format}, createdAt, updatedAt?
material_price_history/{id}  contractorId, materialId, unitPriceVnd, priceSource, priceRef?, quotedAt?, supplier?,
                             via(manual|template|ai|catalog), importBatchId?, createdAt
clients/{clientId}           contractorId, name, phoneE164?, emailLower?, linkedUid?, createdAt
projects/{projectId}         contractorId, clientId, clientUid?, name, address, location?:Place,
                             region, status, rooms[],
                             contract?{quoteId, amountVnd, signedAt, changeOrdersVnd?, totalVnd?}, progress?{lines[], overallPct},
                             handedOverAt?, warrantyUntil?, closedAt?, createdAt
  rooms[]                    id, name, kind (loại khu vực, UI "Khu vực"), measurementId? (số đo đã xác nhận đang dùng) — mảng trong project
  measurements/{id}          roomId, status, source(photo|manual), lengthM, widthM, heightM, aiResult{...,errorPct,mode},
                             openings[{name,widthM,heightM,count}], areas{floorM2,ceilingM2,wallNetM2,...}, notes[],
                             error?, photoIds[]?, createdBy, confirmedBy?, confirmedAt?
  estimates/{id}       name? (C4 phương án),       items[{roomId, roomName, surface, work, quantity, measurementId, priceOverrides}],
                             markup{overheadPct,profitPct,vatPct}, result (CalcResponse camelCase), createdBy
  quotes/{quoteId}           version, status, estimateId, priceTier(min|median|max), lines[] (snapshot từ dự toán), totals{},
                             warnings[], amountVnd (= totals.total[priceTier]), terms{paymentPlan[{name,percent,trigger,retention?}],
                             warrantyMonths, validDays, exclusions, notes}, sentAt?, validUntil?, respondedAt?, clientNote?,
                             approvedAt?, approvedBy?, snapshotHash?, previousId?, createdBy
  changeOrders/{id}          seq, status, reason, lines[{changeType: add|remove, roomId?, room, surface, work, quantity, priceOverrides}],
                             photoIds[] (photos kind=survey|progress), legacyPhotos[]?, delta{min,median,max}, deltaVnd (mức giá HĐ), deduction?{appliedVnd, refundVnd, milestones[]}, warnings[], sentAt?, respondedAt?, clientNote?
  milestones/{id}            quoteId? | changeOrderId?, seq, name, percent?, amountVnd (estimator chia; F3 giảm trừ vào), originalAmountVnd?, adjustments[]?, trigger{type:signing|progress|status},
                             retention?, status, dueAt?, paidAt?, paidNote?, proofPhotoIds[] (photos kind=payment), legacyProofPhotos[]?, confirmedAt?
  progressUpdates/{id}       changes[{index, percent}], overallPct, note?, photoIds[] (photos kind=progress), legacyPhotos[]? (chuỗi cũ, chỉ đọc), createdBy   (project.progress giữ trạng thái hiện tại)
  photos/{id}                roomId?, kind(measure|survey|progress|handover|preview), publicId (Cloudinary), version, width?, height?,
                             bytes, format, sha256 (UNIQUE theo dự án), uploadedBy, takenAt?, hasMarker?
  previews/{id}              C3: roomId?, sourcePhotoId, surfaces{floor?,wall?,ceiling?: mã mẫu}, status(processing|done|failed),
                             beforePhotoId?, afterPhotoId? (photos kind=preview), applied[{surface,textureId,coveragePct}], notes[],
                             mode?, error?, createdBy, finishedAt?
  assistantConversations/{id} C5: createdBy, title?, status(active|finalized), stage(gather|review|offer_image|done),
                             messages[{id, role, at, text?, photoId?, event?, contents[], promptVersion?, model?}],
                             proposal[{roomId, surface, work, resourceId, materialId? | contractorMaterialId?, reason?,
                             alternatives[]?, editedByUser?}], imagePhotoId?, finalizedAt?   (giá không lưu, tra catalog khi đọc)
  reviews/{id}               H4: projectId (UNIQUE), contractorId, clientUid, rating 1–5, quality?, punctuality?, communication?,
                             comment?, reply?, repliedAt?, updatedAt?
  warrantyClaims/{id}        H3: seq, status(open|accepted|rejected|resolved|closed), note, location?, photoId?, visitAt?,
                             contractorNote?, resolveNote?, resolvePhotoId?, rejectReason?, reopenCount, resolvedAt?, closedAt?
  punchItems/{id}            seq, status, note, location?, photoId?, fixNote?, fixPhotoId? (photos kind=handover|progress), legacyPhoto?/legacyFixPhoto? (chuỗi cũ), fixedAt?, closedAt?, reopenCount, createdBy
invites/{inviteId}           projectId, contractorId, clientId, phoneE164?, emailLower?, status, createdAt, respondedAt?
chat_conversations/{id}     contractorId, clientId (UNIQUE), lastMessageSeq, lastMessageAt?,
                             contractorLastReadSeq, clientLastReadSeq, createdAt
chat_messages/{id}          conversationId, seq, senderUid, senderRole, clientMsgId, text?, createdAt
chat_attachments/{id}       conversationId, messageId?, kind, publicId, version, format, resourceType,
                             bytes, width?, height?, mime?, fileName?, durationMs?, uploadedBy, createdAt
norms (data/norms/*.json)    nằm trong repo, estimator đọc
prices (data/prices/*.json)  nằm trong repo, có region + period + source
```

Index cần: `invites(phoneE164,status)`, `invites(emailLower,status)`, `projects(contractorId)`, `projects(clientUid)`.
