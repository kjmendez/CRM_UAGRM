import type { FastifyReply, FastifyRequest } from 'fastify';
import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { AuthService } from '../../../modules/auth/application/auth-service.js';
import { roles } from '../../../shared/kernel/actor.js';
import { ServiceUnavailableError, UnauthorizedError } from '../../../shared/kernel/errors.js';
import type { DB } from '../../../shared/db/types.js';

function bearerToken(request: FastifyRequest): string {
  const match = request.headers.authorization?.match(/^Bearer ([^\s]+)$/);
  if (!match?.[1]) throw new UnauthorizedError();
  return match[1];
}

export class AuthController {
  constructor(
    private readonly auth: AuthService | null,
    private readonly db: Kysely<DB> | undefined,
  ) {}

  login = async (request: FastifyRequest, reply: FastifyReply) => {
    if (!this.auth) throw new ServiceUnavailableError();
    const result = await this.auth.login(request.body);
    return reply.code(200).send({ data: result });
  };

  me = async (request: FastifyRequest) => {
    if (!this.auth || !this.db) throw new ServiceUnavailableError();
    request.actor = await this.auth.authenticate(bearerToken(request));
    const result = await sql<{
      usuarioId: number;
      nombreCompleto: string;
      correo: string;
      rol: string;
    }>`
      SELECT u.usuario_id, u.nombre_completo, u.correo, c.clave AS rol
      FROM crm.usuarios u
      JOIN crm.conceptos c ON c.concepto_id = u.rol_id AND c.codigo = 99
      WHERE u.usuario_id = ${request.actor.usuarioId} AND u.activo
    `.execute(this.db);
    const user = result.rows[0];
    const role = z.enum(roles).safeParse(user?.rol);
    if (!user || !role.success) throw new UnauthorizedError();
    return {
      data: {
        id: user.usuarioId,
        nombreCompleto: user.nombreCompleto,
        correo: user.correo,
        rol: role.data,
      },
    };
  };

  changePassword = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    const actor = await this.auth.authenticate(bearerToken(request));
    await this.auth.changePassword(actor, request.body);
    return { data: { cambiada: true } };
  };

  refresh = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    return { data: await this.auth.refresh(request.body) };
  };

  logout = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    await this.auth.logout(request.body);
    return { data: { cerrada: true } };
  };

  logoutAll = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    const actor = await this.auth.authenticate(bearerToken(request));
    await this.auth.logoutAll(actor);
    return { data: { cerradas: true } };
  };

  requestPasswordReset = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    const result = await this.auth.requestPasswordReset(request.body);
    return { data: result };
  };

  resetPassword = async (request: FastifyRequest) => {
    if (!this.auth) throw new ServiceUnavailableError();
    await this.auth.resetPassword(request.body);
    return { data: { restablecida: true } };
  };
}
