import bcrypt from 'bcrypt';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { SignJWT, jwtVerify } from 'jose';
import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { AppConfig } from '../../../config/env.js';
import { roles, type Actor, type Rol } from '../../../shared/kernel/actor.js';
import { DomainRuleError, UnauthorizedError } from '../../../shared/kernel/errors.js';
import { PgUnitOfWork } from '../../../shared/db/pg-unit-of-work.js';
import type { DB } from '../../../shared/db/types.js';

const actorSchema = z.object({
  usuarioId: z.number().int().positive(),
  rol: z.enum(roles),
});

const credentialSchema = z.object({
  correo: z.string().email().max(254),
  password: z.string().min(1).max(256),
});

const strongPassword = z.string().min(12, 'Use al menos 12 caracteres.').max(256).regex(/[a-z]/, 'Incluya una minúscula.').regex(/[A-Z]/, 'Incluya una mayúscula.').regex(/\d/, 'Incluya un número.').regex(/[^A-Za-z0-9]/, 'Incluya un símbolo.');
const changePasswordSchema = z.object({
  passwordActual: z.string().min(1).max(256),
  passwordNueva: strongPassword,
});
const refreshSchema = z.object({ refreshToken: z.string().min(32).max(512) });
const resetRequestSchema = z.object({ correo: z.string().email().max(254) });
const resetSchema = z.object({ token: z.string().min(32).max(512), passwordNueva: strongPassword });

function durationMs(value: string): number {
  const match = /^(\d+)\s*([smhd])$/.exec(value.trim());
  if (!match) throw new DomainRuleError('DURACION_INVALIDA', 'La duración de sesión configurada no es válida.');
  return Number(match[1]) * ({ s: 1_000, m: 60_000, h: 3_600_000, d: 86_400_000 } as const)[match[2] as 's' | 'm' | 'h' | 'd'];
}
const tokenHash = (token: string) => createHash('sha256').update(token).digest('hex');

export interface UserProfile {
  id: number;
  nombreCompleto: string;
  correo: string;
  rol: Rol;
}

export class AuthService {
  private readonly jwtSecret: Uint8Array;

  constructor(
    private readonly db: Kysely<DB>,
    private readonly config: AppConfig,
  ) {
    this.jwtSecret = new TextEncoder().encode(config.JWT_ACCESS_SECRET);
  }

  async login(input: unknown): Promise<{ accessToken: string; refreshToken: string; usuario: UserProfile }> {
    const credentials = credentialSchema.parse(input);
    const result = await sql<{
      usuarioId: number;
      nombreCompleto: string;
      correo: string;
      passwordHash: string;
      rol: string;
      activo: boolean;
    }>`
      SELECT u.usuario_id, u.nombre_completo, u.correo, u.password_hash,
             r.clave AS rol, u.activo
      FROM crm.usuarios u
      JOIN crm.conceptos r ON r.concepto_id = u.rol_id AND r.codigo = 99
      WHERE lower(u.correo) = lower(${credentials.correo})
      LIMIT 1
    `.execute(this.db);
    const user = result.rows[0];
    const passwordMatches = user ? await bcrypt.compare(credentials.password, user.passwordHash) : false;

    const role = z.enum(roles).safeParse(user?.rol);
    if (!user || !user.activo || !passwordMatches || !role.success) {
      throw new UnauthorizedError();
    }

    const actor = { usuarioId: user.usuarioId, rol: role.data };
    const uow = new PgUnitOfWork(this.db);
    await uow.run(actor, async (trx) => {
      await sql`UPDATE crm.usuarios SET ultimo_acceso = now() WHERE usuario_id = ${user.usuarioId}`.execute(trx);
    });
    const accessToken = await this.createAccessToken(actor);
    const refreshToken = await this.createRefreshToken(actor.usuarioId);

    return {
      accessToken,
      refreshToken,
      usuario: {
        id: user.usuarioId,
        nombreCompleto: user.nombreCompleto,
        correo: user.correo,
        rol: actor.rol,
      },
    };
  }

