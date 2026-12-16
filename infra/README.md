# infra

- `docker-compose.yml`: chạy 3 service backend bằng Docker (tuỳ chọn).
- Firebase chỉ dùng Auth (+ FCM sau này), không dùng Firestore (ADR-0006), nên không có rules Firestore.
- Sau này: `firebase.json`, cấu hình deploy (Cloud Run cho gateway + Python).
