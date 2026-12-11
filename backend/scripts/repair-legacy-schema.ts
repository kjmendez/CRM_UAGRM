import 'dotenv/config';
import { Client } from 'pg';

if (!process.env.DATABASE_URL) throw new Error('DATABASE_URL es requerida.');
const client = new Client({ connectionString: process.env.DATABASE_URL });
await client.connect();
await client.query('ALTER TABLE crm.contactos ADD COLUMN IF NOT EXISTS ciudad text;');
await client.end();
console.log('Esquema legado de contactos reparado.');
