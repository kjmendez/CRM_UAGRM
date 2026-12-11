import { sql, type Kysely } from 'kysely';
import { z } from 'zod';
import type { Actor } from '../../../shared/kernel/actor.js';
import {
  ConflictError,
  DomainRuleError,
  ForbiddenError,
  NotFoundError,
} from '../../../shared/kernel/errors.js';
import { PgUnitOfWork } from '../../../shared/db/pg-unit-of-work.js';
import type { DB } from '../../../shared/db/types.js';

export const registrarConsultaSchema = z.object({
  contacto: z.object({
    nombres: z.string().trim().min(1).max(120),
    apellidos: z.string().trim().min(1).max(120),
    celular: z.string().trim().max(40).nullable().optional(),
    correo: z.string().trim().email().max(254).nullable().optional(),
    profesion: z.string().trim().max(120).nullable().optional(),
    empresa: z.string().trim().max(160).nullable().optional(),
    ciudad: z.string().trim().max(80).nullable().optional(),
  }).strict().refine((contact) => Boolean(contact.celular || contact.correo), {
    message: 'Indique un celular o un correo para identificar el contacto.',
    path: ['contacto'],
  }),
  oportunidad: z.object({
    programaId: z.number().int().positive(),
    edicionId: z.number().int().positive().nullable().optional(),
    programaAlternativoId: z.number().int().positive().nullable().optional(),
    modalidadInteres: z.enum(['PRESENCIAL', 'VIRTUAL', 'HIBRIDA']).nullable().optional(),
    fuenteId: z.number().int().positive(),
    campanaId: z.number().int().positive().nullable().optional(),
    utm: z.object({
      source: z.string().trim().max(200).nullable().optional(),
      medium: z.string().trim().max(200).nullable().optional(),
      campaign: z.string().trim().max(200).nullable().optional(),
      content: z.string().trim().max(200).nullable().optional(),
    }).strict().optional(),
    responsableId: z.number().int().positive().nullable().optional(),
    consultaInicial: z.string().trim().max(2000).nullable().optional(),
    prioridad: z.enum(['ALTA', 'MEDIA', 'BAJA']).default('MEDIA'),
  }).strict(),
});

export type RegistrarConsultaInput = z.infer<typeof registrarConsultaSchema>;

interface OpportunityDto {
  id: number;
  contacto: { id: number; nombreCompleto: string; celular: string | null; correo: string | null };
  programa: { id: number; nombre: string };
  edicion: { id: number; codigo: string } | null;
  programaAlternativo: { id: number; nombre: string } | null;
  modalidadInteres: string | null;
  fuente: { id: number; nombre: string };
  campana: { id: number; nombre: string } | null;
  responsable: { id: number; nombre: string } | null;
  etapa: { clave: string; descripcion: string; color: string | null };
  cierre: string;
  estaAbierta: boolean;
  fechaCreacion: Date;
}

export interface RegistrarConsultaResult {
  contacto: { id: number; nombreCompleto: string; celular: string | null; correo: string | null };
  oportunidad: OpportunityDto;
  contactoReutilizado: boolean;
}

interface DuplicateRow {
  contactoId: number;
  nombres: string;
  apellidos: string;
  celularWhatsapp: string | null;
  correo: string | null;
}

export class RegistrarConsulta {
  private readonly uow: PgUnitOfWork;

  constructor(db: Kysely<DB>) {
    this.uow = new PgUnitOfWork(db);
  }

