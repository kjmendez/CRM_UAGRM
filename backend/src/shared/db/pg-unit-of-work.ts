import { sql, type Kysely } from 'kysely';
import type { Actor } from '../kernel/actor.js';
import type { DB } from './types.js';

export class PgUnitOfWork {
  constructor(private readonly db: Kysely<DB>) {}

  run<T>(actor: Actor, work: (trx: Kysely<DB>) => Promise<T>): Promise<T> {
    return this.db.transaction().execute(async (trx) => {
      await sql`select set_config('app.usuario_id', ${String(actor.usuarioId)}, true)`.execute(trx);
      return work(trx);
    });
  }
}
