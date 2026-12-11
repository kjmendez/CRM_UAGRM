import 'dotenv/config';
import { runner } from 'node-pg-migrate';
import { loadConfig } from '../src/config/env.js';

const config = loadConfig();

await runner({
  databaseUrl: config.DATABASE_URL,
  dir: 'db/migrations',
  direction: 'up',
  migrationsTable: 'pgmigrations',
  schema: 'public',
  migrationsSchema: 'public',
  checkOrder: true,
});
