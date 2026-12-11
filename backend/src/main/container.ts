import type { Kysely } from 'kysely';
import type { AppConfig } from '../config/env.js';
import { AuthService } from '../modules/auth/application/auth-service.js';
import { GestionarOportunidad } from '../modules/oportunidades/application/gestionar-oportunidad.js';
import { RegistrarConsulta } from '../modules/oportunidades/application/registrar-consulta.js';
import { GestionarTarea } from '../modules/seguimiento/application/gestionar-tarea.js';
import { RegistrarInteraccion } from '../modules/seguimiento/application/registrar-interaccion.js';
import type { DB } from '../shared/db/types.js';

/**
 * Composition root: application services are assembled here, not by HTTP
 * handlers. A missing database is supported so liveness checks can run during
 * startup, while protected routes respond with a controlled 503.
 */
export function createContainer(config: AppConfig, db?: Kysely<DB>) {
  return {
    auth: db ? new AuthService(db, config) : null,
    registrarConsulta: db ? new RegistrarConsulta(db) : null,
    gestionarOportunidad: db ? new GestionarOportunidad(db) : null,
    registrarInteraccion: db ? new RegistrarInteraccion(db) : null,
    gestionarTarea: db ? new GestionarTarea(db) : null,
  };
}

export type AppContainer = ReturnType<typeof createContainer>;
