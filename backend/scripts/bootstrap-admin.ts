import 'dotenv/config';
import bcrypt from 'bcrypt';
import { sql } from 'kysely';
import { z } from 'zod';
import { loadConfig } from '../src/config/env.js';
import { createDatabase } from '../src/shared/db/client.js';

const bootstrapSchema = z.object({
  ADMIN_EMAIL: z.string().email(),
  ADMIN_NAME: z.string().trim().min(1).max(160),
  ADMIN_PASSWORD: z.string().min(10).max(72),
});

const config = loadConfig();
const { db, close } = createDatabase(config);

try {
  const input = bootstrapSchema.parse(process.env);
  const passwordHash = await bcrypt.hash(input.ADMIN_PASSWORD, 12);
  const result = await sql<{ usuario_id: number }>`
    INSERT INTO crm.usuarios (nombre_completo, correo, password_hash, rol_id)
    SELECT ${input.ADMIN_NAME}, lower(${input.ADMIN_EMAIL}), ${passwordHash},
           crm.fn_concepto_id(99, 'ADMIN')
    WHERE NOT EXISTS (
      SELECT 1 FROM crm.usuarios WHERE lower(correo) = lower(${input.ADMIN_EMAIL})
    )
    RETURNING usuario_id
  `.execute(db);

  if (!result.rows[0]) {
    throw new Error('El correo ya está registrado o el catálogo ADMIN no está disponible.');
  }
  process.stdout.write(`Usuario administrador creado (id ${result.rows[0].usuario_id}).\n`);
} finally {
  await close();
}