  private async createAccessToken(actor: Actor): Promise<string> {
    return new SignJWT({ rol: actor.rol }).setProtectedHeader({ alg: 'HS256' }).setSubject(String(actor.usuarioId)).setIssuedAt().setExpirationTime(this.config.JWT_ACCESS_TTL).sign(this.jwtSecret);
  }

  private async createRefreshToken(usuarioId: number): Promise<string> {
    const token = randomBytes(48).toString('base64url');
    await sql`INSERT INTO crm.sesiones_usuario(sesion_id,usuario_id,refresh_token_hash,expira_en) VALUES(${randomUUID()},${usuarioId},${tokenHash(token)},${new Date(Date.now() + durationMs(this.config.JWT_REFRESH_TTL))})`.execute(this.db);
    return token;
  }

  async refresh(input: unknown): Promise<{ accessToken: string; refreshToken: string; usuario: UserProfile }> {
    const { refreshToken } = refreshSchema.parse(input);
    const result = await sql<{ usuarioId: number; nombreCompleto: string; correo: string; rol: string; activo: boolean }>`
      SELECT u.usuario_id AS "usuarioId",u.nombre_completo AS "nombreCompleto",u.correo,c.clave AS rol,u.activo
      FROM crm.sesiones_usuario s JOIN crm.usuarios u ON u.usuario_id=s.usuario_id JOIN crm.conceptos c ON c.concepto_id=u.rol_id
      WHERE s.refresh_token_hash=${tokenHash(refreshToken)} AND s.revocada_en IS NULL AND s.expira_en>now()
    `.execute(this.db);
    const user = result.rows[0]; const role = z.enum(roles).safeParse(user?.rol);
    if (!user?.activo || !role.success) throw new UnauthorizedError();
    await sql`UPDATE crm.sesiones_usuario SET revocada_en=now() WHERE refresh_token_hash=${tokenHash(refreshToken)} AND revocada_en IS NULL`.execute(this.db);
    const actor = { usuarioId: user.usuarioId, rol: role.data };
    return { accessToken: await this.createAccessToken(actor), refreshToken: await this.createRefreshToken(user.usuarioId), usuario: { id: user.usuarioId, nombreCompleto: user.nombreCompleto, correo: user.correo, rol: role.data } };
  }

  async logout(input: unknown): Promise<void> {
    const { refreshToken } = refreshSchema.parse(input);
    await sql`UPDATE crm.sesiones_usuario SET revocada_en=now() WHERE refresh_token_hash=${tokenHash(refreshToken)} AND revocada_en IS NULL`.execute(this.db);
  }

  async logoutAll(actor: Actor): Promise<void> {
    await sql`UPDATE crm.sesiones_usuario SET revocada_en=now() WHERE usuario_id=${actor.usuarioId} AND revocada_en IS NULL`.execute(this.db);
  }

  async requestPasswordReset(input: unknown): Promise<{ solicitada: true; token?: string }> {
    const { correo } = resetRequestSchema.parse(input);
    const result = await sql<{ usuarioId: number }>`SELECT usuario_id AS "usuarioId" FROM crm.usuarios WHERE lower(correo)=lower(${correo}) AND activo`.execute(this.db);
    const user = result.rows[0];
    if (!user) return { solicitada: true };
    const token = randomBytes(48).toString('base64url');
    await sql`UPDATE crm.tokens_recuperacion_contrasena SET usado_en=now() WHERE usuario_id=${user.usuarioId} AND usado_en IS NULL`.execute(this.db);
    await sql`INSERT INTO crm.tokens_recuperacion_contrasena(token_id,usuario_id,token_hash,expira_en) VALUES(${randomUUID()},${user.usuarioId},${tokenHash(token)},${new Date(Date.now() + durationMs(this.config.PASSWORD_RESET_TTL))})`.execute(this.db);
    // El proveedor de correo consume este token en producción; nunca se expone fuera de desarrollo.
    return this.config.NODE_ENV === 'development' ? { solicitada: true, token } : { solicitada: true };
  }

