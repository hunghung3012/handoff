import { describe, expect, it } from 'vitest';
import { testApp } from './helpers.js';

describe('tài liệu API (Swagger / openapi.json cho Postman)', () => {
  it('dev: openapi.json không cần đăng nhập, liệt kê route tự động, có thân mẫu cho luồng AI', async () => {
    const app = await testApp();
    const r = await app.inject({ method: 'GET', url: '/v1/openapi.json' });
    expect(r.statusCode).toBe(200);
    const doc = r.json();
    expect(doc.openapi).toBe('3.1.0');
    expect(doc.components.securitySchemes.devUser).toMatchObject({ in: 'header', name: 'X-Dev-User' });
    // Route có tham số đổi sang {id}; không có route WebSocket hay chính tài liệu.
    const imports = doc.paths['/v1/me/materials/imports/{id}/messages'].post;
    expect(imports.parameters[0]).toMatchObject({ name: 'id', in: 'path', required: true });
    expect(imports.requestBody.content['application/json'].schema.properties.text.type).toBe('string');
    expect(imports.tags).toEqual(['materials']);
    expect(doc.paths['/v1/me/materials/imports/{id}/files'].post.requestBody.content).toHaveProperty('multipart/form-data');
    expect(doc.paths['/v1/assistant/conversations/{id}/messages'].post.requestBody.content['application/json'].example.text).toBeTruthy();
    const retexture = '/v1/assistant/conversations/{id}/retexture';
    expect(doc.paths[retexture + '/inspect'].post.requestBody.content['application/json'].schema.required).toEqual(['photoId']);
    for (const path of [retexture, retexture + '/edit']) expect(doc.paths[path].post.responses['202']).toBeDefined();
    expect(doc.paths['/health'].get).toBeTruthy();
    expect(doc.paths['/v1/chats/ws']).toBeUndefined();
    expect(doc.paths['/v1/openapi.json']).toBeUndefined();
    expect(Object.keys(doc.paths).length).toBeGreaterThan(80);

    const ui = await app.inject({ method: 'GET', url: '/v1/docs' });
    expect(ui.statusCode).toBe(200);
    expect(ui.headers['content-type']).toContain('text/html');
    expect(ui.body).toContain('/v1/openapi.json');
    await app.close();
  });

  it('production (firebase, không đăng nhập ảo) hoặc API_DOCS=false: không có tài liệu', async () => {
    for (const env of [{ AUTH_MODE: 'firebase' }, { API_DOCS: 'false' }] as Record<string, string>[]) {
      const app = await testApp({ env });
      expect((await app.inject({ method: 'GET', url: '/v1/openapi.json' })).statusCode).toBe(404);
      expect((await app.inject({ method: 'GET', url: '/v1/docs' })).statusCode).toBe(404);
      await app.close();
    }
    const forced = await testApp({ env: { AUTH_MODE: 'firebase', API_DOCS: 'true' } });
    expect((await forced.inject({ method: 'GET', url: '/v1/openapi.json' })).statusCode).toBe(200);
    await forced.close();
  });
});