  execute(actor: Actor, rawInput: unknown): Promise<RegistrarConsultaResult> {
    const input = registrarConsultaSchema.parse(rawInput);
    return this.uow.run(actor, async (trx) => {
      const duplicates = await sql<DuplicateRow>`
        SELECT contacto_id AS "contactoId", nombres, apellidos,
               celular_whatsapp AS "celularWhatsapp", correo
        FROM crm.contactos
        WHERE (${input.contacto.celular ?? null}::text IS NOT NULL
               AND celular_normalizado = crm.fn_normalizar_celular(${input.contacto.celular ?? null}))
           OR (${input.contacto.correo ?? null}::text IS NOT NULL
               AND lower(correo) = lower(${input.contacto.correo ?? null}))
        ORDER BY contacto_id
        LIMIT 2
      `.execute(trx);

      if (duplicates.rows.length > 1) {
        throw new ConflictError(
          'CONTACTO_DUPLICADO_AMBIGUO',
          'El celular y el correo coinciden con fichas distintas. Revise los datos antes de continuar.',
        );
      }

      const duplicate = duplicates.rows[0];
      let contactoId: number;
      let contactInfo: RegistrarConsultaResult['contacto'];
      if (duplicate) {
        contactoId = duplicate.contactoId;
        if (input.contacto.ciudad) {
          await sql`
            UPDATE crm.contactos
            SET ciudad = ${input.contacto.ciudad}
            WHERE contacto_id = ${duplicate.contactoId}
          `.execute(trx);
        }
        contactInfo = {
          id: duplicate.contactoId,
          nombreCompleto: `${duplicate.nombres} ${duplicate.apellidos}`,
          celular: duplicate.celularWhatsapp,
          correo: duplicate.correo,
        };
      } else {
        const inserted = await sql<DuplicateRow>`
          INSERT INTO crm.contactos (
            nombres, apellidos, celular_whatsapp, correo, profesion, empresa, ciudad, creado_por_usuario_id
          ) VALUES (
            ${input.contacto.nombres}, ${input.contacto.apellidos}, ${input.contacto.celular ?? null},
            ${input.contacto.correo ?? null}, ${input.contacto.profesion ?? null},
            ${input.contacto.empresa ?? null}, ${input.contacto.ciudad ?? null}, ${actor.usuarioId}
          )
          RETURNING contacto_id AS "contactoId", nombres, apellidos,
                    celular_whatsapp AS "celularWhatsapp", correo
        `.execute(trx);
        const row = inserted.rows[0];
        if (!row) throw new Error('La base de datos no devolvió el contacto creado.');
        contactoId = row.contactoId;
        contactInfo = {
          id: row.contactoId,
          nombreCompleto: `${row.nombres} ${row.apellidos}`,
          celular: row.celularWhatsapp,
          correo: row.correo,
        };
      }

      const references = await sql<{ programa_id: number; fuente_id: number }>`
        SELECT p.programa_id, f.fuente_id
        FROM crm.programas_academicos p
        CROSS JOIN crm.fuentes_marketing f
        WHERE p.programa_id = ${input.oportunidad.programaId} AND p.activo
          AND f.fuente_id = ${input.oportunidad.fuenteId} AND f.activo
          AND (${input.oportunidad.edicionId ?? null}::bigint IS NULL OR EXISTS (
            SELECT 1 FROM crm.programa_ediciones e
            WHERE e.edicion_id = ${input.oportunidad.edicionId ?? null}
              AND e.programa_id = p.programa_id AND e.activo
          ))
          AND (${input.oportunidad.programaAlternativoId ?? null}::bigint IS NULL OR EXISTS (
            SELECT 1 FROM crm.programas_academicos pa
            WHERE pa.programa_id = ${input.oportunidad.programaAlternativoId ?? null} AND pa.activo
          ))
          AND (${input.oportunidad.campanaId ?? null}::bigint IS NULL OR EXISTS (
            SELECT 1 FROM crm.campanas c
            WHERE c.campana_id = ${input.oportunidad.campanaId ?? null}
              AND c.fuente_id = f.fuente_id AND c.activo
              AND (c.programa_id IS NULL OR c.programa_id = p.programa_id)
          ))
        LIMIT 1
      `.execute(trx);
      if (!references.rows[0]) {
        throw new NotFoundError('El programa, la edición, la fuente o la campaña activa');
      }

      const requestedResponsibleId = input.oportunidad.responsableId;
      if (actor.rol === 'ASESOR_COMERCIAL'
          && requestedResponsibleId != null
          && requestedResponsibleId !== actor.usuarioId) {
        throw new ForbiddenError();
      }
      if (actor.rol === 'MARKETING' && requestedResponsibleId != null) {
        throw new ForbiddenError();
      }
      const responsableId = actor.rol === 'ASESOR_COMERCIAL'
        ? actor.usuarioId
        : actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR'
          ? requestedResponsibleId ?? null
          : null;

      if (responsableId !== null) {
        const responsible = await sql<{ existe: boolean }>`
          SELECT EXISTS (
            SELECT 1 FROM crm.usuarios
            WHERE usuario_id = ${responsableId} AND activo
          ) AS existe
        `.execute(trx);
        if (!responsible.rows[0]?.existe) {
          throw new DomainRuleError('REFERENCIA_INVALIDA', 'El responsable no existe o está inactivo.');
        }
      }

      const existingOpportunity = await sql<{ oportunidadId: number }>`
        SELECT oportunidad_id AS "oportunidadId" FROM crm.oportunidades
        WHERE contacto_id = ${contactoId}
          AND programa_id = ${input.oportunidad.programaId}
          AND esta_abierta
        LIMIT 1
      `.execute(trx);
      if (existingOpportunity.rows[0]) {
        throw new ConflictError(
          'OPORTUNIDAD_ABIERTA_DUPLICADA',
          'El contacto ya tiene una oportunidad abierta en ese programa.',
          { oportunidadId: existingOpportunity.rows[0].oportunidadId },
        );
      }

      const priority = await sql<{ conceptoId: number }>`
        SELECT concepto_id AS "conceptoId" FROM crm.conceptos
        WHERE codigo = 15 AND clave = ${input.oportunidad.prioridad} AND activo
      `.execute(trx);
      const priorityId = priority.rows[0]?.conceptoId;
      if (priorityId === undefined) {
        throw new DomainRuleError('CATALOGO_INVALIDO', 'La prioridad indicada no está disponible.');
      }

      const insertedOpportunity = await sql<{ oportunidadId: number }>`
        INSERT INTO crm.oportunidades (
          contacto_id, programa_id, edicion_id, programa_alternativo_id, modalidad_interes_id,
          fuente_id, campana_id, utm_source, utm_medium, utm_campaign, utm_content,
          responsable_id, prioridad_id, consulta_inicial
        ) VALUES (
          ${contactoId}, ${input.oportunidad.programaId},
          ${input.oportunidad.edicionId ?? null}, ${input.oportunidad.programaAlternativoId ?? null},
          (SELECT concepto_id FROM crm.conceptos
           WHERE codigo = 9 AND clave = ${input.oportunidad.modalidadInteres ?? null} AND activo),
          ${input.oportunidad.fuenteId}, ${input.oportunidad.campanaId ?? null},
          ${input.oportunidad.utm?.source ?? null}, ${input.oportunidad.utm?.medium ?? null},
          ${input.oportunidad.utm?.campaign ?? null}, ${input.oportunidad.utm?.content ?? null},
          ${responsableId}, ${priorityId},
          ${input.oportunidad.consultaInicial ?? null}
        )
        RETURNING oportunidad_id AS "oportunidadId"
      `.execute(trx);
      const opportunityId = insertedOpportunity.rows[0]?.oportunidadId;
      if (opportunityId === undefined) throw new Error('La base de datos no devolvió la oportunidad creada.');

      const opportunity = await sql<{
        oportunidadId: number;
        contactoId: number;
        nombreCompleto: string;
        celularWhatsapp: string | null;
        correo: string | null;
        programaId: number;
        nombrePrograma: string;
        edicionId: number | null;
        codigoEdicion: string | null;
        modalidadInteres: string | null;
        fuenteId: number;
        nombreFuente: string;
        campanaId: number | null;
        campanaNombre: string | null;
        responsableId: number | null;
        responsableNombre: string | null;
        estadoEmbudo: string;
        etapaDescripcion: string;
        etapaColor: string | null;
        estadoCierre: string;
        estaAbierta: boolean;
        fechaCreacion: Date;
      }>`
        SELECT oportunidad_id AS "oportunidadId", contacto_id AS "contactoId",
               nombre_completo AS "nombreCompleto", celular_whatsapp AS "celularWhatsapp", correo,
               programa_id AS "programaId", nombre_programa AS "nombrePrograma",
               edicion_id AS "edicionId", codigo_edicion AS "codigoEdicion",
               modalidad_interes AS "modalidadInteres", fuente_id AS "fuenteId",
               nombre_fuente AS "nombreFuente", campana_id AS "campanaId",
               campana AS "campanaNombre", responsable_id AS "responsableId",
               responsable AS "responsableNombre", estado_embudo AS "estadoEmbudo",
               estado_embudo_desc AS "etapaDescripcion", estado_embudo_color AS "etapaColor",
               estado_cierre AS "estadoCierre", esta_abierta AS "estaAbierta",
               fecha_creacion AS "fechaCreacion"
        FROM crm.v_oportunidades_detalle
        WHERE oportunidad_id = ${opportunityId}
      `.execute(trx);
      const row = opportunity.rows[0];
      if (!row) throw new Error('La vista de detalle no devolvió la oportunidad creada.');

      return {
        contacto: contactInfo,
        contactoReutilizado: Boolean(duplicate),
        oportunidad: {
          id: row.oportunidadId,
          contacto: {
            id: row.contactoId,
            nombreCompleto: row.nombreCompleto,
            celular: row.celularWhatsapp,
            correo: row.correo,
          },
          programa: { id: row.programaId, nombre: row.nombrePrograma },
          edicion: row.edicionId === null || row.codigoEdicion === null
            ? null
            : { id: row.edicionId, codigo: row.codigoEdicion },
          programaAlternativo: null,
          modalidadInteres: row.modalidadInteres,
          fuente: { id: row.fuenteId, nombre: row.nombreFuente },
          campana: row.campanaId === null || row.campanaNombre === null
            ? null
            : { id: row.campanaId, nombre: row.campanaNombre },
          responsable: row.responsableId === null || row.responsableNombre === null
            ? null
            : { id: row.responsableId, nombre: row.responsableNombre },
          etapa: {
            clave: row.estadoEmbudo,
            descripcion: row.etapaDescripcion,
            color: row.etapaColor,
          },
          cierre: row.estadoCierre,
          estaAbierta: row.estaAbierta,
          fechaCreacion: row.fechaCreacion,
        },
      };
    });
  }
}
