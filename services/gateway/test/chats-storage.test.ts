import { describe, expect, it } from 'vitest';
import { createFakeStorage } from '../src/storage/file-storage.js';

/** E7 [2]: tệp dùng loại tài nguyên riêng, mặc định vẫn là ảnh. */
describe('FileStorage resourceType', () => {
  it('lưu và trả loại tài nguyên khi tải lên', async () => {
    const files = createFakeStorage();
    const image = await files.upload(Buffer.from([0xff, 0xd8]), { folder: 'test', publicId: 'image' });
    const audio = await files.upload(Buffer.from('audio'), { folder: 'test', publicId: 'audio', resourceType: 'video' });
    const document = await files.upload(Buffer.from('file'), { folder: 'test', publicId: 'file', resourceType: 'raw' });
    expect(image.resourceType).toBe('image');
    expect(audio.resourceType).toBe('video');
    expect(document.resourceType).toBe('raw');
    expect(files.resourceTypes.get(audio.publicId)).toBe('video');
    expect(files.resourceTypes.get(document.publicId)).toBe('raw');
  });
});