  async resetPassword(input: unknown): Promise<void> {
    const data = resetSchema.parse(input);
    const row = await sql<{ usuarioId: number }>`SELECT usuario_id AS "usuarioId" FROM crm.tokens_recuperacion_contrasena WHERE token_hash=${tokenHash(data.token)} AND usado_en IS NULL AND expira_en>now() FOR UPDATE`.execute(this.db);
    const user = row.rows[0]; if (!user) throw new UnauthorizedError();
    const hash = await bcrypt.hash(data.passwordNueva, 12);
    await new PgUnitOfWork(this.db).run({ usuarioId: user.usuarioId, rol: 'ADMIN' }, async (trx) => {
      await sql`UPDATE crm.usuarios SET password_hash=${hash} WHERE usuario_id=${user.usuarioId}`.execute(trx);
      await sql`UPDATE crm.tokens_recuperacion_contrasena SET usado_en=now() WHERE token_hash=${tokenHash(data.token)}`.execute(trx);
      await sql`UPDATE crm.sesiones_usuario SET revocada_en=now() WHERE usuario_id=${user.usuarioId} AND revocada_en IS NULL`.execute(trx);
    });
  }

  async authenticate(token: string): Promise<Actor> {
    try {
      const { payload } = await jwtVerify(token, this.jwtSecret, { algorithms: ['HS256'] });
      const actor = actorSchema.parse({
        usuarioId: Number(payload.sub),
        rol: payload.rol,
      });
      const user = await sql<{ activo: boolean; rol: string }>`
        SELECT u.activo, c.clave AS rol
        FROM crm.usuarios u JOIN crm.conceptos c ON c.concepto_id = u.rol_id AND c.codigo = 99
        WHERE u.usuario_id = ${actor.usuarioId}
      `.execute(this.db);
      if (!user.rows[0]?.activo || user.rows[0].rol !== actor.rol) throw new UnauthorizedError();
      return actor;
    } catch {
      throw new UnauthorizedError();
    }
  }

  async changePassword(actor: Actor, input: unknown): Promise<void> {
    const data = changePasswordSchema.parse(input);
    if (data.passwordActual === data.passwordNueva) {
      throw new DomainRuleError('CONTRASENA_SIN_CAMBIOS', 'La nueva contraseña debe ser distinta a la actual.');
    }
    const result = await sql<{ passwordHash: string; activo: boolean }>`
      SELECT password_hash AS "passwordHash", activo FROM crm.usuarios WHERE usuario_id = ${actor.usuarioId}
    `.execute(this.db);
    const user = result.rows[0];
    if (!user?.activo || !await bcrypt.compare(data.passwordActual, user.passwordHash)) {
      throw new DomainRuleError('CREDENCIAL_ACTUAL_INVALIDA', 'La contraseña actual no es válida.');
    }
    const history = await sql<{ passwordHash: string }>`SELECT password_hash AS "passwordHash" FROM crm.historial_contrasenas WHERE usuario_id=${actor.usuarioId} ORDER BY creada_en DESC LIMIT 5`.execute(this.db);
    if ((await Promise.all([user.passwordHash, ...history.rows.map((item) => item.passwordHash)].map((hash) => bcrypt.compare(data.passwordNueva, hash)))).some(Boolean)) {
      throw new DomainRuleError('CONTRASENA_REUTILIZADA', 'No puede reutilizar ninguna de sus últimas cinco contraseñas.');
    }
    const passwordHash = await bcrypt.hash(data.passwordNueva, 12);
    await new PgUnitOfWork(this.db).run(actor, async (trx) => {
      await sql`INSERT INTO crm.historial_contrasenas(usuario_id,password_hash) VALUES(${actor.usuarioId},${user.passwordHash})`.execute(trx);
      await sql`UPDATE crm.usuarios SET password_hash = ${passwordHash} WHERE usuario_id = ${actor.usuarioId}`.execute(trx);
      await sql`UPDATE crm.sesiones_usuario SET revocada_en=now() WHERE usuario_id=${actor.usuarioId} AND revocada_en IS NULL`.execute(trx);
    });
  }
}
