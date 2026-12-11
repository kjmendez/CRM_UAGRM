import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { Actor } from '../../../shared/kernel/actor.js';
import { ConflictError, ForbiddenError, NotFoundError } from '../../../shared/kernel/errors.js';
import { PgUnitOfWork } from '../../../shared/db/pg-unit-of-work.js';
import type { DB } from '../../../shared/db/types.js';

export const tareasQuerySchema = z.object({
  mias: z.coerce.boolean().optional(), estado: z.enum(['PENDIENTE', 'COMPLETADA', 'CANCELADA']).optional(),
  vencidas: z.coerce.boolean().optional(), hoy: z.coerce.boolean().optional(),
  page: z.coerce.number().int().min(1).default(1), pageSize: z.coerce.number().int().min(1).max(100).default(25),
}).strict();

interface Tarea { tarea_id: number; responsable_id: number; estado: string }

export class GestionarTarea {
  private readonly uow: PgUnitOfWork;
  constructor(private readonly db: Kysely<DB>) { this.uow = new PgUnitOfWork(db); }

  private async find(id: number, trx: Kysely<DB>): Promise<Tarea> {
    const result = await sql<Tarea>`SELECT t.tarea_id, t.responsable_id, c.clave AS estado FROM crm.tareas_seguimiento t JOIN crm.conceptos c ON c.concepto_id = t.estado_tarea_id WHERE t.tarea_id = ${id}`.execute(trx);
    const row = result.rows[0]; if (!row) throw new NotFoundError('La tarea'); return row;
  }
  private assertCanManage(actor: Actor, task: Tarea): void {
    if (actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR' || task.responsable_id === actor.usuarioId) return;
    throw new ForbiddenError();
  }
  async cambiarEstado(actor: Actor, id: number, state: 'COMPLETADA' | 'CANCELADA') {
    return this.uow.run(actor, async (trx) => {
      const task = await this.find(id, trx); this.assertCanManage(actor, task);
      if (task.estado !== 'PENDIENTE') throw new ConflictError('TAREA_NO_PENDIENTE', 'La tarea ya fue finalizada.');
      await sql`UPDATE crm.tareas_seguimiento SET estado_tarea_id = crm.fn_concepto_id(8, ${state}) WHERE tarea_id = ${id}`.execute(trx);
      return { id, estado: state };
    });
  }
  async listar(actor: Actor, raw: unknown) {
    const query = tareasQuerySchema.parse(raw);
    const onlyMine = actor.rol === 'ASESOR_COMERCIAL' || query.mias === true;
    const result = await sql<{ tareaId: number; oportunidadId: number; responsableId: number; responsableNombre: string; descripcion: string; fechaProgramada: Date; estado: string; vencida: boolean; total: number }>`
      SELECT t.tarea_id, t.oportunidad_id, t.responsable_id, u.nombre_completo AS responsable_nombre, t.descripcion, t.fecha_programada, c.clave AS estado,
             count(*) OVER() AS total,
             (c.clave = 'PENDIENTE' AND t.fecha_programada < now()) AS vencida
      FROM crm.tareas_seguimiento t JOIN crm.conceptos c ON c.concepto_id = t.estado_tarea_id JOIN crm.usuarios u ON u.usuario_id = t.responsable_id
      WHERE (${onlyMine} = false OR t.responsable_id = ${actor.usuarioId})
        AND (${query.estado ?? null}::text IS NULL OR c.clave = ${query.estado ?? null})
        AND (${query.vencidas ?? false} = false OR (c.clave = 'PENDIENTE' AND t.fecha_programada < now()))
        AND (${query.hoy ?? false} = false OR (t.fecha_programada AT TIME ZONE 'America/La_Paz')::date = (now() AT TIME ZONE 'America/La_Paz')::date)
      ORDER BY t.fecha_programada ASC, t.tarea_id ASC
      LIMIT ${query.pageSize} OFFSET ${(query.page - 1) * query.pageSize}
    `.execute(this.db);
    return {
      data: result.rows.map((row) => ({ id: row.tareaId, oportunidadId: row.oportunidadId, responsable: { id: row.responsableId, nombre: row.responsableNombre }, descripcion: row.descripcion, fechaProgramada: row.fechaProgramada, estado: row.estado, vencida: row.vencida })),
      meta: { total: result.rows[0]?.total ?? 0, page: query.page, pageSize: query.pageSize },
    };
  }
}
