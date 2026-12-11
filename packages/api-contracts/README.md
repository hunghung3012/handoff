# api-contracts

`openapi.yaml`: hợp đồng gateway. Xem nhanh: dán vào https://editor.swagger.io.
Estimator và vision tự sinh OpenAPI tại `http://localhost:8001/docs`, `http://localhost:8002/docs`.

Sau này sinh type tự động:
- TypeScript: `npx openapi-typescript openapi.yaml -o ../../services/gateway/src/generated/api.ts`
- Dart: `openapi-generator` (dart-dio)
