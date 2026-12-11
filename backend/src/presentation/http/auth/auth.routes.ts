import type { FastifyInstance } from 'fastify';
import type { AppContainer } from '../../../main/container.js';
import type { DB } from '../../../shared/db/types.js';
import type { Kysely } from 'kysely';
import { AuthController } from './auth.controller.js';

export async function registerAuthRoutes(
  app: FastifyInstance,
  container: AppContainer,
  db?: Kysely<DB>,
): Promise<void> {
  const controller = new AuthController(container.auth, db);

  app.post('/api/v1/auth/login', {
    config: {
      rateLimit: {
        max: 5,
        timeWindow: '1 minute',
        keyGenerator: (request: { body: unknown; ip: string }) => {
          const body = request.body;
          const email = typeof body === 'object' && body !== null && 'correo' in body
            && typeof body.correo === 'string'
            ? body.correo.trim().toLowerCase()
            : '';
          return `${request.ip}:${email}`;
        },
      },
    },
  }, controller.login);
  app.get('/api/v1/auth/me', controller.me);
  app.post('/api/v1/auth/cambiar-contrasena', controller.changePassword);
  app.post('/api/v1/auth/refresh', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, controller.refresh);
  app.post('/api/v1/auth/cerrar-sesion', controller.logout);
  app.post('/api/v1/auth/cerrar-todas-las-sesiones', controller.logoutAll);
  app.post('/api/v1/auth/recuperar-contrasena', { config: { rateLimit: { max: 3, timeWindow: '15 minutes' } } }, controller.requestPasswordReset);
  app.post('/api/v1/auth/restablecer-contrasena', { config: { rateLimit: { max: 5, timeWindow: '15 minutes' } } }, controller.resetPassword);
}
