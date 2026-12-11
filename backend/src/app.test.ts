import { afterEach, describe, expect, it } from 'vitest';
import { createApp } from './app.js';
import type { AppConfig } from './config/env.js';

const config: AppConfig = {
  NODE_ENV: 'test',
  PORT: 3000,
  DATABASE_URL: 'postgres://localhost/test',
  DATABASE_POOL_MAX: 5,
  DATABASE_IDLE_TIMEOUT_MS: 30_000,
  DATABASE_CONNECTION_TIMEOUT_MS: 5_000,
  JWT_ACCESS_SECRET: 'test-secret-with-more-than-thirty-two-characters',
  JWT_ACCESS_TTL: '15m',
  JWT_REFRESH_TTL: '30d',
  CORS_ORIGIN: 'http://localhost:5173',
  LOG_LEVEL: 'silent',
  DOCUMENT_STORAGE_PATH: './.test-documents',
  DOCUMENT_MAX_BYTES: 10 * 1024 * 1024,
  DOCUMENTS_REQUIRE_ANTIVIRUS: false,
  PASSWORD_RESET_TTL: '30m',
  STORAGE_PROVIDER: 'local',
  WHATSAPP_PROVIDER: 'none',
};

describe('API health routes', () => {
  let app: Awaited<ReturnType<typeof createApp>> | undefined;

  afterEach(async () => {
    await app?.close();
    app = undefined;
  });

  it('reports liveness without requiring PostgreSQL', async () => {
    app = await createApp({ config });
    const response = await app.inject({ method: 'GET', url: '/health/live' });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toEqual({ status: 'ok' });
  });

  it('reports readiness as unavailable until PostgreSQL is configured', async () => {
    app = await createApp({ config });
    const response = await app.inject({ method: 'GET', url: '/health/ready' });
    expect(response.statusCode).toBe(503);
    expect(response.json()).toMatchObject({ status: 'not_ready', database: 'not_configured' });
  });

  it('wires the auth router and preserves controlled errors without PostgreSQL', async () => {
    app = await createApp({ config });
    const response = await app.inject({
      method: 'POST',
      url: '/api/v1/auth/login',
      payload: { correo: 'admin@example.com', password: 'secret' },
    });

    expect(response.statusCode).toBe(503);
    expect(response.headers['content-type']).toContain('application/problem+json');
    expect(response.json()).toMatchObject({ title: 'SERVICIO_NO_DISPONIBLE' });
  });
});
