import { buildApp } from '../src/app.js';
import type { PythonServices } from '../src/clients/python.js';
import { loadConfig } from '../src/config.js';

export const fakePython: PythonServices = {
  estimatorHealth: async () => ({ status: 'ok' }),
  visionHealth: async () => {
    throw new Error('down');
  },
  quoteCalc: async (body) => ({ echoed: body, totals: { total: { median: 4848133 } } }),
};

export async function testApp() {
  return buildApp({ config: loadConfig({}), python: fakePython });
}

export const THO = { 'x-dev-user': 'tho1:contractor' };
export const KHACH = { 'x-dev-user': 'kh1:client:0901234567:an@example.com' };
export const NGUOI_LA = { 'x-dev-user': 'kh2:client:0987654321' };
