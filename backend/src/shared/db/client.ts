import pg from 'pg';
import { CamelCasePlugin, Kysely, PostgresDialect } from 'kysely';
import type { AppConfig } from '../../config/env.js';
import type { DB } from './types.js';

pg.types.setTypeParser(20, (value) => Number(value));

export function createDatabase(config: AppConfig): {
  db: Kysely<DB>;
  close: () => Promise<void>;
} {
  const pool = new pg.Pool({
    connectionString: config.DATABASE_URL,
    max: config.DATABASE_POOL_MAX,
    idleTimeoutMillis: config.DATABASE_IDLE_TIMEOUT_MS,
    connectionTimeoutMillis: config.DATABASE_CONNECTION_TIMEOUT_MS,
    options: '-c search_path=crm,public',
  });
  const db = new Kysely<DB>({
    dialect: new PostgresDialect({ pool }),
    plugins: [new CamelCasePlugin()],
  });
  return { db, close: () => db.destroy() };
}
