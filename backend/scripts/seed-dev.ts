import 'dotenv/config';
import pg from 'pg';
import { loadConfig } from '../src/config/env.js';
import { readFile } from 'node:fs/promises';

const config = loadConfig();
if (config.NODE_ENV !== 'development') {
  throw new Error('Los datos de ejemplo solo se pueden cargar en NODE_ENV=development.');
}

const pool = new pg.Pool({
  connectionString: config.DATABASE_URL,
  options: '-c search_path=crm,public',
});

try {
  const seed = await readFile(new URL('../db/seeds/development.sql', import.meta.url), 'utf8');
  await pool.query(seed);
  process.stdout.write('Datos de desarrollo cargados.\n');
} finally {
  await pool.end();
}
