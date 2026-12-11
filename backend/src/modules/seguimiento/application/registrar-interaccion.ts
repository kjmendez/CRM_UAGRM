import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { Actor } from '../../../shared/kernel/actor.js';
import { DomainRuleError, ForbiddenError, NotFoundError } from '../../../shared/kernel/errors.js';
import { PgUnitOfWork } from '../../../shared/db/pg-unit-of-work.js';
import type { DB } from '../../../shared/db/types.js';

const taskSchema = z.object({
  fechaProgramada: z.coerce.date(), tipoActividad: z.enum(['LLAMADA', 'WHATSAPP', 'CORREO', 'REUNION', 'NOTA_INTERNA']).optional(),
  descripcion: z.string().trim().min(1).max(2_000),
}).strict();

export const registrarInteraccionSchema = z.object({
  tipoActividad: z.enum(['LLAMADA', 'WHATSAPP', 'CORREO', 'REUNION', 'NOTA_INTERNA']),
  direccion: z.enum(['ENTRANTE', 'SALIENTE', 'INTERNA']),
  observaciones: z.string().trim().min(1).max(4_000), fechaInteraccion: z.coerce.date(),
  nuevaEtapa: z.enum(['NUEVO', 'CONTACTADO', 'INFORMACION_ENVIADA', 'EN_SEGUIMIENTO', 'INTERESADO_INSCRIBIRSE', 'DOCUMENTACION_PENDIENTE', 'PAGO_PENDIENTE']).optional(),
  proximoSeguimiento: taskSchema.optional(),
}).strict();
export const programarTareaSchema = taskSchema.extend({ responsableId: z.number().int().positive().optional() }).strict();

interface Opportunity {
  oportunidadId: number;
  responsableId: number | null;
  estaAbierta: boolean;
  oportunidad_id: number;
  responsable_id: number | null;
  esta_abierta: boolean;
}

export class RegistrarInteraccion {
  private readonly uow: PgUnitOfWork;
  constructor(private readonly db: Kysely<DB>) { this.uow = new PgUnitOfWork(db); }

  private async opportunity(id: number, trx: Kysely<DB>): Promise<Opportunity> {
    const result = await sql<Opportunity>`
      SELECT oportunidad_id AS "oportunidadId", responsable_id AS "responsableId", esta_abierta AS "estaAbierta"
      FROM crm.oportunidades
      WHERE oportunidad_id = ${id}
    `.execute(trx);
    const row = result.rows[0];
    if (!row) throw new NotFoundError('La oportunidad');
    return {
      ...row,
      oportunidad_id: row.oportunidadId,
      responsable_id: row.responsableId,
      esta_abierta: row.estaAbierta,
    };
  }
  private canManage(actor: Actor, opportunity: Opportunity): void {
    if (actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR' || (actor.rol === 'ASESOR_COMERCIAL' && opportunity.responsableId === actor.usuarioId)) return;
    throw new ForbiddenError();
  }
  private async createTask(trx: Kysely<DB>, opportunityId: number, responsibleId: number, input: z.infer<typeof taskSchema>, actor: Actor) {
    const result = await sql<{ tarea_id: number }>`
      INSERT INTO crm.tareas_seguimiento (oportunidad_id, responsable_id, tipo_actividad_id, descripcion, fecha_programada, estado_tarea_id, creado_por_usuario_id)
      VALUES (${opportunityId}, ${responsibleId},
        (SELECT concepto_id FROM crm.conceptos WHERE codigo = 7 AND clave = ${input.tipoActividad ?? null} AND activo),
        ${input.descripcion}, ${input.fechaProgramada}, crm.fn_concepto_id(8, 'PENDIENTE'), ${actor.usuarioId}) RETURNING tarea_id
    `.execute(trx);
    return result.rows[0]?.tarea_id;
  }

  async execute(actor: Actor, opportunityId: number, raw: unknown) {
    const input = registrarInteraccionSchema.parse(raw);
    return this.uow.run(actor, async (trx) => {
      const opportunity = await this.opportunity(opportunityId, trx); this.canManage(actor, opportunity);
      if (!opportunity.esta_abierta) throw new DomainRuleError('OPORTUNIDAD_CERRADA', 'No se puede registrar gestión en una oportunidad cerrada.');
      const inserted = await sql<{ interaccion_id: number }>`
        INSERT INTO crm.interacciones (oportunidad_id, usuario_id, tipo_actividad_id, direccion, observaciones, fecha_interaccion)
        VALUES (${opportunityId}, ${actor.usuarioId}, crm.fn_concepto_id(7, ${input.tipoActividad}), ${input.direccion}, ${input.observaciones}, ${input.fechaInteraccion})
        RETURNING interaccion_id
      `.execute(trx);
      if (input.nuevaEtapa) await sql`UPDATE crm.oportunidades SET estado_embudo_id = crm.fn_concepto_id(4, ${input.nuevaEtapa}) WHERE oportunidad_id = ${opportunityId}`.execute(trx);
      const taskId = input.proximoSeguimiento
        ? await this.createTask(trx, opportunityId, opportunity.responsableId ?? actor.usuarioId, input.proximoSeguimiento, actor) : undefined;
      return { id: inserted.rows[0]?.interaccion_id, tareaId: taskId };
    });
  }

  async programarTarea(actor: Actor, opportunityId: number, raw: unknown) {
    const input = programarTareaSchema.parse(raw);
    return this.uow.run(actor, async (trx) => {
      const opportunity = await this.opportunity(opportunityId, trx); this.canManage(actor, opportunity);
      if (!opportunity.esta_abierta) throw new DomainRuleError('OPORTUNIDAD_CERRADA', 'No se puede programar una tarea para una oportunidad cerrada.');
      const responsibleId = input.responsableId ?? opportunity.responsable_id ?? actor.usuarioId;
      if (actor.rol === 'ASESOR_COMERCIAL' && responsibleId !== actor.usuarioId) throw new ForbiddenError();
      const id = await this.createTask(trx, opportunityId, responsibleId, input, actor);
      return { id };
    });
  }
}
