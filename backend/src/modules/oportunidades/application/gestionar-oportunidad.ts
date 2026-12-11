import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { Actor } from '../../../shared/kernel/actor.js';
import { ConflictError, DomainRuleError, ForbiddenError, NotFoundError } from '../../../shared/kernel/errors.js';
import { PgUnitOfWork } from '../../../shared/db/pg-unit-of-work.js';
import type { DB } from '../../../shared/db/types.js';

export const cambiarEtapaSchema = z.object({ etapa: z.enum([
  'NUEVO', 'CONTACTADO', 'INFORMACION_ENVIADA', 'EN_SEGUIMIENTO',
  'INTERESADO_INSCRIBIRSE', 'DOCUMENTACION_PENDIENTE', 'PAGO_PENDIENTE', 'MATRICULADO',
]) }).strict();

export const cerrarOportunidadSchema = z.object({
  cierre: z.enum(['NO_INTERESADO', 'NO_RESPONDE', 'POSTERGO', 'PERDIDO']),
  motivoPerdida: z.enum(['PRECIO', 'HORARIO', 'MODALIDAD', 'NO_RESPONDIO', 'ELIGIO_OTRA_INSTITUCION', 'POSTERGO_ESTUDIOS', 'NO_CUMPLE_REQUISITOS', 'OTRO']),
  detalle: z.string().trim().max(2_000).optional(),
}).strict();

export const asignarOportunidadSchema = z.object({ responsableId: z.number().int().positive().nullable() }).strict();

interface OpportunityRow {
  oportunidadId: number;
  responsableId: number | null;
  estaAbierta: boolean;
  // Compatibilidad interna para operaciones que aún usan estos nombres históricos.
  oportunidad_id: number;
  responsable_id: number | null;
  esta_abierta: boolean;
}

export class GestionarOportunidad {
  private readonly uow: PgUnitOfWork;

  constructor(private readonly db: Kysely<DB>) { this.uow = new PgUnitOfWork(db); }

  private async get(id: number, trx: Kysely<DB>): Promise<OpportunityRow> {
    const result = await sql<OpportunityRow>`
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

  private assertCanManage(actor: Actor, opportunity: OpportunityRow): void {
    if (actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR') return;
    if (actor.rol === 'ASESOR_COMERCIAL' && opportunity.responsableId === actor.usuarioId) return;
    throw new ForbiddenError();
  }

  async cambiarEtapa(actor: Actor, id: number, raw: unknown) {
    const input = cambiarEtapaSchema.parse(raw);
    if (input.etapa === 'MATRICULADO') throw new DomainRuleError('USAR_MATRICULA', 'Para matricular, registre la matrícula.');
    return this.uow.run(actor, async (trx) => {
      const opportunity = await this.get(id, trx);
      this.assertCanManage(actor, opportunity);
      if (!opportunity.estaAbierta) throw new DomainRuleError('OPORTUNIDAD_CERRADA', 'No se puede cambiar la etapa de una oportunidad cerrada.');
      await sql`UPDATE crm.oportunidades SET estado_embudo_id = crm.fn_concepto_id(4, ${input.etapa}) WHERE oportunidad_id = ${id}`.execute(trx);
      return this.detail(id, trx);
    });
  }

  async cerrar(actor: Actor, id: number, raw: unknown) {
    const input = cerrarOportunidadSchema.parse(raw);
    return this.uow.run(actor, async (trx) => {
      const opportunity = await this.get(id, trx);
      this.assertCanManage(actor, opportunity);
      if (!opportunity.esta_abierta) throw new DomainRuleError('OPORTUNIDAD_CERRADA', 'La oportunidad ya está cerrada.');
      await sql`UPDATE crm.oportunidades SET estado_cierre_id = crm.fn_concepto_id(5, ${input.cierre}), motivo_perdida_id = crm.fn_concepto_id(6, ${input.motivoPerdida}), motivo_detalle = ${input.detalle ?? null} WHERE oportunidad_id = ${id}`.execute(trx);
      return this.detail(id, trx);
    });
  }

  async reabrir(actor: Actor, id: number) {
    if (actor.rol !== 'ADMIN' && actor.rol !== 'DIRECTOR') throw new ForbiddenError();
    return this.uow.run(actor, async (trx) => {
      const opportunity = await this.get(id, trx);
      if (opportunity.esta_abierta) throw new ConflictError('OPORTUNIDAD_YA_ABIERTA', 'La oportunidad ya está abierta.');
      await sql`UPDATE crm.oportunidades SET estado_cierre_id = crm.fn_concepto_id(5, 'ACTIVO'), motivo_perdida_id = NULL, motivo_detalle = NULL WHERE oportunidad_id = ${id}`.execute(trx);
      return this.detail(id, trx);
    });
  }

  async asignar(actor: Actor, id: number, raw: unknown) {
    if (actor.rol !== 'ADMIN' && actor.rol !== 'DIRECTOR') throw new ForbiddenError();
    const input = asignarOportunidadSchema.parse(raw);
    return this.uow.run(actor, async (trx) => {
      await this.get(id, trx);
      if (input.responsableId !== null) {
        const user = await sql<{ found: boolean }>`SELECT EXISTS (SELECT 1 FROM crm.usuarios WHERE usuario_id = ${input.responsableId} AND activo) AS found`.execute(trx);
        if (!user.rows[0]?.found) throw new DomainRuleError('REFERENCIA_INVALIDA', 'El responsable no existe o está inactivo.');
      }
      await sql`UPDATE crm.oportunidades SET responsable_id = ${input.responsableId} WHERE oportunidad_id = ${id}`.execute(trx);
      return this.detail(id, trx);
    });
  }

  async tomar(actor: Actor, id: number) {
    if (actor.rol !== 'ASESOR_COMERCIAL') throw new ForbiddenError();
    return this.uow.run(actor, async (trx) => {
      const result = await sql<{ oportunidad_id: number }>`UPDATE crm.oportunidades SET responsable_id = ${actor.usuarioId} WHERE oportunidad_id = ${id} AND responsable_id IS NULL AND esta_abierta RETURNING oportunidad_id`.execute(trx);
      if (!result.rows[0]) {
        const exists = await sql<{ found: boolean }>`SELECT EXISTS (SELECT 1 FROM crm.oportunidades WHERE oportunidad_id = ${id}) AS found`.execute(trx);
        if (!exists.rows[0]?.found) throw new NotFoundError('La oportunidad');
        throw new ConflictError('OPORTUNIDAD_NO_DISPONIBLE', 'La oportunidad ya fue asignada o está cerrada.');
      }
      return this.detail(id, trx);
    });
  }

  private async detail(id: number, trx: Kysely<DB>) {
    const result = await sql<{ id: number; etapa: string; cierre: string; responsableId: number | null; estaAbierta: boolean }>`
      SELECT
        oportunidad_id AS id,
        estado_embudo AS etapa,
        estado_cierre AS cierre,
        responsable_id AS "responsableId",
        esta_abierta AS "estaAbierta"
      FROM crm.v_oportunidades_detalle
      WHERE oportunidad_id = ${id}
    `.execute(trx);
    const row = result.rows[0];
    if (!row) throw new NotFoundError('La oportunidad');
    return { id: row.id, etapa: row.etapa, cierre: row.cierre, responsableId: row.responsableId, estaAbierta: row.estaAbierta };
  }
}
