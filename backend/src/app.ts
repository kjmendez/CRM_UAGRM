import Fastify, { type FastifyInstance, type FastifyRequest } from 'fastify';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import rateLimit from '@fastify/rate-limit';
import multipart from '@fastify/multipart';
import bcrypt from 'bcrypt';
import { createHash, randomUUID } from 'node:crypto';
import { access, mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { sql, type Kysely } from 'kysely';
import { ZodError, z } from 'zod';
import type { AppConfig } from './config/env.js';
import { registrarConsultaSchema } from './modules/oportunidades/application/registrar-consulta.js';
import { type Actor, type Rol } from './shared/kernel/actor.js';
import {
  AppError,
  DomainRuleError,
  ForbiddenError,
  NotFoundError,
  ServiceUnavailableError,
  UnauthorizedError,
  mapPgError,
} from './shared/kernel/errors.js';
import type { DB } from './shared/db/types.js';
import { PgUnitOfWork } from './shared/db/pg-unit-of-work.js';
import { createContainer } from './main/container.js';
import { registerAuthRoutes } from './presentation/http/auth/auth.routes.js';

declare module 'fastify' {
  interface FastifyRequest {
    actor: Actor | null;
  }
}

interface AppOptions {
  config: AppConfig;
  db?: Kysely<DB>;
}

function requireDatabase(db: Kysely<DB> | undefined): Kysely<DB> {
  if (!db) throw new ServiceUnavailableError();
  return db;
}

export async function generateFollowUpNotifications(db: Kysely<DB>): Promise<void> {
  const tasks = await sql<{ id: number; responsableId: number; descripcion: string; fecha: Date; contacto: string }>`
    SELECT t.tarea_id AS id,t.responsable_id AS "responsableId",t.descripcion,t.fecha_programada AS fecha,concat_ws(' ',c.nombres,c.apellidos) AS contacto
    FROM crm.tareas_seguimiento t
    JOIN crm.oportunidades o ON o.oportunidad_id=t.oportunidad_id
    JOIN crm.contactos c ON c.contacto_id=o.contacto_id
    JOIN crm.conceptos e ON e.concepto_id=t.estado_tarea_id
    WHERE e.clave='PENDIENTE' AND t.responsable_id IS NOT NULL AND t.fecha_programada <= now() + interval '24 hours'
  `.execute(db);
  for (const task of tasks.rows) {
    const overdue = task.fecha < new Date(); const day = new Date().toISOString().slice(0, 10);
    await sql`INSERT INTO crm.notificaciones(usuario_id,tipo,titulo,mensaje,enlace,clave_deduplicacion) VALUES(${task.responsableId},${overdue ? 'TAREA_VENCIDA' : 'TAREA_PROXIMA'},${overdue ? 'Seguimiento vencido' : 'Seguimiento próximo'},${`${task.contacto}: ${task.descripcion}`},'/dashboard/tareas',${`${overdue ? 'late' : 'due'}:${task.id}:${day}`}) ON CONFLICT(usuario_id,clave_deduplicacion) DO NOTHING`.execute(db);
  }
}

function parse<S extends z.ZodType>(schema: S, input: unknown): z.infer<S> {
  const result = schema.safeParse(input);
  if (!result.success) {
    throw new AppValidationError(result.error);
  }
  return result.data;
}

class AppValidationError extends AppError {
  readonly status = 422;
  readonly code = 'VALIDACION';

  constructor(error: ZodError) {
    super('La solicitud contiene datos inválidos.', error.issues.map((issue) => ({
      path: issue.path.join('.'),
      message: issue.message,
    })));
  }
}

function bearerToken(request: FastifyRequest): string {
  const authorization = request.headers.authorization;
  const match = authorization?.match(/^Bearer ([^\s]+)$/);
  if (!match?.[1]) throw new UnauthorizedError();
  return match[1];
}

const execFileAsync = promisify(execFile);
const acceptedDocuments: Record<string, { mime: string; extension: string; signature: (value: Buffer) => boolean }> = {
  'application/pdf': { mime: 'application/pdf', extension: 'pdf', signature: (value) => value.subarray(0, 5).toString() === '%PDF-' },
  'image/jpeg': { mime: 'image/jpeg', extension: 'jpg', signature: (value) => value[0] === 0xff && value[1] === 0xd8 && value[2] === 0xff },
  'image/png': { mime: 'image/png', extension: 'png', signature: (value) => value.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) },
};

export async function createApp({ config, db }: AppOptions): Promise<FastifyInstance> {
  const app = Fastify({
    logger: { level: config.LOG_LEVEL },
    trustProxy: config.NODE_ENV === 'production',
    bodyLimit: 1_048_576,
  });

  app.decorateRequest('actor', null);
  await app.register(helmet);
  await app.register(cors, {
    origin: config.CORS_ORIGIN,
    credentials: true,
    methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  });
  await app.register(rateLimit, {
    global: true,
    max: 200,
    timeWindow: '1 minute',
  });
  await app.register(multipart, { limits: { files: 1, fileSize: config.DOCUMENT_MAX_BYTES, fields: 0 } });

  const requestStartedAt = new WeakMap<FastifyRequest, number>();
  app.addHook('onRequest', async (request, reply) => {
    requestStartedAt.set(request, performance.now());
    reply.header('x-request-id', request.id);
  });
  app.addHook('onResponse', async (request, reply) => {
    const startedAt = requestStartedAt.get(request);
    if (startedAt === undefined) return;
    const durationMs = Math.round(performance.now() - startedAt);
    if (durationMs >= 500) {
      request.log.warn({ durationMs, method: request.method, url: request.url, statusCode: reply.statusCode }, 'Solicitud lenta');
    }
  });

  app.setErrorHandler((error, request, reply) => {
    const appError = error instanceof AppError ? error : mapPgError(error);
    if (appError) {
      return reply
        .status(appError.status)
        .type('application/problem+json')
        .send({
          type: `https://crm.postgrado/errors/${appError.code}`,
          title: appError.code,
          status: appError.status,
          detail: appError.message,
          requestId: request.id,
          ...(appError.details === undefined ? {} : { errors: appError.details }),
        });
    }

    if (error instanceof ZodError) {
      return reply.status(422).type('application/problem+json').send({
        type: 'https://crm.postgrado/errors/VALIDACION',
        title: 'VALIDACION',
        status: 422,
        detail: 'La solicitud contiene datos inválidos.',
        requestId: request.id,
        errors: error.issues.map((issue) => ({
          path: issue.path.join('.'),
          message: issue.message,
        })),
      });
    }

    const statusCode = typeof error === 'object' && error !== null && 'statusCode' in error
      ? error.statusCode
      : undefined;
    if (statusCode === 400) {
      return reply.status(400).type('application/problem+json').send({
        type: 'https://crm.postgrado/errors/PETICION_INVALIDA',
        title: 'PETICION_INVALIDA',
        status: 400,
        detail: 'El cuerpo de la solicitud no es válido.',
        requestId: request.id,
      });
    }

    request.log.error({ err: error }, 'Error no controlado');
    return reply.status(500).type('application/problem+json').send({
      type: 'https://crm.postgrado/errors/ERROR_INTERNO',
      title: 'ERROR_INTERNO',
      status: 500,
      detail: config.NODE_ENV === 'development' && error instanceof Error ? error.message : 'Ocurrió un error inesperado.',
      requestId: request.id,
    });
  });

  app.get('/health/live', async () => ({ status: 'ok' }));
  app.get('/health/ready', async (_request, reply) => {
    if (!db) {
      return reply.status(503).send({ status: 'not_ready', database: 'not_configured' });
    }
    try {
      await sql`SELECT 1`.execute(db);
      return { status: 'ok', database: 'ok' };
    } catch (error) {
      app.log.error({ err: error }, 'Health check de base de datos falló');
      return reply.status(503).send({ status: 'not_ready', database: 'unavailable' });
    }
  });

  const { auth, registrarConsulta, gestionarOportunidad, registrarInteraccion, gestionarTarea } = createContainer(config, db);

  await registerAuthRoutes(app, { auth, registrarConsulta, gestionarOportunidad, registrarInteraccion, gestionarTarea }, db);

  app.get('/api/v1/catalogos', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    request.actor = await auth.authenticate(bearerToken(request));
    const result = await sql<{
      nombre: string;
      concepto_id: number;
      clave: string;
      descripcion: string;
      color: string | null;
      secuencia: number;
    }>`
      SELECT ca.nombre, co.concepto_id, co.clave, co.descripcion, co.color, co.secuencia
      FROM crm.catalogos ca
      JOIN crm.conceptos co ON co.codigo = ca.catalogo_id
      WHERE co.activo
      ORDER BY ca.catalogo_id, co.secuencia
    `.execute(requireDatabase(db));
    const catalogos: Record<string, Array<{
      id: number;
      clave: string;
      descripcion: string;
      color: string | null;
      secuencia: number;
    }>> = {};
    for (const row of result.rows) {
      (catalogos[row.nombre] ??= []).push({
        id: row.concepto_id,
        clave: row.clave,
        descripcion: row.descripcion,
        color: row.color,
        secuencia: row.secuencia,
      });
    }
    return { data: catalogos };
  });

  app.post('/api/v1/oportunidades/registrar-consulta', async (request, reply) => {
    const service = registrarConsulta;
    if (!auth || !service) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    request.actor = actor;
    const permittedRoles: readonly Rol[] = ['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL', 'MARKETING'];
    if (!permittedRoles.includes(actor.rol)) throw new ForbiddenError();
    const input = parse(registrarConsultaSchema, request.body);
    const result = await service.execute(actor, input);
    return reply.code(201).send({ data: result });
  });

  app.get('/api/v1/oportunidades', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const query = parse(z.object({
      page: z.coerce.number().int().min(1).default(1),
      pageSize: z.coerce.number().int().min(1).max(100).default(25),
      q: z.string().trim().max(120).optional(),
      desde: z.coerce.date().optional(),
      hasta: z.coerce.date().optional(),
      programaId: z.coerce.number().int().positive().optional(),
      fuenteId: z.coerce.number().int().positive().optional(),
      campanaId: z.coerce.number().int().positive().optional(),
      etapa: z.string().trim().max(80).optional(),
      cierre: z.string().trim().max(80).optional(),
      responsableId: z.coerce.number().int().positive().nullable().optional(),
    }).refine((value) => !value.desde || !value.hasta || value.desde <= value.hasta, { path: ['hasta'], message: 'La fecha final no puede ser anterior a la inicial.' }), request.query);
    const database = requireDatabase(db);
    const scope = actor.rol === 'ASESOR_COMERCIAL';
    const search = query.q?.trim() || null;
    const [rows, count] = await Promise.all([
      sql<{
        oportunidadId: number;
        nombreCompleto: string;
        celularWhatsapp: string | null;
        correo: string | null;
        nombrePrograma: string;
        nombreFuente: string;
        estadoEmbudo: string;
        etapaDescripcion: string;
        etapaColor: string | null;
        estadoCierre: string;
        estaAbierta: boolean;
        fechaCreacion: Date;
      }>`
        SELECT oportunidad_id, nombre_completo, celular_whatsapp, correo, nombre_programa,
               nombre_fuente, estado_embudo, estado_embudo_desc AS etapa_descripcion, estado_embudo_color AS etapa_color,
               estado_cierre, esta_abierta, fecha_creacion
        FROM crm.v_oportunidades_detalle
        WHERE (${!scope} OR responsable_id = ${actor.usuarioId} OR (responsable_id IS NULL AND esta_abierta))
          AND (${search}::text IS NULL OR nombre_completo ILIKE '%' || ${search} || '%'
               OR celular_whatsapp ILIKE '%' || ${search} || '%' OR correo ILIKE '%' || ${search} || '%'
               OR nombre_programa ILIKE '%' || ${search} || '%')
          AND (${query.desde ?? null}::timestamptz IS NULL OR fecha_creacion >= ${query.desde ?? null})
          AND (${query.hasta ?? null}::timestamptz IS NULL OR fecha_creacion < (${query.hasta ?? null}::timestamptz + interval '1 day'))
          AND (${query.programaId ?? null}::bigint IS NULL OR programa_id = ${query.programaId ?? null})
          AND (${query.fuenteId ?? null}::bigint IS NULL OR fuente_id = ${query.fuenteId ?? null})
          AND (${query.campanaId ?? null}::bigint IS NULL OR campana_id = ${query.campanaId ?? null})
          AND (${query.etapa ?? null}::text IS NULL OR estado_embudo = ${query.etapa ?? null})
          AND (${query.cierre ?? null}::text IS NULL OR estado_cierre = ${query.cierre ?? null})
          AND (${query.responsableId === undefined ? null : query.responsableId}::bigint IS NULL OR responsable_id = ${query.responsableId === undefined ? null : query.responsableId})
        ORDER BY fecha_creacion DESC, oportunidad_id DESC
        LIMIT ${query.pageSize} OFFSET ${(query.page - 1) * query.pageSize}
      `.execute(database),
      sql<{ total: number }>`
        SELECT count(*)::int AS total
        FROM crm.v_oportunidades_detalle
        WHERE (${!scope} OR responsable_id = ${actor.usuarioId} OR (responsable_id IS NULL AND esta_abierta))
          AND (${search}::text IS NULL OR nombre_completo ILIKE '%' || ${search} || '%'
               OR celular_whatsapp ILIKE '%' || ${search} || '%' OR correo ILIKE '%' || ${search} || '%'
               OR nombre_programa ILIKE '%' || ${search} || '%')
          AND (${query.desde ?? null}::timestamptz IS NULL OR fecha_creacion >= ${query.desde ?? null})
          AND (${query.hasta ?? null}::timestamptz IS NULL OR fecha_creacion < (${query.hasta ?? null}::timestamptz + interval '1 day'))
          AND (${query.programaId ?? null}::bigint IS NULL OR programa_id = ${query.programaId ?? null})
          AND (${query.fuenteId ?? null}::bigint IS NULL OR fuente_id = ${query.fuenteId ?? null})
          AND (${query.campanaId ?? null}::bigint IS NULL OR campana_id = ${query.campanaId ?? null})
          AND (${query.etapa ?? null}::text IS NULL OR estado_embudo = ${query.etapa ?? null})
          AND (${query.cierre ?? null}::text IS NULL OR estado_cierre = ${query.cierre ?? null})
          AND (${query.responsableId === undefined ? null : query.responsableId}::bigint IS NULL OR responsable_id = ${query.responsableId === undefined ? null : query.responsableId})
      `.execute(database),
    ]);
    return {
      data: rows.rows.map((row) => ({
        id: row.oportunidadId,
        nombreCompleto: row.nombreCompleto,
        celular: row.celularWhatsapp,
        correo: row.correo,
        programa: row.nombrePrograma,
        fuente: row.nombreFuente,
        etapa: { clave: row.estadoEmbudo, descripcion: row.etapaDescripcion, color: row.etapaColor },
        cierre: row.estadoCierre,
        estaAbierta: row.estaAbierta,
        fechaCreacion: row.fechaCreacion,
      })),
      meta: { page: query.page, pageSize: query.pageSize, total: count.rows[0]?.total ?? 0 },
    };
  });

  app.get('/api/v1/oportunidades/:id/detalle', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const result = await sql<{
      id: number; programaId: number; estaAbierta: boolean; nombreCompleto: string; programa: string; fuente: string;
      estadoEmbudo: string; etapaDescripcion: string; etapaColor: string | null; estadoCierre: string; fechaCreacion: Date;
      interactions: unknown; tasks: unknown; history: unknown; editions: unknown;
    }>`
      SELECT
        v.oportunidad_id AS id, o.programa_id AS "programaId", v.esta_abierta AS "estaAbierta",
        v.nombre_completo AS "nombreCompleto", v.nombre_programa AS programa, v.nombre_fuente AS fuente,
        v.estado_embudo AS "estadoEmbudo", v.estado_embudo_desc AS "etapaDescripcion", v.estado_embudo_color AS "etapaColor",
        v.estado_cierre AS "estadoCierre", v.fecha_creacion AS "fechaCreacion",
        COALESCE((SELECT json_agg(json_build_object(
          'id', i.interaccion_id, 'tipoActividad', ci.clave, 'direccion', i.direccion,
          'observaciones', i.observaciones, 'fechaInteraccion', i.fecha_interaccion, 'usuario', ui.nombre_completo
        ) ORDER BY i.fecha_interaccion DESC, i.interaccion_id DESC)
          FROM crm.interacciones i JOIN crm.conceptos ci ON ci.concepto_id=i.tipo_actividad_id
          JOIN crm.usuarios ui ON ui.usuario_id=i.usuario_id WHERE i.oportunidad_id=o.oportunidad_id), '[]'::json) AS interactions,
        COALESCE((SELECT json_agg(json_build_object(
          'id', t.tarea_id, 'responsable', json_build_object('id', ut.usuario_id, 'nombre', ut.nombre_completo),
          'descripcion', t.descripcion, 'fechaProgramada', t.fecha_programada, 'estado', ct.clave,
          'vencida', (ct.clave='PENDIENTE' AND t.fecha_programada<now())
        ) ORDER BY t.fecha_programada, t.tarea_id)
          FROM crm.tareas_seguimiento t JOIN crm.conceptos ct ON ct.concepto_id=t.estado_tarea_id
          JOIN crm.usuarios ut ON ut.usuario_id=t.responsable_id WHERE t.oportunidad_id=o.oportunidad_id), '[]'::json) AS tasks,
        COALESCE((SELECT json_agg(json_build_object(
          'id', h.historial_id, 'tipoEvento', h.tipo_evento, 'etapaAnterior', ea.clave, 'etapaNueva', en.clave,
          'cierreAnterior', ca.clave, 'cierreNuevo', cn.clave, 'responsableAnterior', ua.nombre_completo,
          'responsableNuevo', un.nombre_completo, 'usuario', uh.nombre_completo, 'fechaEvento', h.fecha_evento
        ) ORDER BY h.fecha_evento DESC, h.historial_id DESC)
          FROM crm.oportunidad_historial h LEFT JOIN crm.conceptos ea ON ea.concepto_id=h.estado_embudo_anterior_id
          LEFT JOIN crm.conceptos en ON en.concepto_id=h.estado_embudo_nuevo_id
          LEFT JOIN crm.conceptos ca ON ca.concepto_id=h.estado_cierre_anterior_id
          LEFT JOIN crm.conceptos cn ON cn.concepto_id=h.estado_cierre_nuevo_id
          LEFT JOIN crm.usuarios ua ON ua.usuario_id=h.responsable_anterior_id
          LEFT JOIN crm.usuarios un ON un.usuario_id=h.responsable_nuevo_id
          LEFT JOIN crm.usuarios uh ON uh.usuario_id=h.usuario_id WHERE h.oportunidad_id=o.oportunidad_id), '[]'::json) AS history,
        COALESCE((SELECT json_agg(json_build_object(
          'id', pe.edicion_id, 'codigo', pe.codigo_edicion, 'fechaInicioInscripcion', pe.fecha_inicio_inscripcion,
          'fechaInicio', pe.fecha_inicio, 'fechaFin', pe.fecha_fin, 'cupoMaximo', pe.cupo_maximo,
          'precioTotal', pe.precio_total::text, 'moneda', pe.moneda, 'nroCuotas', pe.nro_cuotas, 'activo', pe.activo
        ) ORDER BY pe.activo DESC, pe.fecha_inicio DESC NULLS LAST, pe.edicion_id DESC)
          FROM crm.programa_ediciones pe WHERE pe.programa_id=o.programa_id), '[]'::json) AS editions
      FROM crm.v_oportunidades_detalle v JOIN crm.oportunidades o ON o.oportunidad_id=v.oportunidad_id
      WHERE v.oportunidad_id=${id}
        AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR v.responsable_id=${actor.usuarioId} OR (v.responsable_id IS NULL AND v.esta_abierta))
    `.execute(requireDatabase(db));
    const row = result.rows[0];
    if (!row) throw new NotFoundError('La oportunidad o no tiene permisos para consultarla');
    return { data: {
      opportunity: { id: row.id, programaId: row.programaId, nombreCompleto: row.nombreCompleto, programa: row.programa, fuente: row.fuente, etapa: { clave: row.estadoEmbudo, descripcion: row.etapaDescripcion, color: row.etapaColor }, cierre: row.estadoCierre, estaAbierta: row.estaAbierta, fechaCreacion: row.fechaCreacion },
      interactions: row.interactions, tasks: row.tasks, history: row.history, editions: row.editions,
    } };
  });

  app.get('/api/v1/oportunidades/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const result = await sql<{
      id: number;
      programaId: number;
      responsableId: number | null;
      estaAbierta: boolean;
      nombreCompleto: string;
      programa: string;
      fuente: string;
      estadoEmbudo: string;
      etapaDescripcion: string;
      etapaColor: string | null;
      estadoCierre: string;
      fechaCreacion: Date;
    }>`
      SELECT v.oportunidad_id AS id, o.programa_id AS "programaId", v.responsable_id AS "responsableId", v.esta_abierta AS "estaAbierta", v.nombre_completo AS "nombreCompleto", v.nombre_programa AS programa,
             v.nombre_fuente AS fuente, v.estado_embudo AS "estadoEmbudo", v.estado_embudo_desc AS "etapaDescripcion", v.estado_embudo_color AS "etapaColor", v.estado_cierre AS "estadoCierre", v.fecha_creacion AS "fechaCreacion"
      FROM crm.v_oportunidades_detalle v
      JOIN crm.oportunidades o ON o.oportunidad_id = v.oportunidad_id
      WHERE v.oportunidad_id = ${id}
        AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR v.responsable_id = ${actor.usuarioId}
             OR (v.responsable_id IS NULL AND v.esta_abierta))
    `.execute(requireDatabase(db));
    const row = result.rows[0];
    if (!row) {
      const exists = await sql<{ found: boolean }>`
        SELECT EXISTS (SELECT 1 FROM crm.oportunidades WHERE oportunidad_id = ${id}) AS found
      `.execute(requireDatabase(db));
      if (exists.rows[0]?.found) throw new ForbiddenError();
      throw new NotFoundError('La oportunidad');
    }
    return {
      data: {
        id: row.id,
        programaId: row.programaId,
        nombreCompleto: row.nombreCompleto,
        programa: row.programa,
        fuente: row.fuente,
        etapa: { clave: row.estadoEmbudo, descripcion: row.etapaDescripcion, color: row.etapaColor },
        cierre: row.estadoCierre,
        estaAbierta: row.estaAbierta,
        fechaCreacion: row.fechaCreacion,
      },
    };
  });

  app.post('/api/v1/oportunidades/:id/cambiar-etapa', async (request) => {
    if (!auth || !gestionarOportunidad) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarOportunidad.cambiarEtapa(actor, id, request.body) };
  });

  app.post('/api/v1/oportunidades/:id/cerrar', async (request) => {
    if (!auth || !gestionarOportunidad) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarOportunidad.cerrar(actor, id, request.body) };
  });

  app.post('/api/v1/oportunidades/:id/reabrir', async (request) => {
    if (!auth || !gestionarOportunidad) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarOportunidad.reabrir(actor, id) };
  });

  app.post('/api/v1/oportunidades/:id/asignar', async (request) => {
    if (!auth || !gestionarOportunidad) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarOportunidad.asignar(actor, id, request.body) };
  });

  app.post('/api/v1/oportunidades/:id/tomar', async (request) => {
    if (!auth || !gestionarOportunidad) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarOportunidad.tomar(actor, id) };
  });

  app.post('/api/v1/oportunidades/:id/interacciones', async (request, reply) => {
    if (!auth || !registrarInteraccion) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return reply.code(201).send({ data: await registrarInteraccion.execute(actor, id, request.body) });
  });

  app.post('/api/v1/oportunidades/:id/tareas', async (request, reply) => {
    if (!auth || !registrarInteraccion) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return reply.code(201).send({ data: await registrarInteraccion.programarTarea(actor, id, request.body) });
  });

  app.get('/api/v1/oportunidades/:id/interacciones', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ id: number; tipoActividad: string; direccion: string; observaciones: string; fechaInteraccion: Date; usuario: string }>`
      SELECT
        i.interaccion_id AS id,
        c.clave AS "tipoActividad",
        i.direccion,
        i.observaciones,
        i.fecha_interaccion AS "fechaInteraccion",
        u.nombre_completo AS usuario
      FROM crm.interacciones i JOIN crm.oportunidades o ON o.oportunidad_id = i.oportunidad_id
      JOIN crm.conceptos c ON c.concepto_id = i.tipo_actividad_id JOIN crm.usuarios u ON u.usuario_id = i.usuario_id
      WHERE i.oportunidad_id = ${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id = ${actor.usuarioId})
      ORDER BY i.fecha_interaccion DESC, i.interaccion_id DESC
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/tareas', async (request) => {
    if (!auth || !gestionarTarea) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const result = await gestionarTarea.listar(actor, request.query);
    return result;
  });

  app.post('/api/v1/tareas/:id/completar', async (request) => {
    if (!auth || !gestionarTarea) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarTarea.cambiarEstado(actor, id, 'COMPLETADA') };
  });

  app.post('/api/v1/tareas/:id/cancelar', async (request) => {
    if (!auth || !gestionarTarea) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    return { data: await gestionarTarea.cambiarEstado(actor, id, 'CANCELADA') };
  });

  app.get('/api/v1/contactos/duplicados', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request));
    const query = parse(z.object({ celular: z.string().optional(), correo: z.string().email().optional() }).refine((v) => v.celular || v.correo), request.query);
    const rows = await sql<{ contacto_id: number; nombres: string; apellidos: string; celular_whatsapp: string | null; correo: string | null }>`SELECT contacto_id,nombres,apellidos,celular_whatsapp,correo FROM crm.contactos WHERE (${query.celular ?? null}::text IS NOT NULL AND celular_normalizado=crm.fn_normalizar_celular(${query.celular ?? null})) OR (${query.correo ?? null}::text IS NOT NULL AND lower(correo)=lower(${query.correo ?? null}))`.execute(requireDatabase(db));
    return { data: rows.rows.map((r) => ({ id: r.contacto_id, nombreCompleto: `${r.nombres} ${r.apellidos}`, celular: r.celular_whatsapp, correo: r.correo })) };
  });

  app.get('/api/v1/contactos', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    const query = parse(z.object({ q: z.string().max(120).optional(), ciudad: z.string().max(80).optional(), noContactar: z.coerce.boolean().optional(), page: z.coerce.number().int().min(1).default(1), pageSize: z.coerce.number().int().min(1).max(100).default(12) }), request.query);
    const filters = sql`FROM crm.contactos c LEFT JOIN crm.oportunidades o ON o.contacto_id=c.contacto_id
      WHERE (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId} OR (o.responsable_id IS NULL AND o.esta_abierta))
      AND (${query.q ?? null}::text IS NULL OR concat_ws(' ',c.nombres,c.apellidos) ILIKE '%'||${query.q ?? null}||'%' OR c.correo ILIKE '%'||${query.q ?? null}||'%' OR c.celular_whatsapp ILIKE '%'||${query.q ?? null}||'%')
      AND (${query.ciudad ?? null}::text IS NULL OR to_jsonb(c)->>'ciudad'=${query.ciudad ?? null}) AND (${query.noContactar ?? null}::boolean IS NULL OR c.no_contactar=${query.noContactar ?? null})`;
    const [rows, count] = await Promise.all([sql<{ id:number;nombres:string;apellidos:string;celular:string|null;correo:string|null;ciudad:string|null;noContactar:boolean }>`
      SELECT DISTINCT c.contacto_id AS id,c.nombres,c.apellidos,c.celular_whatsapp AS celular,c.correo,to_jsonb(c)->>'ciudad' AS ciudad,c.no_contactar AS "noContactar" FROM crm.contactos c LEFT JOIN crm.oportunidades o ON o.contacto_id=c.contacto_id
      WHERE (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId} OR (o.responsable_id IS NULL AND o.esta_abierta))
      AND (${query.q ?? null}::text IS NULL OR concat_ws(' ',c.nombres,c.apellidos) ILIKE '%'||${query.q ?? null}||'%' OR c.correo ILIKE '%'||${query.q ?? null}||'%' OR c.celular_whatsapp ILIKE '%'||${query.q ?? null}||'%')
      AND (${query.ciudad ?? null}::text IS NULL OR to_jsonb(c)->>'ciudad'=${query.ciudad ?? null}) AND (${query.noContactar ?? null}::boolean IS NULL OR c.no_contactar=${query.noContactar ?? null}) ORDER BY c.contacto_id DESC LIMIT ${query.pageSize} OFFSET ${(query.page - 1) * query.pageSize}
    `.execute(requireDatabase(db)), sql<{ total:number }>`SELECT count(DISTINCT c.contacto_id)::int total ${filters}`.execute(requireDatabase(db))]);
    return { data: rows.rows.map((r) => ({ id:r.id,nombreCompleto:`${r.nombres} ${r.apellidos}`,celular:r.celular,correo:r.correo,ciudad:r.ciudad,noContactar:r.noContactar })), meta: { page: query.page, pageSize: query.pageSize, total: count.rows[0]?.total ?? 0 } };
  });

  app.post('/api/v1/contactos/:id/no-contactar', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor=await auth.authenticate(bearerToken(request)); if (!['ADMIN','DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id }=parse(z.object({id:z.coerce.number().int().positive()}),request.params); const input=parse(z.object({activo:z.boolean()}).strict(),request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async(trx)=> { const found=await sql<{found:boolean}>`SELECT EXISTS(SELECT 1 FROM crm.contactos WHERE contacto_id=${id}) AS found`.execute(trx); if(!found.rows[0]?.found) throw new NotFoundError('El contacto'); await sql`UPDATE crm.contactos SET no_contactar=${input.activo},fecha_no_contactar=CASE WHEN ${input.activo} THEN now() ELSE NULL END WHERE contacto_id=${id}`.execute(trx); }); return {data:{id,noContactar:input.activo}};
  });
  app.patch('/api/v1/contactos/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ nombres: z.string().trim().min(1).max(120).optional(), apellidos: z.string().trim().min(1).max(120).optional(), celular: z.string().trim().max(40).nullable().optional(), correo: z.string().trim().email().max(254).nullable().optional(), profesion: z.string().trim().max(120).nullable().optional(), empresa: z.string().trim().max(160).nullable().optional(), ciudad: z.string().trim().max(80).nullable().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ contactoId: number }>`UPDATE crm.contactos SET nombres=COALESCE(${body.nombres ?? null},nombres), apellidos=COALESCE(${body.apellidos ?? null},apellidos), celular_whatsapp=CASE WHEN ${body.celular === undefined} THEN celular_whatsapp ELSE ${body.celular ?? null} END, correo=CASE WHEN ${body.correo === undefined} THEN correo ELSE ${body.correo ?? null} END, profesion=CASE WHEN ${body.profesion === undefined} THEN profesion ELSE ${body.profesion ?? null} END, empresa=CASE WHEN ${body.empresa === undefined} THEN empresa ELSE ${body.empresa ?? null} END, ciudad=CASE WHEN ${body.ciudad === undefined} THEN ciudad ELSE ${body.ciudad ?? null} END WHERE contacto_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR EXISTS(SELECT 1 FROM crm.oportunidades o WHERE o.contacto_id=crm.contactos.contacto_id AND o.responsable_id=${actor.usuarioId})) RETURNING contacto_id`.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('El contacto o no tiene permisos para modificarlo');
    });
    return { data: { id } };
  });
  app.get('/api/v1/metricas/dashboard', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); const database = requireDatabase(db); const scoped = actor.rol === 'ASESOR_COMERCIAL';
    const query = parse(z.object({ desde: z.coerce.date().optional(), hasta: z.coerce.date().optional() }).refine((value) => !value.desde || !value.hasta || value.desde <= value.hasta, { path: ['hasta'], message: 'La fecha final no puede ser anterior a la inicial.' }), request.query);
    const desde = query.desde ?? null; const hasta = query.hasta ?? null;
    const [summary, tasks, programs, history, conversion] = await Promise.all([
      sql<{ oportunidades: number; abiertas: number; contactos: number; postulaciones: number }>`SELECT count(*)::int oportunidades,count(*) FILTER(WHERE o.esta_abierta)::int abiertas,count(DISTINCT o.contacto_id)::int contactos,(SELECT count(*)::int FROM crm.postulaciones p JOIN crm.oportunidades po ON po.oportunidad_id=p.oportunidad_id WHERE (${!scoped} OR po.responsable_id=${actor.usuarioId}) AND (${desde}::timestamptz IS NULL OR p.fecha_postulacion >= ${desde}) AND (${hasta}::timestamptz IS NULL OR p.fecha_postulacion < (${hasta}::timestamptz + interval '1 day')))::int postulaciones FROM crm.oportunidades o WHERE (${!scoped} OR o.responsable_id=${actor.usuarioId}) AND (${desde}::timestamptz IS NULL OR o.fecha_creacion >= ${desde}) AND (${hasta}::timestamptz IS NULL OR o.fecha_creacion < (${hasta}::timestamptz + interval '1 day'))`.execute(database),
      sql<{ pendientes: number; vencidas: number }>`SELECT count(*) FILTER(WHERE c.clave='PENDIENTE')::int pendientes,count(*) FILTER(WHERE c.clave='PENDIENTE' AND t.fecha_programada<now())::int vencidas FROM crm.tareas_seguimiento t JOIN crm.conceptos c ON c.concepto_id=t.estado_tarea_id WHERE (${!scoped} OR t.responsable_id=${actor.usuarioId}) AND (${desde}::timestamptz IS NULL OR t.fecha_programada >= ${desde}) AND (${hasta}::timestamptz IS NULL OR t.fecha_programada < (${hasta}::timestamptz + interval '1 day'))`.execute(database),
      sql<{ programa: string; total: number }>`SELECT p.nombre_programa programa,count(*)::int total FROM crm.oportunidades o JOIN crm.programas_academicos p ON p.programa_id=o.programa_id WHERE (${!scoped} OR o.responsable_id=${actor.usuarioId}) AND (${desde}::timestamptz IS NULL OR o.fecha_creacion >= ${desde}) AND (${hasta}::timestamptz IS NULL OR o.fecha_creacion < (${hasta}::timestamptz + interval '1 day')) GROUP BY p.nombre_programa ORDER BY total DESC LIMIT 5`.execute(database),
      sql<{ periodo: string; oportunidades: number; postulaciones: number; matriculas: number }>`SELECT to_char(date_trunc('month',o.fecha_creacion),'YYYY-MM') periodo,count(DISTINCT o.oportunidad_id)::int oportunidades,count(DISTINCT p.postulacion_id)::int postulaciones,count(DISTINCT m.matricula_id)::int matriculas FROM crm.oportunidades o LEFT JOIN crm.postulaciones p ON p.oportunidad_id=o.oportunidad_id LEFT JOIN crm.matriculas m ON m.oportunidad_id=o.oportunidad_id WHERE (${!scoped} OR o.responsable_id=${actor.usuarioId}) AND o.fecha_creacion>=date_trunc('month',now())-interval '5 months' GROUP BY 1 ORDER BY 1`.execute(database),
      sql<{ dimension: string; nombre: string; oportunidades: number; postulaciones: number; matriculas: number }>`SELECT 'RESPONSABLE' dimension,coalesce(u.nombre_completo,'Sin asignar') nombre,count(DISTINCT o.oportunidad_id)::int oportunidades,count(DISTINCT p.postulacion_id)::int postulaciones,count(DISTINCT m.matricula_id)::int matriculas FROM crm.oportunidades o LEFT JOIN crm.usuarios u ON u.usuario_id=o.responsable_id LEFT JOIN crm.postulaciones p ON p.oportunidad_id=o.oportunidad_id LEFT JOIN crm.matriculas m ON m.oportunidad_id=o.oportunidad_id WHERE (${!scoped} OR o.responsable_id=${actor.usuarioId}) GROUP BY 1,2 UNION ALL SELECT 'FUENTE',f.nombre_fuente,count(DISTINCT o.oportunidad_id)::int,count(DISTINCT p.postulacion_id)::int,count(DISTINCT m.matricula_id)::int FROM crm.oportunidades o JOIN crm.fuentes_marketing f ON f.fuente_id=o.fuente_id LEFT JOIN crm.postulaciones p ON p.oportunidad_id=o.oportunidad_id LEFT JOIN crm.matriculas m ON m.oportunidad_id=o.oportunidad_id WHERE (${!scoped} OR o.responsable_id=${actor.usuarioId}) GROUP BY 1,2`.execute(database),
    ]);
    return { data: { ...(summary.rows[0] ?? { oportunidades: 0, abiertas: 0, contactos: 0, postulaciones: 0 }), ...(tasks.rows[0] ?? { pendientes: 0, vencidas: 0 }), programas: programs.rows, historico: history.rows, conversion: conversion.rows.map((row) => ({ ...row, tasaPostulacion: row.oportunidades ? Number(((row.postulaciones / row.oportunidades) * 100).toFixed(1)) : 0, tasaMatricula: row.oportunidades ? Number(((row.matriculas / row.oportunidades) * 100).toFixed(1)) : 0 })), periodo: { desde, hasta } } };
  });

  app.get('/api/v1/alertas', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const scoped = actor.rol === 'ASESOR_COMERCIAL';
    const rows = await sql<{ id: number; descripcion: string; fechaProgramada: Date; oportunidadId: number; contacto: string; programa: string; vencida: boolean }>`
      SELECT t.tarea_id AS id,t.descripcion,t.fecha_programada AS "fechaProgramada",o.oportunidad_id AS "oportunidadId",
             concat(c.nombres, ' ', c.apellidos) AS contacto,p.nombre_programa AS programa,(t.fecha_programada < now()) AS vencida
      FROM crm.tareas_seguimiento t JOIN crm.oportunidades o ON o.oportunidad_id=t.oportunidad_id
      JOIN crm.contactos c ON c.contacto_id=o.contacto_id JOIN crm.programas_academicos p ON p.programa_id=o.programa_id
      JOIN crm.conceptos estado ON estado.concepto_id=t.estado_tarea_id
      WHERE estado.clave='PENDIENTE' AND (${!scoped} OR t.responsable_id=${actor.usuarioId})
        AND t.fecha_programada <= now() + interval '7 days'
      ORDER BY t.fecha_programada ASC,t.tarea_id ASC LIMIT 100
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });
  app.get('/api/v1/notificaciones', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    const rows = await sql<{ id: number; tipo: string; titulo: string; mensaje: string; enlace: string | null; leidaEn: Date | null; creadaEn: Date }>`SELECT notificacion_id AS id,tipo,titulo,mensaje,enlace,leida_en AS "leidaEn",creada_en AS "creadaEn" FROM crm.notificaciones WHERE usuario_id=${actor.usuarioId} ORDER BY creada_en DESC LIMIT 50`.execute(requireDatabase(db));
    return { data: rows.rows };
  });
  app.post('/api/v1/notificaciones/:id/leida', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    await sql`UPDATE crm.notificaciones SET leida_en=COALESCE(leida_en,now()) WHERE notificacion_id=${id} AND usuario_id=${actor.usuarioId}`.execute(requireDatabase(db)); return { data: { id } };
  });

  app.get('/api/v1/programas', async (request) => { if(!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request)); const rows=await sql<{id:number;codigo:string;nombre:string;activo:boolean}>`SELECT programa_id AS id,codigo,nombre_programa AS nombre,activo FROM crm.programas_academicos ORDER BY nombre_programa`.execute(requireDatabase(db)); return {data:rows.rows}; });
  app.get('/api/v1/fuentes', async (request) => { if(!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request)); const rows=await sql<{id:number;nombre:string;activo:boolean}>`SELECT fuente_id AS id,nombre_fuente AS nombre,activo FROM crm.fuentes_marketing ORDER BY nombre_fuente`.execute(requireDatabase(db)); return {data:rows.rows}; });
  app.get('/api/v1/usuarios', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const query = parse(z.object({ rol: z.enum(['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL', 'MARKETING']).optional(), activo: z.coerce.boolean().optional() }), request.query);
    const rows = await sql<{ id: number; nombreCompleto: string; correo: string; telefono: string | null; rol: string; activo: boolean }>`
      SELECT u.usuario_id AS id, u.nombre_completo AS "nombreCompleto", u.correo, u.telefono, r.clave AS rol, u.activo
      FROM crm.usuarios u JOIN crm.conceptos r ON r.concepto_id = u.rol_id
      WHERE (${query.rol ?? null}::text IS NULL OR r.clave = ${query.rol ?? null})
        AND (${query.activo ?? null}::boolean IS NULL OR u.activo = ${query.activo ?? null})
      ORDER BY u.nombre_completo
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });
  app.post('/api/v1/programas', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const body = parse(z.object({ codigo: z.string().trim().min(2).max(40), nombre: z.string().trim().min(3).max(180), tipo: z.string().trim().min(1).max(80), modalidad: z.string().trim().min(1).max(80), descripcion: z.string().trim().max(4000).nullable().optional() }).strict(), request.body);
    const id = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`
        INSERT INTO crm.programas_academicos(codigo,nombre_programa,tipo_programa_id,modalidad_id,descripcion)
        SELECT ${body.codigo}, ${body.nombre}, crm.fn_concepto_id(3, ${body.tipo}), crm.fn_concepto_id(9, ${body.modalidad}), ${body.descripcion ?? null}
        WHERE crm.fn_concepto_id(3, ${body.tipo}) IS NOT NULL AND crm.fn_concepto_id(9, ${body.modalidad}) IS NOT NULL
        RETURNING programa_id AS id
      `.execute(trx);
      if (!result.rows[0]) throw new DomainRuleError('CATALOGO_INVALIDO', 'El tipo o la modalidad del programa no son válidos.');
      return result.rows[0].id;
    });
    return reply.code(201).send({ data: { id } });
  });
  app.patch('/api/v1/programas/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ nombre: z.string().trim().min(3).max(180).optional(), descripcion: z.string().trim().max(4000).nullable().optional(), activo: z.boolean().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`
        UPDATE crm.programas_academicos
        SET nombre_programa = COALESCE(${body.nombre ?? null}, nombre_programa),
            descripcion = CASE WHEN ${body.descripcion === undefined} THEN descripcion ELSE ${body.descripcion ?? null} END,
            activo = COALESCE(${body.activo ?? null}, activo)
        WHERE programa_id = ${id}
        RETURNING programa_id AS id
      `.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('El programa');
    });
    return { data: { id } };
  });
  app.get('/api/v1/programas/:id/ediciones', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ id: number; codigo: string; fechaInicioInscripcion: Date | null; fechaInicio: Date | null; fechaFin: Date | null; cupoMaximo: number | null; precioTotal: string | null; moneda: string; nroCuotas: number | null; activo: boolean }>`
      SELECT edicion_id AS id, codigo_edicion AS codigo, fecha_inicio_inscripcion AS "fechaInicioInscripcion", fecha_inicio AS "fechaInicio", fecha_fin AS "fechaFin", cupo_maximo AS "cupoMaximo", precio_total::text AS "precioTotal", moneda, nro_cuotas AS "nroCuotas", activo
      FROM crm.programa_ediciones WHERE programa_id = ${id} ORDER BY activo DESC, fecha_inicio DESC NULLS LAST, edicion_id DESC
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });
  app.post('/api/v1/programas/:id/ediciones', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ codigo: z.string().trim().min(2).max(80), fechaInicioInscripcion: z.coerce.date().nullable().optional(), fechaInicio: z.coerce.date().nullable().optional(), fechaFin: z.coerce.date().nullable().optional(), cupoMaximo: z.number().int().positive().nullable().optional(), precioTotal: z.coerce.number().nonnegative().nullable().optional(), moneda: z.string().trim().length(3).default('BOB'), nroCuotas: z.number().int().positive().nullable().optional() }).strict().refine((value) => !value.fechaInicio || !value.fechaFin || value.fechaInicio <= value.fechaFin, { path: ['fechaFin'], message: 'La fecha final no puede ser anterior al inicio.' }), request.body);
    const editionId = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`
        INSERT INTO crm.programa_ediciones(programa_id,codigo_edicion,fecha_inicio_inscripcion,fecha_inicio,fecha_fin,cupo_maximo,precio_total,moneda,nro_cuotas)
        SELECT programa_id, ${body.codigo}, ${body.fechaInicioInscripcion ?? null}, ${body.fechaInicio ?? null}, ${body.fechaFin ?? null}, ${body.cupoMaximo ?? null}, ${body.precioTotal ?? null}, ${body.moneda.toUpperCase()}, ${body.nroCuotas ?? null}
        FROM crm.programas_academicos WHERE programa_id = ${id}
        RETURNING edicion_id AS id
      `.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('El programa'); return result.rows[0].id;
    });
    return reply.code(201).send({ data: { id: editionId, programaId: id } });
  });
  app.post('/api/v1/fuentes', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'DIRECTOR', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const body = parse(z.object({ nombre: z.string().trim().min(2).max(160), tipo: z.string().trim().min(1).max(80) }).strict(), request.body);
    const id = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`INSERT INTO crm.fuentes_marketing(nombre_fuente,tipo_fuente_id) SELECT ${body.nombre},crm.fn_concepto_id(14,${body.tipo}) WHERE crm.fn_concepto_id(14,${body.tipo}) IS NOT NULL RETURNING fuente_id AS id`.execute(trx);
      if (!result.rows[0]) throw new DomainRuleError('CATALOGO_INVALIDO', 'El tipo de fuente no es válido.'); return result.rows[0].id;
    });
    return reply.code(201).send({ data: { id } });
  });
  app.patch('/api/v1/fuentes/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'DIRECTOR', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params); const body = parse(z.object({ activo: z.boolean() }).strict(), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.fuentes_marketing SET activo=${body.activo} WHERE fuente_id=${id} RETURNING fuente_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('La fuente'); });
    return { data: { id } };
  });
  app.get('/api/v1/campanas', async (request) => { if(!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request)); const rows=await sql<{campanaId:number;fuenteId:number;nombre:string;activo:boolean;gastoReal:string}>`SELECT campana_id,fuente_id,nombre,activo,gasto_real FROM crm.campanas ORDER BY nombre`.execute(requireDatabase(db)); return {data:rows.rows.map(r=>({id:r.campanaId,fuenteId:r.fuenteId,nombre:r.nombre,activo:r.activo,gastoReal:r.gastoReal}))}; });
  app.post('/api/v1/campanas', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const body = parse(z.object({ fuenteId: z.number().int().positive(), nombre: z.string().trim().min(3).max(180), programaId: z.number().int().positive().nullable().optional(), utmCampaign: z.string().trim().max(180).nullable().optional(), fechaInicio: z.coerce.date().nullable().optional(), fechaFin: z.coerce.date().nullable().optional(), presupuesto: z.coerce.number().nonnegative().nullable().optional() }).strict().refine((value) => !value.fechaInicio || !value.fechaFin || value.fechaFin >= value.fechaInicio, { message: 'La fecha final no puede ser anterior a la fecha inicial.', path: ['fechaFin'] }), request.body);
    const result = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const row = await sql<{ campanaId: number }>`INSERT INTO crm.campanas(fuente_id,nombre,programa_id,utm_campaign,fecha_inicio,fecha_fin,presupuesto) SELECT ${body.fuenteId},${body.nombre},${body.programaId ?? null},${body.utmCampaign ?? null},${body.fechaInicio ?? null},${body.fechaFin ?? null},${body.presupuesto ?? null} WHERE EXISTS(SELECT 1 FROM crm.fuentes_marketing WHERE fuente_id=${body.fuenteId} AND activo) RETURNING campana_id`.execute(trx);
      if (!row.rows[0]) throw new NotFoundError('La fuente de marketing activa'); return row.rows[0].campanaId;
    });
    return reply.code(201).send({ data: { id: result } });
  });
  app.patch('/api/v1/campanas/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ activo: z.boolean().optional(), gastoReal: z.coerce.number().nonnegative().optional(), presupuesto: z.coerce.number().nonnegative().nullable().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ campanaId: number }>`UPDATE crm.campanas SET activo=COALESCE(${body.activo ?? null},activo), gasto_real=COALESCE(${body.gastoReal ?? null},gasto_real), presupuesto=CASE WHEN ${body.presupuesto === undefined} THEN presupuesto ELSE ${body.presupuesto ?? null} END WHERE campana_id=${id} RETURNING campana_id`.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('La campaña');
    });
    return { data: { id } };
  });

  app.post('/api/v1/oportunidades/:id/postulacion', async (request, reply) => {
    if(!auth) throw new ServiceUnavailableError(); const actor=await auth.authenticate(bearerToken(request)); if(actor.rol==='MARKETING') throw new ForbiddenError(); const {id}=parse(z.object({id:z.coerce.number().int().positive()}),request.params); const body=parse(z.object({edicionId:z.number().int().positive()}).strict(),request.body);
    const result = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const opportunity = await sql<{ programaId: number }>`
        SELECT programa_id AS "programaId" FROM crm.oportunidades
        WHERE oportunidad_id = ${id}
          AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR responsable_id = ${actor.usuarioId})
        FOR UPDATE
      `.execute(trx);
      if (!opportunity.rows[0]) throw new NotFoundError('La oportunidad');
      const edition = await sql<{ found: boolean }>`
        SELECT EXISTS(SELECT 1 FROM crm.programa_ediciones WHERE edicion_id = ${body.edicionId} AND programa_id = ${opportunity.rows[0].programaId} AND activo) AS found
      `.execute(trx);
      if (!edition.rows[0]?.found) throw new DomainRuleError('EDICION_INVALIDA', 'La edición debe estar activa y pertenecer al programa de la oportunidad.');
      const existing = await sql<{ found: boolean }>`SELECT EXISTS(SELECT 1 FROM crm.postulaciones WHERE oportunidad_id = ${id}) AS found`.execute(trx);
      if (existing.rows[0]?.found) throw new DomainRuleError('POSTULACION_DUPLICADA', 'La oportunidad ya tiene una postulación registrada.');
      const inserted = await sql<{ postulacion_id: number }>`INSERT INTO crm.postulaciones(oportunidad_id,edicion_id) VALUES(${id},${body.edicionId}) RETURNING postulacion_id`.execute(trx);
      return inserted.rows[0]!.postulacion_id;
    });
    return reply.code(201).send({ data: { id: result, oportunidadId: id, estado: 'EN_REVISION' } });
  });
  app.get('/api/v1/postulaciones', async (request) => { if(!auth) throw new ServiceUnavailableError(); const actor=await auth.authenticate(bearerToken(request)); if(actor.rol==='MARKETING') throw new ForbiddenError(); const q=parse(z.object({estado:z.enum(['EN_REVISION','OBSERVADA','ADMITIDA','RECHAZADA']).optional(),programaId:z.coerce.number().int().positive().optional(),edicionId:z.coerce.number().int().positive().optional(),desde:z.coerce.date().optional(),hasta:z.coerce.date().optional()}).refine(v=>!v.desde||!v.hasta||v.desde<=v.hasta,{path:['hasta'],message:'Rango de fechas inválido.'}),request.query); const hastaExclusiva=q.hasta?new Date(q.hasta.getTime()+86_400_000):null; const rows=await sql<{postulacionId:number;oportunidadId:number;edicionId:number;estado:string;fechaPostulacion:Date;postulante:string;programa:string;edicion:string}>`SELECT p.postulacion_id AS "postulacionId",p.oportunidad_id AS "oportunidadId",p.edicion_id AS "edicionId",c.clave estado,p.fecha_postulacion AS "fechaPostulacion",concat_ws(' ',co.nombres,co.apellidos) postulante,pa.nombre_programa programa,e.codigo_edicion edicion FROM crm.postulaciones p JOIN crm.oportunidades o ON o.oportunidad_id=p.oportunidad_id JOIN crm.contactos co ON co.contacto_id=o.contacto_id JOIN crm.programas_academicos pa ON pa.programa_id=o.programa_id JOIN crm.programa_ediciones e ON e.edicion_id=p.edicion_id JOIN crm.conceptos c ON c.concepto_id=p.estado_postulacion_id WHERE (${q.estado??null}::text IS NULL OR c.clave=${q.estado??null}) AND (${q.programaId??null}::bigint IS NULL OR pa.programa_id=${q.programaId??null}) AND (${q.edicionId??null}::bigint IS NULL OR p.edicion_id=${q.edicionId??null}) AND (${q.desde??null}::timestamptz IS NULL OR p.fecha_postulacion>=${q.desde??null}) AND (${hastaExclusiva}::timestamptz IS NULL OR p.fecha_postulacion<${hastaExclusiva}) ORDER BY p.fecha_postulacion DESC`.execute(requireDatabase(db)); return {data:rows.rows.map(r=>({id:r.postulacionId,postulacionId:r.postulacionId,oportunidadId:r.oportunidadId,edicionId:r.edicionId,estado:r.estado,fechaPostulacion:r.fechaPostulacion,postulante:r.postulante,programa:r.programa,edicion:r.edicion}))}; });
  app.patch('/api/v1/postulaciones/:id', async (request) => { if(!auth) throw new ServiceUnavailableError(); const actor=await auth.authenticate(bearerToken(request)); if(!['ADMIN','DIRECTOR'].includes(actor.rol)) throw new ForbiddenError(); const {id}=parse(z.object({id:z.coerce.number().int().positive()}),request.params); const body=parse(z.object({estado:z.enum(['EN_REVISION','OBSERVADA','ADMITIDA','RECHAZADA']),observaciones:z.string().max(4000).nullable().optional(),autorizacionFormal:z.boolean().optional()}).strict().refine(v=>v.estado!=='ADMITIDA'||v.autorizacionFormal===true,{path:['autorizacionFormal'],message:'La admisión requiere autorización formal.'}),request.body); await new PgUnitOfWork(requireDatabase(db)).run(actor,async trx=>{const found=await sql<{found:boolean}>`SELECT EXISTS(SELECT 1 FROM crm.postulaciones WHERE postulacion_id=${id}) AS found`.execute(trx);if(!found.rows[0]?.found)throw new NotFoundError('La postulación');await sql`UPDATE crm.postulaciones SET estado_postulacion_id=crm.fn_concepto_id(10,${body.estado}),observaciones=${body.observaciones??null},fecha_revision=now(),revisado_por_usuario_id=${actor.usuarioId},autorizado_por_usuario_id=CASE WHEN ${body.estado}='ADMITIDA' THEN ${actor.usuarioId} ELSE NULL END,fecha_autorizacion=CASE WHEN ${body.estado}='ADMITIDA' THEN now() ELSE NULL END WHERE postulacion_id=${id}`.execute(trx);}); return {data:{id,estado:body.estado}}; });
  app.post('/api/v1/postulaciones/:id/documentos/:tipoDocumento/archivo', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id, tipoDocumento } = parse(z.object({ id: z.coerce.number().int().positive(), tipoDocumento: z.string().regex(/^[A-Z_]{2,80}$/) }), request.params);
    const part = await request.file(); if (!part) throw new DomainRuleError('ARCHIVO_REQUERIDO', 'Debe adjuntar un archivo.');
    const kind = acceptedDocuments[part.mimetype]; if (!kind) throw new DomainRuleError('TIPO_ARCHIVO_INVALIDO', 'Solo se permiten archivos PDF, JPG o PNG.');
    const content = await part.toBuffer(); if (part.file.truncated || !kind.signature(content)) throw new DomainRuleError('ARCHIVO_INVALIDO', 'El archivo está incompleto o su contenido no coincide con el tipo declarado.');
    if (config.DOCUMENTS_REQUIRE_ANTIVIRUS && !config.CLAMAV_BIN) throw new ServiceUnavailableError();
    const directory = resolve(config.DOCUMENT_STORAGE_PATH); await mkdir(directory, { recursive: true });
    const temporary = join(directory, `${randomUUID()}.upload`);
    await writeFile(temporary, content, { flag: 'wx' });
    try {
      if (config.CLAMAV_BIN) await execFileAsync(config.CLAMAV_BIN, ['--no-summary', temporary], { timeout: 30_000 });
      const filename = `${id}-${tipoDocumento}-${createHash('sha256').update(content).digest('hex')}.${kind.extension}`;
      await rename(temporary, join(directory, filename));
      const url = `/api/v1/postulaciones/${id}/documentos/${tipoDocumento}/archivo`;
      await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { await sql`INSERT INTO crm.documentos_postulacion(postulacion_id,tipo_documento_id,recibido,fecha_recepcion,url_archivo) VALUES(${id},crm.fn_concepto_id(11,${tipoDocumento}),true,now(),${url}) ON CONFLICT(postulacion_id,tipo_documento_id) DO UPDATE SET recibido=true,fecha_recepcion=now(),url_archivo=EXCLUDED.url_archivo,verificado=false,verificado_por_usuario_id=NULL`.execute(trx); });
      return reply.code(201).send({ data: { postulacionId: id, tipoDocumento, urlArchivo: url, nombreOriginal: part.filename, tipo: kind.mime, bytes: content.byteLength } });
    } catch (error) { await rm(temporary, { force: true }); throw error; }
  });
  app.get('/api/v1/postulaciones/:id/documentos/:tipoDocumento/archivo', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id, tipoDocumento } = parse(z.object({ id: z.coerce.number().int().positive(), tipoDocumento: z.string().regex(/^[A-Z_]{2,80}$/) }), request.params);
    const doc = await sql<{ url: string | null }>`SELECT d.url_archivo AS url FROM crm.documentos_postulacion d JOIN crm.postulaciones p ON p.postulacion_id=d.postulacion_id JOIN crm.oportunidades o ON o.oportunidad_id=p.oportunidad_id WHERE d.postulacion_id=${id} AND d.tipo_documento_id=crm.fn_concepto_id(11,${tipoDocumento}) AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId})`.execute(requireDatabase(db));
    if (!doc.rows[0]?.url) throw new NotFoundError('El archivo');
    const directory = resolve(config.DOCUMENT_STORAGE_PATH); const prefix = `${id}-${tipoDocumento}-`;
    const entries = await (await import('node:fs/promises')).readdir(directory); const name = entries.find((item) => item.startsWith(prefix)); if (!name) throw new NotFoundError('El archivo');
    const file = await readFile(join(directory, name)); const kind = name.endsWith('.pdf') ? acceptedDocuments['application/pdf'] : name.endsWith('.png') ? acceptedDocuments['image/png'] : acceptedDocuments['image/jpeg']; if (!kind) throw new NotFoundError('El archivo');
    return reply.header('Content-Disposition', `attachment; filename="${tipoDocumento}.${kind.extension}"`).type(kind.mime).send(file);
  });
  app.put('/api/v1/postulaciones/:id/documentos/:tipoDocumento', async (request) => { if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(actor.rol==='MARKETING')throw new ForbiddenError();const {id,tipoDocumento}=parse(z.object({id:z.coerce.number().int().positive(),tipoDocumento:z.string().min(1).max(80)}),request.params);const body=parse(z.object({recibido:z.boolean(),urlArchivo:z.string().url().nullable().optional()}).strict(),request.body);await new PgUnitOfWork(requireDatabase(db)).run(actor,async trx=>{await sql`INSERT INTO crm.documentos_postulacion(postulacion_id,tipo_documento_id,recibido,fecha_recepcion,url_archivo) VALUES(${id},crm.fn_concepto_id(11,${tipoDocumento}),${body.recibido},CASE WHEN ${body.recibido} THEN now() ELSE NULL END,${body.urlArchivo??null}) ON CONFLICT(postulacion_id,tipo_documento_id) DO UPDATE SET recibido=EXCLUDED.recibido,fecha_recepcion=EXCLUDED.fecha_recepcion,url_archivo=EXCLUDED.url_archivo`.execute(trx);});return {data:{postulacionId:id,tipoDocumento,recibido:body.recibido}}; });
  app.post('/api/v1/oportunidades/:id/matricula', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ edicionId: z.number().int().positive(), montoTotal: z.coerce.number().nonnegative(), descuento: z.coerce.number().nonnegative().optional() }).strict().refine((value) => (value.descuento ?? 0) <= value.montoTotal, { path: ['descuento'], message: 'El descuento no puede superar el monto total.' }), request.body);
    const enrollment = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const application = await sql<{ contactoId: number; postulacionId: number; nroCuotas: number | null; fechaBase: Date | null; cupoMaximo: number | null; inscritos: number; cerrada: boolean }>`
        SELECT o.contacto_id AS "contactoId", p.postulacion_id AS "postulacionId", e.nro_cuotas AS "nroCuotas", COALESCE(e.fecha_inicio_inscripcion, e.fecha_inicio, CURRENT_DATE)::date AS "fechaBase",e.cupo_maximo AS "cupoMaximo",e.inscripciones_cerradas AS cerrada,(SELECT count(*)::int FROM crm.matriculas mx WHERE mx.edicion_id=e.edicion_id AND mx.estado_matricula_id=crm.fn_concepto_id(17,'ACTIVA')) AS inscritos
        FROM crm.oportunidades o
        JOIN crm.postulaciones p ON p.oportunidad_id = o.oportunidad_id AND p.estado_postulacion_id = crm.fn_concepto_id(10, 'ADMITIDA') AND p.edicion_id = ${body.edicionId}
        JOIN crm.programa_ediciones e ON e.edicion_id = p.edicion_id AND e.activo
        WHERE o.oportunidad_id = ${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id = ${actor.usuarioId})
        FOR UPDATE
      `.execute(trx);
      const row = application.rows[0];
      if (!row) throw new DomainRuleError('POSTULACION_NO_ADMITIDA', 'La matrícula requiere una postulación admitida para la edición activa seleccionada.');
      if (row.cerrada) throw new DomainRuleError('INSCRIPCIONES_CERRADAS', 'Las inscripciones de esta edición están cerradas.');
      if (row.cupoMaximo !== null && row.inscritos >= row.cupoMaximo) { const position=await sql<{pos:number}>`SELECT coalesce(max(posicion),0)::int+1 AS pos FROM crm.lista_espera_edicion WHERE edicion_id=${body.edicionId} FOR UPDATE`.execute(trx); await sql`INSERT INTO crm.lista_espera_edicion(edicion_id,postulacion_id,posicion) VALUES(${body.edicionId},${row.postulacionId},${position.rows[0]!.pos}) ON CONFLICT(postulacion_id) DO NOTHING`.execute(trx); throw new DomainRuleError('CUPO_AGOTADO', 'El cupo está completo; la postulación fue registrada en lista de espera.'); }
      const inserted = await sql<{ id: number }>`
        INSERT INTO crm.matriculas(oportunidad_id, contacto_id, edicion_id, postulacion_id, monto_total, descuento, registrado_por_usuario_id)
        VALUES(${id}, ${row.contactoId}, ${body.edicionId}, ${row.postulacionId}, ${body.montoTotal}, ${body.descuento ?? 0}, ${actor.usuarioId})
        RETURNING matricula_id AS id
      `.execute(trx);
      const matriculaId = inserted.rows[0]!.id;
      const installments = Math.max(1, row.nroCuotas ?? 1);
      const net = Number((body.montoTotal - (body.descuento ?? 0)).toFixed(2));
      const baseAmount = Number((net / installments).toFixed(2));
      for (let number = 1; number <= installments; number += 1) {
        const amount = number === installments ? Number((net - baseAmount * (installments - 1)).toFixed(2)) : baseAmount;
        const due = new Date(row.fechaBase ?? new Date()); due.setDate(due.getDate() + (number - 1) * 30);
        await sql`INSERT INTO crm.cuotas(matricula_id, nro_cuota, concepto_cobro, monto, fecha_vencimiento) VALUES(${matriculaId}, ${number}, ${`Cuota ${number} de ${installments}`}, ${amount}, ${due})`.execute(trx);
      }
      return { id: matriculaId, cuotas: installments };
    });
    return reply.code(201).send({ data: { ...enrollment, oportunidadId: id } });
  });
  app.post('/api/v1/cuotas/:id/pagos', async (request) => {if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(!['ADMIN','DIRECTOR'].includes(actor.rol))throw new ForbiddenError();const {id}=parse(z.object({id:z.coerce.number().int().positive()}),request.params);const body=parse(z.object({monto:z.coerce.number().positive(),fechaPago:z.coerce.date().optional(),metodoPago:z.string().max(80).optional(),referencia:z.string().max(160).optional()}).strict(),request.body);await new PgUnitOfWork(requireDatabase(db)).run(actor,async trx=>{const r=await sql<{cuota_id:number}>`UPDATE crm.cuotas SET monto_pagado=monto_pagado+${body.monto},fecha_pago=${body.fechaPago??new Date()},metodo_pago=${body.metodoPago??null},referencia_pago=${body.referencia??null} WHERE cuota_id=${id} AND monto_pagado+${body.monto}<=monto RETURNING cuota_id`.execute(trx);if(!r.rows[0])throw new DomainRuleError('PAGO_INVALIDO','La cuota no existe o el pago supera el saldo.');});return {data:{id}};});
  app.get('/api/v1/remarketing', async (request) => {if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(actor.rol==='ASESOR_COMERCIAL')throw new ForbiddenError();const rows=await sql<{oportunidad_id:number;contacto_id:number;programa_id:number;nombres:string;apellidos:string;celular_whatsapp:string|null;correo:string|null;estado_cierre:string}>`SELECT oportunidad_id,contacto_id,programa_id,nombres,apellidos,celular_whatsapp,correo,estado_cierre FROM crm.v_remarketing_base WHERE NOT no_contactar ORDER BY oportunidad_id DESC LIMIT 1000`.execute(requireDatabase(db));return {data:rows.rows.map(r=>({oportunidadId:r.oportunidad_id,contacto:{id:r.contacto_id,nombreCompleto:`${r.nombres} ${r.apellidos}`,celular:r.celular_whatsapp,correo:r.correo},programaId:r.programa_id,cierre:r.estado_cierre}))};});
  app.get('/api/v1/eventos', async (request) => {if(!auth)throw new ServiceUnavailableError();await auth.authenticate(bearerToken(request));const rows=await sql<{evento_id:number;nombre:string;tipo:string;fecha_evento:Date;lugar:string|null;activo:boolean}>`SELECT e.evento_id,e.nombre,c.clave tipo,e.fecha_evento,e.lugar,e.activo FROM crm.eventos e JOIN crm.conceptos c ON c.concepto_id=e.tipo_evento_id ORDER BY e.fecha_evento DESC`.execute(requireDatabase(db));return {data:rows.rows.map(r=>({id:r.evento_id,nombre:r.nombre,tipo:r.tipo,fechaEvento:r.fecha_evento,lugar:r.lugar,activo:r.activo}))};});
  app.post('/api/v1/eventos', async (request,reply) => {if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(!['ADMIN','MARKETING'].includes(actor.rol))throw new ForbiddenError();const body=parse(z.object({nombre:z.string().min(1).max(200),tipo:z.string().min(1).max(80),fechaEvento:z.coerce.date(),lugar:z.string().max(200).nullable().optional(),programaId:z.number().int().positive().nullable().optional(),campanaId:z.number().int().positive().nullable().optional()}).strict(),request.body);const r=await new PgUnitOfWork(requireDatabase(db)).run(actor,trx=>sql<{evento_id:number}>`INSERT INTO crm.eventos(nombre,tipo_evento_id,fecha_evento,lugar,programa_id,campana_id) VALUES(${body.nombre},crm.fn_concepto_id(13,${body.tipo}),${body.fechaEvento},${body.lugar??null},${body.programaId??null},${body.campanaId??null}) RETURNING evento_id`.execute(trx));return reply.code(201).send({data:{id:r.rows[0]?.evento_id}});});
  app.post('/api/v1/eventos/:id/participantes', async (request) => {if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(!['ADMIN','MARKETING'].includes(actor.rol))throw new ForbiddenError();const {id}=parse(z.object({id:z.coerce.number().int().positive()}),request.params);const body=parse(z.object({contactosIds:z.array(z.number().int().positive()).min(1).max(1000)}).strict(),request.body);await new PgUnitOfWork(requireDatabase(db)).run(actor,async trx=>{for(const contactoId of body.contactosIds)await sql`INSERT INTO crm.evento_participantes(evento_id,contacto_id) VALUES(${id},${contactoId}) ON CONFLICT DO NOTHING`.execute(trx);});return {data:{eventoId:id,participantes:body.contactosIds.length}};});
  app.patch('/api/v1/eventos/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ nombre: z.string().trim().min(1).max(200).optional(), fechaEvento: z.coerce.date().optional(), lugar: z.string().trim().max(200).nullable().optional(), activo: z.boolean().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.eventos SET nombre=COALESCE(${body.nombre ?? null},nombre),fecha_evento=COALESCE(${body.fechaEvento ?? null},fecha_evento),lugar=CASE WHEN ${body.lugar === undefined} THEN lugar ELSE ${body.lugar ?? null} END,activo=COALESCE(${body.activo ?? null},activo) WHERE evento_id=${id} RETURNING evento_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El evento'); });
    return { data: { id } };
  });
  app.get('/api/v1/eventos/:id/participantes', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ contactoId: number; nombreCompleto: string; correo: string | null; celular: string | null; asistio: boolean | null; fechaRegistro: Date }>`SELECT ep.contacto_id AS "contactoId",concat_ws(' ',c.nombres,c.apellidos) AS "nombreCompleto",c.correo,c.celular_whatsapp AS celular,ep.asistio,ep.fecha_registro AS "fechaRegistro" FROM crm.evento_participantes ep JOIN crm.contactos c ON c.contacto_id=ep.contacto_id WHERE ep.evento_id=${id} ORDER BY "nombreCompleto"`.execute(requireDatabase(db));
    return { data: rows.rows };
  });
  app.patch('/api/v1/eventos/:id/participantes/:contactoId', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'MARKETING'].includes(actor.rol)) throw new ForbiddenError();
    const { id, contactoId } = parse(z.object({ id: z.coerce.number().int().positive(), contactoId: z.coerce.number().int().positive() }), request.params); const { asistio } = parse(z.object({ asistio: z.boolean().nullable() }).strict(), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ contactoId: number }>`UPDATE crm.evento_participantes SET asistio=${asistio} WHERE evento_id=${id} AND contacto_id=${contactoId} RETURNING contacto_id AS "contactoId"`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El participante del evento'); });
    return { data: { eventoId: id, contactoId, asistio } };
  });
  app.get('/api/v1/segmentos', async (request) => {if(!auth)throw new ServiceUnavailableError();const actor=await auth.authenticate(bearerToken(request));if(actor.rol==='ASESOR_COMERCIAL')throw new ForbiddenError();const rows=await sql<{segmento_id:number;nombre:string;descripcion:string|null;filtros:unknown;compartido:boolean}>`SELECT segmento_id,nombre,descripcion,filtros,compartido FROM crm.segmentos_guardados WHERE compartido OR creado_por_usuario_id=${actor.usuarioId} ORDER BY nombre`.execute(requireDatabase(db));return {data:rows.rows.map(r=>({id:r.segmento_id,nombre:r.nombre,descripcion:r.descripcion,filtros:r.filtros,compartido:r.compartido}))};});
  const segmentFiltersSchema = z.object({ programaId: z.number().int().positive().optional(), fuenteId: z.number().int().positive().optional(), ciudad: z.string().trim().min(1).max(80).optional(), noContactar: z.boolean().optional(), estadoCierre: z.string().trim().min(1).max(80).optional() }).strict();
  app.post('/api/v1/segmentos', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError();
    const body = parse(z.object({ nombre: z.string().trim().min(3).max(160), descripcion: z.string().trim().max(1000).nullable().optional(), filtros: segmentFiltersSchema.default({}), compartido: z.boolean().default(false) }).strict(), request.body);
    const id = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`INSERT INTO crm.segmentos_guardados(nombre,descripcion,filtros,compartido,creado_por_usuario_id) VALUES(${body.nombre},${body.descripcion ?? null},${JSON.stringify(body.filtros)}::jsonb,${body.compartido},${actor.usuarioId}) RETURNING segmento_id AS id`.execute(trx); return result.rows[0]!.id; });
    return reply.code(201).send({ data: { id } });
  });
  app.patch('/api/v1/segmentos/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError(); const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ nombre: z.string().trim().min(3).max(160).optional(), descripcion: z.string().trim().max(1000).nullable().optional(), filtros: segmentFiltersSchema.optional(), compartido: z.boolean().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.segmentos_guardados SET nombre=COALESCE(${body.nombre ?? null},nombre),descripcion=CASE WHEN ${body.descripcion === undefined} THEN descripcion ELSE ${body.descripcion ?? null} END,filtros=CASE WHEN ${body.filtros === undefined} THEN filtros ELSE ${JSON.stringify(body.filtros ?? {})}::jsonb END,compartido=COALESCE(${body.compartido ?? null},compartido) WHERE segmento_id=${id} AND (creado_por_usuario_id=${actor.usuarioId} OR ${actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR'}) RETURNING segmento_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El segmento o no tiene permiso para modificarlo'); });
    return { data: { id } };
  });
  app.delete('/api/v1/segmentos/:id', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError(); const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`DELETE FROM crm.segmentos_guardados WHERE segmento_id=${id} AND (creado_por_usuario_id=${actor.usuarioId} OR ${actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR'}) RETURNING segmento_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El segmento o no tiene permiso para eliminarlo'); });
    return reply.code(204).send();
  });
  app.get('/api/v1/segmentos/:id/contactos', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError(); const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const segment = await sql<{ filtros: unknown }>`SELECT filtros FROM crm.segmentos_guardados WHERE segmento_id=${id} AND (compartido OR creado_por_usuario_id=${actor.usuarioId} OR ${actor.rol === 'ADMIN' || actor.rol === 'DIRECTOR'})`.execute(requireDatabase(db)); if (!segment.rows[0]) throw new NotFoundError('El segmento'); const filters = parse(segmentFiltersSchema, segment.rows[0].filtros);
    const rows = await sql<{ id: number; nombreCompleto: string; correo: string | null; celular: string | null; ciudad: string | null }>`SELECT DISTINCT c.contacto_id AS id,concat_ws(' ',c.nombres,c.apellidos) AS "nombreCompleto",c.correo,c.celular_whatsapp AS celular,c.ciudad FROM crm.contactos c JOIN crm.oportunidades o ON o.contacto_id=c.contacto_id JOIN crm.conceptos cierre ON cierre.concepto_id=o.estado_cierre_id WHERE (${filters.programaId ?? null}::bigint IS NULL OR o.programa_id=${filters.programaId ?? null}) AND (${filters.fuenteId ?? null}::bigint IS NULL OR o.fuente_id=${filters.fuenteId ?? null}) AND (${filters.ciudad ?? null}::text IS NULL OR c.ciudad=${filters.ciudad ?? null}) AND (${filters.noContactar ?? null}::boolean IS NULL OR c.no_contactar=${filters.noContactar ?? null}) AND (${filters.estadoCierre ?? null}::text IS NULL OR cierre.clave=${filters.estadoCierre ?? null}) ORDER BY "nombreCompleto" LIMIT 1000`.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/postulaciones/:id/documentos', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ tipoDocumento: string; recibido: boolean; verificado: boolean; fechaRecepcion: Date | null; urlArchivo: string | null }>`
      SELECT c.clave AS "tipoDocumento", d.recibido, d.verificado, d.fecha_recepcion AS "fechaRecepcion", d.url_archivo AS "urlArchivo"
      FROM crm.documentos_postulacion d
      JOIN crm.postulaciones p ON p.postulacion_id = d.postulacion_id
      JOIN crm.oportunidades o ON o.oportunidad_id = p.oportunidad_id
      JOIN crm.conceptos c ON c.concepto_id = d.tipo_documento_id
      WHERE d.postulacion_id = ${id}
        AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id = ${actor.usuarioId})
      ORDER BY c.secuencia
    `.execute(requireDatabase(db));
    return { data: rows.rows.map((row) => ({ tipoDocumento: row.tipoDocumento, recibido: row.recibido, verificado: row.verificado, fechaRecepcion: row.fechaRecepcion, urlArchivo: row.urlArchivo })) };
  });

  app.patch('/api/v1/postulaciones/:id/documentos/:tipoDocumento/verificar', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id, tipoDocumento } = parse(z.object({ id: z.coerce.number().int().positive(), tipoDocumento: z.string().trim().min(1).max(80) }), request.params);
    const { verificado } = parse(z.object({ verificado: z.boolean() }).strict(), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ documentoId: number }>`
        UPDATE crm.documentos_postulacion d
        SET verificado = ${verificado}, verificado_por_usuario_id = ${verificado ? actor.usuarioId : null}
        WHERE d.postulacion_id = ${id}
          AND d.tipo_documento_id = crm.fn_concepto_id(11, ${tipoDocumento})
          AND d.recibido
        RETURNING d.documento_id AS "documentoId"
      `.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('El documento recibido de la postulación');
    });
    return { data: { postulacionId: id, tipoDocumento, verificado } };
  });

  app.get('/api/v1/matriculas', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const scoped = actor.rol === 'ASESOR_COMERCIAL';
    const rows = await sql<{ id: number; oportunidadId: number; contacto: string; programa: string; estado: string; fechaMatricula: Date; montoTotal: string; descuento: string; moneda: string }>`
      SELECT m.matricula_id AS id, m.oportunidad_id AS "oportunidadId", concat_ws(' ', c.nombres, c.apellidos) AS contacto,
             p.nombre_programa AS programa, e.clave AS estado, m.fecha_matricula AS "fechaMatricula",
             m.monto_total::text AS "montoTotal", m.descuento::text AS descuento, m.moneda
      FROM crm.matriculas m
      JOIN crm.oportunidades o ON o.oportunidad_id = m.oportunidad_id
      JOIN crm.contactos c ON c.contacto_id = m.contacto_id
      JOIN crm.programas_academicos p ON p.programa_id = o.programa_id
      JOIN crm.conceptos e ON e.concepto_id = m.estado_matricula_id
      WHERE (${!scoped} OR o.responsable_id = ${actor.usuarioId})
      ORDER BY m.fecha_matricula DESC, m.matricula_id DESC
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/matriculas/:id/cuotas', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ id: number; numero: number; concepto: string; monto: string; montoPagado: string; fechaVencimiento: Date; estado: string; fechaPago: Date | null; metodoPago: string | null; referenciaPago: string | null }>`
      SELECT q.cuota_id AS id, q.nro_cuota AS numero, q.concepto_cobro AS concepto, q.monto::text AS monto,
             q.monto_pagado::text AS "montoPagado", q.fecha_vencimiento AS "fechaVencimiento", e.clave AS estado,
             q.fecha_pago AS "fechaPago", q.metodo_pago AS "metodoPago", q.referencia_pago AS "referenciaPago"
      FROM crm.cuotas q
      JOIN crm.matriculas m ON m.matricula_id = q.matricula_id
      JOIN crm.oportunidades o ON o.oportunidad_id = m.oportunidad_id
      JOIN crm.conceptos e ON e.concepto_id = q.estado_cuota_id
      WHERE q.matricula_id = ${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id = ${actor.usuarioId})
      ORDER BY q.nro_cuota
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.post('/api/v1/matriculas/:id/cuotas', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ numero: z.number().int().positive().max(120), concepto: z.string().trim().min(2).max(180), monto: z.coerce.number().positive(), fechaVencimiento: z.coerce.date() }).strict(), request.body);
    const cuotaId = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ cuotaId: number }>`
        INSERT INTO crm.cuotas(matricula_id, nro_cuota, concepto_cobro, monto, fecha_vencimiento)
        SELECT matricula_id, ${body.numero}, ${body.concepto}, ${body.monto}, ${body.fechaVencimiento}
        FROM crm.matriculas WHERE matricula_id = ${id}
        RETURNING cuota_id AS "cuotaId"
      `.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('La matrícula');
      return result.rows[0].cuotaId;
    });
    return reply.code(201).send({ data: { id: cuotaId, matriculaId: id } });
  });

  app.get('/api/v1/reportes/admisiones', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const query = parse(z.object({ desde: z.coerce.date().optional(), hasta: z.coerce.date().optional() }).refine((value) => !value.desde || !value.hasta || value.desde <= value.hasta, { path: ['hasta'], message: 'La fecha final no puede ser anterior a la inicial.' }), request.query);
    const database = requireDatabase(db);
    const scoped = actor.rol === 'ASESOR_COMERCIAL';
    const desde = query.desde ?? new Date(new Date().getFullYear(), new Date().getMonth(), 1);
    const hasta = query.hasta ?? new Date();
    const [summary, programs] = await Promise.all([
      sql<{ prospectos: number; postulaciones: number; matriculas: number }>`
        SELECT
          count(DISTINCT o.oportunidad_id)::int AS prospectos,
          count(DISTINCT p.postulacion_id)::int AS postulaciones,
          count(DISTINCT m.matricula_id)::int AS matriculas
        FROM crm.oportunidades o
        LEFT JOIN crm.postulaciones p ON p.oportunidad_id = o.oportunidad_id AND p.fecha_postulacion >= ${desde} AND p.fecha_postulacion <= ${hasta}
        LEFT JOIN crm.matriculas m ON m.oportunidad_id = o.oportunidad_id AND m.fecha_matricula >= ${desde} AND m.fecha_matricula <= ${hasta}
        WHERE o.fecha_creacion >= ${desde} AND o.fecha_creacion <= ${hasta}
          AND (${!scoped} OR o.responsable_id = ${actor.usuarioId})
      `.execute(database),
      sql<{ programa: string; prospectos: number; postulaciones: number; matriculas: number }>`
        SELECT pgr.nombre_programa AS programa, count(DISTINCT o.oportunidad_id)::int AS prospectos,
               count(DISTINCT po.postulacion_id)::int AS postulaciones, count(DISTINCT m.matricula_id)::int AS matriculas
        FROM crm.oportunidades o
        JOIN crm.programas_academicos pgr ON pgr.programa_id = o.programa_id
        LEFT JOIN crm.postulaciones po ON po.oportunidad_id = o.oportunidad_id AND po.fecha_postulacion >= ${desde} AND po.fecha_postulacion <= ${hasta}
        LEFT JOIN crm.matriculas m ON m.oportunidad_id = o.oportunidad_id AND m.fecha_matricula >= ${desde} AND m.fecha_matricula <= ${hasta}
        WHERE o.fecha_creacion >= ${desde} AND o.fecha_creacion <= ${hasta}
          AND (${!scoped} OR o.responsable_id = ${actor.usuarioId})
        GROUP BY pgr.nombre_programa
        ORDER BY prospectos DESC, programa
      `.execute(database),
    ]);
    const totals = summary.rows[0] ?? { prospectos: 0, postulaciones: 0, matriculas: 0 };
    return { data: { periodo: { desde, hasta }, ...totals, conversionPostulacion: totals.prospectos ? Number(((totals.postulaciones / totals.prospectos) * 100).toFixed(1)) : 0, conversionMatricula: totals.prospectos ? Number(((totals.matriculas / totals.prospectos) * 100).toFixed(1)) : 0, programas: programs.rows.map((row) => ({ ...row, conversionPostulacion: row.prospectos ? Number(((row.postulaciones / row.prospectos) * 100).toFixed(1)) : 0 })) } };
  });

  app.post('/api/v1/usuarios', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol !== 'ADMIN') throw new ForbiddenError();
    const body = parse(z.object({ nombreCompleto: z.string().trim().min(3).max(180), correo: z.string().trim().email().max(254), telefono: z.string().trim().max(40).nullable().optional(), password: z.string().min(10).max(256), rol: z.enum(['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL', 'MARKETING']) }).strict(), request.body);
    const passwordHash = await bcrypt.hash(body.password, 12);
    const id = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`INSERT INTO crm.usuarios(nombre_completo,correo,telefono,password_hash,rol_id) SELECT ${body.nombreCompleto},lower(${body.correo}),${body.telefono ?? null},${passwordHash},crm.fn_concepto_id(99,${body.rol}) WHERE crm.fn_concepto_id(99,${body.rol}) IS NOT NULL RETURNING usuario_id AS id`.execute(trx);
      if (!result.rows[0]) throw new DomainRuleError('ROL_INVALIDO', 'El rol indicado no está disponible.'); return result.rows[0].id;
    });
    return reply.code(201).send({ data: { id } });
  });

  app.patch('/api/v1/usuarios/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol !== 'ADMIN') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ nombreCompleto: z.string().trim().min(3).max(180).optional(), correo: z.string().trim().email().max(254).optional(), telefono: z.string().trim().max(40).nullable().optional(), rol: z.enum(['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL', 'MARKETING']).optional(), activo: z.boolean().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    if (id === actor.usuarioId && body.activo === false) throw new DomainRuleError('AUTO_DESACTIVACION', 'No puede desactivar su propia cuenta.');
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.usuarios SET nombre_completo=COALESCE(${body.nombreCompleto ?? null},nombre_completo),correo=COALESCE(lower(${body.correo ?? null}),correo),telefono=CASE WHEN ${body.telefono === undefined} THEN telefono ELSE ${body.telefono ?? null} END,rol_id=COALESCE(crm.fn_concepto_id(99,${body.rol ?? null}),rol_id),activo=COALESCE(${body.activo ?? null},activo) WHERE usuario_id=${id} RETURNING usuario_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El usuario'); });
    return { data: { id } };
  });

  app.post('/api/v1/usuarios/:id/restablecer-contrasena', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol !== 'ADMIN') throw new ForbiddenError(); const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params); const { password } = parse(z.object({ password: z.string().min(10).max(256) }).strict(), request.body);
    const passwordHash = await bcrypt.hash(password, 12);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.usuarios SET password_hash=${passwordHash} WHERE usuario_id=${id} RETURNING usuario_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El usuario'); });
    return { data: { id, restablecida: true } };
  });

  app.post('/api/v1/catalogos/:codigo/conceptos', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError(); const { codigo } = parse(z.object({ codigo: z.coerce.number().int().min(1).max(999) }), request.params);
    const body = parse(z.object({ clave: z.string().trim().regex(/^[A-Z0-9_]+$/).min(2).max(80), descripcion: z.string().trim().min(2).max(180), color: z.string().trim().regex(/^#[0-9A-Fa-f]{6}$/).nullable().optional(), secuencia: z.number().int().min(1).max(9999).optional() }).strict(), request.body);
    const id = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`INSERT INTO crm.conceptos(codigo,secuencia,clave,descripcion,color) SELECT ${codigo},COALESCE(${body.secuencia ?? null},(SELECT COALESCE(max(secuencia),0)+1 FROM crm.conceptos WHERE codigo=${codigo})),${body.clave},${body.descripcion},${body.color ?? null} WHERE EXISTS(SELECT 1 FROM crm.catalogos WHERE catalogo_id=${codigo} AND editable) RETURNING concepto_id AS id`.execute(trx); if (!result.rows[0]) throw new DomainRuleError('CATALOGO_NO_EDITABLE', 'El catálogo no existe o no admite cambios.'); return result.rows[0].id; });
    return reply.code(201).send({ data: { id, catalogoCodigo: codigo } });
  });

  app.patch('/api/v1/catalogos/:codigo/conceptos/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError(); const { codigo, id } = parse(z.object({ codigo: z.coerce.number().int().min(1).max(999), id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ descripcion: z.string().trim().min(2).max(180).optional(), color: z.string().trim().regex(/^#[0-9A-Fa-f]{6}$/).nullable().optional(), secuencia: z.number().int().min(1).max(9999).optional(), activo: z.boolean().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const result = await sql<{ id: number }>`UPDATE crm.conceptos c SET descripcion=COALESCE(${body.descripcion ?? null},c.descripcion),color=CASE WHEN ${body.color === undefined} THEN c.color ELSE ${body.color ?? null} END,secuencia=COALESCE(${body.secuencia ?? null},c.secuencia),activo=COALESCE(${body.activo ?? null},c.activo) WHERE c.concepto_id=${id} AND c.codigo=${codigo} AND NOT c.es_sistema AND EXISTS(SELECT 1 FROM crm.catalogos WHERE catalogo_id=${codigo} AND editable) RETURNING c.concepto_id AS id`.execute(trx); if (!result.rows[0]) throw new NotFoundError('El concepto editable del catálogo'); });
    return { data: { id, catalogoCodigo: codigo } };
  });

  app.patch('/api/v1/oportunidades/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ prioridad: z.string().trim().min(1).max(80).optional(), programaAlternativoId: z.number().int().positive().nullable().optional(), modalidadInteres: z.string().trim().min(1).max(80).nullable().optional(), consultaInicial: z.string().trim().max(4000).nullable().optional() }).strict().refine((value) => Object.keys(value).length > 0, { message: 'Indique al menos un campo a actualizar.' }), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const result = await sql<{ id: number }>`
        UPDATE crm.oportunidades o
        SET prioridad_id=COALESCE(crm.fn_concepto_id(15,${body.prioridad ?? null}),o.prioridad_id),
            programa_alternativo_id=CASE WHEN ${body.programaAlternativoId === undefined} THEN o.programa_alternativo_id ELSE ${body.programaAlternativoId ?? null} END,
            modalidad_interes_id=CASE WHEN ${body.modalidadInteres === undefined} THEN o.modalidad_interes_id ELSE crm.fn_concepto_id(9,${body.modalidadInteres ?? null}) END,
            consulta_inicial=CASE WHEN ${body.consultaInicial === undefined} THEN o.consulta_inicial ELSE ${body.consultaInicial ?? null} END
        WHERE o.oportunidad_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId})
        RETURNING o.oportunidad_id AS id
      `.execute(trx);
      if (!result.rows[0]) throw new NotFoundError('La oportunidad o no tiene permisos para modificarla');
    });
    return { data: { id } };
  });

  app.get('/api/v1/oportunidades/:id/historial', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ id: number; tipoEvento: string; etapaAnterior: string | null; etapaNueva: string | null; cierreAnterior: string | null; cierreNuevo: string | null; responsableAnterior: string | null; responsableNuevo: string | null; usuario: string | null; fechaEvento: Date }>`
      SELECT h.historial_id AS id,h.tipo_evento AS "tipoEvento",ea.clave AS "etapaAnterior",en.clave AS "etapaNueva",ca.clave AS "cierreAnterior",cn.clave AS "cierreNuevo",ua.nombre_completo AS "responsableAnterior",un.nombre_completo AS "responsableNuevo",u.nombre_completo AS usuario,h.fecha_evento AS "fechaEvento"
      FROM crm.oportunidad_historial h JOIN crm.oportunidades o ON o.oportunidad_id=h.oportunidad_id
      LEFT JOIN crm.conceptos ea ON ea.concepto_id=h.estado_embudo_anterior_id LEFT JOIN crm.conceptos en ON en.concepto_id=h.estado_embudo_nuevo_id
      LEFT JOIN crm.conceptos ca ON ca.concepto_id=h.estado_cierre_anterior_id LEFT JOIN crm.conceptos cn ON cn.concepto_id=h.estado_cierre_nuevo_id
      LEFT JOIN crm.usuarios ua ON ua.usuario_id=h.responsable_anterior_id LEFT JOIN crm.usuarios un ON un.usuario_id=h.responsable_nuevo_id LEFT JOIN crm.usuarios u ON u.usuario_id=h.usuario_id
      WHERE h.oportunidad_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId}) ORDER BY h.fecha_evento DESC,h.historial_id DESC
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/oportunidades/:id/tareas', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const opportunity = await sql<{ found: boolean }>`SELECT EXISTS(SELECT 1 FROM crm.oportunidades WHERE oportunidad_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR responsable_id=${actor.usuarioId})) AS found`.execute(requireDatabase(db));
    if (!opportunity.rows[0]?.found) throw new NotFoundError('La oportunidad o no tiene permisos para consultarla');
    const tasks = await sql<{ id: number; responsableId: number; responsableNombre: string; descripcion: string; fechaProgramada: Date; estado: string; vencida: boolean }>`
      SELECT t.tarea_id AS id,t.responsable_id AS "responsableId",u.nombre_completo AS "responsableNombre",t.descripcion,t.fecha_programada AS "fechaProgramada",c.clave AS estado,(c.clave='PENDIENTE' AND t.fecha_programada<now()) AS vencida
      FROM crm.tareas_seguimiento t JOIN crm.conceptos c ON c.concepto_id=t.estado_tarea_id JOIN crm.usuarios u ON u.usuario_id=t.responsable_id
      WHERE t.oportunidad_id=${id} ORDER BY t.fecha_programada,t.tarea_id
    `.execute(requireDatabase(db));
    return { data: tasks.rows.map((task) => ({ id: task.id, responsable: { id: task.responsableId, nombre: task.responsableNombre }, descripcion: task.descripcion, fechaProgramada: task.fechaProgramada, estado: task.estado, vencida: task.vencida })) };
  });

  app.get('/api/v1/contactos/:id', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const contact = await sql<{ id: number; nombres: string; apellidos: string; celular: string | null; correo: string | null; profesion: string | null; empresa: string | null; ciudad: string | null; noContactar: boolean; notas: string | null }>`
      SELECT c.contacto_id AS id,c.nombres,c.apellidos,c.celular_whatsapp AS celular,c.correo,c.profesion,c.empresa,to_jsonb(c)->>'ciudad' AS ciudad,c.no_contactar AS "noContactar",c.notas
      FROM crm.contactos c WHERE c.contacto_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR EXISTS(SELECT 1 FROM crm.oportunidades o WHERE o.contacto_id=c.contacto_id AND o.responsable_id=${actor.usuarioId}))
    `.execute(requireDatabase(db));
    const row = contact.rows[0]; if (!row) throw new NotFoundError('El contacto o no tiene permisos para consultarlo');
    const opportunities = await sql<{ id: number; programa: string; etapa: string; cierre: string; abierta: boolean; fechaCreacion: Date }>`SELECT o.oportunidad_id AS id,p.nombre_programa AS programa,e.clave AS etapa,ce.clave AS cierre,o.esta_abierta AS abierta,o.fecha_creacion AS "fechaCreacion" FROM crm.oportunidades o JOIN crm.programas_academicos p ON p.programa_id=o.programa_id JOIN crm.conceptos e ON e.concepto_id=o.estado_embudo_id JOIN crm.conceptos ce ON ce.concepto_id=o.estado_cierre_id WHERE o.contacto_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId}) ORDER BY o.fecha_creacion DESC`.execute(requireDatabase(db));
    return { data: { ...row, nombreCompleto: `${row.nombres} ${row.apellidos}`, oportunidades: opportunities.rows } };
  });

  app.get('/api/v1/asesores/carga', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const rows = await sql<{ id: number; nombreCompleto: string; correo: string; oportunidadesAbiertas: number; tareasPendientes: number; tareasVencidas: number }>`
      SELECT u.usuario_id AS id,u.nombre_completo AS "nombreCompleto",u.correo,
             count(DISTINCT o.oportunidad_id) FILTER (WHERE o.esta_abierta)::int AS "oportunidadesAbiertas",
             count(DISTINCT t.tarea_id) FILTER (WHERE estado.clave='PENDIENTE')::int AS "tareasPendientes",
             count(DISTINCT t.tarea_id) FILTER (WHERE estado.clave='PENDIENTE' AND t.fecha_programada<now())::int AS "tareasVencidas"
      FROM crm.usuarios u JOIN crm.conceptos rol ON rol.concepto_id=u.rol_id AND rol.clave='ASESOR_COMERCIAL'
      LEFT JOIN crm.oportunidades o ON o.responsable_id=u.usuario_id
      LEFT JOIN crm.tareas_seguimiento t ON t.responsable_id=u.usuario_id
      LEFT JOIN crm.conceptos estado ON estado.concepto_id=t.estado_tarea_id
      WHERE u.activo GROUP BY u.usuario_id,u.nombre_completo,u.correo ORDER BY "oportunidadesAbiertas","tareasPendientes",u.nombre_completo
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.post('/api/v1/oportunidades/asignar-lote', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const body = parse(z.object({ oportunidadIds: z.array(z.number().int().positive()).min(1).max(500).refine((ids) => new Set(ids).size === ids.length, { message: 'Las oportunidades no deben repetirse.' }), responsableId: z.number().int().positive().nullable() }).strict(), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      if (body.responsableId !== null) {
        const advisor = await sql<{ found: boolean }>`SELECT EXISTS(SELECT 1 FROM crm.usuarios u JOIN crm.conceptos r ON r.concepto_id=u.rol_id WHERE u.usuario_id=${body.responsableId} AND u.activo AND r.clave='ASESOR_COMERCIAL') AS found`.execute(trx);
        if (!advisor.rows[0]?.found) throw new DomainRuleError('RESPONSABLE_INVALIDO', 'El responsable debe ser un asesor comercial activo.');
      }
      const found = await sql<{ total: number }>`SELECT count(*)::int AS total FROM crm.oportunidades WHERE oportunidad_id = ANY(${body.oportunidadIds}) AND esta_abierta`.execute(trx);
      if (found.rows[0]?.total !== body.oportunidadIds.length) throw new DomainRuleError('OPORTUNIDAD_INVALIDA', 'Todas las oportunidades deben existir y estar abiertas.');
      for (const oportunidadId of body.oportunidadIds) {
        await sql`UPDATE crm.oportunidades SET responsable_id=${body.responsableId} WHERE oportunidad_id=${oportunidadId}`.execute(trx);
      }
    });
    return { data: { oportunidades: body.oportunidadIds.length, responsableId: body.responsableId } };
  });

  app.get('/api/v1/cuotas/:id/pagos', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const rows = await sql<{ id: number; monto: string; fechaPago: Date; metodoPago: string | null; referenciaPago: string | null; registradoPor: string | null }>`
      SELECT p.pago_id AS id,p.monto::text AS monto,p.fecha_pago AS "fechaPago",p.metodo_pago AS "metodoPago",p.referencia_pago AS "referenciaPago",u.nombre_completo AS "registradoPor"
      FROM crm.pagos_cuota p JOIN crm.cuotas q ON q.cuota_id=p.cuota_id JOIN crm.matriculas m ON m.matricula_id=q.matricula_id JOIN crm.oportunidades o ON o.oportunidad_id=m.oportunidad_id
      LEFT JOIN crm.usuarios u ON u.usuario_id=p.registrado_por_usuario_id
      WHERE p.cuota_id=${id} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId}) ORDER BY p.fecha_pago DESC,p.pago_id DESC
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.post('/api/v1/cuotas/:id/pagos/registrar', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ monto: z.coerce.number().positive(), fechaPago: z.coerce.date().optional(), metodoPago: z.string().trim().max(80).nullable().optional(), referenciaPago: z.string().trim().max(160).nullable().optional() }).strict(), request.body);
    const paymentId = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const quota = await sql<{ monto: string; montoPagado: string }>`SELECT monto::text AS monto,monto_pagado::text AS "montoPagado" FROM crm.cuotas WHERE cuota_id=${id} FOR UPDATE`.execute(trx);
      const row = quota.rows[0];
      if (!row) throw new NotFoundError('La cuota');
      if (Number(row.montoPagado) + body.monto > Number(row.monto)) throw new DomainRuleError('PAGO_INVALIDO', 'El pago supera el saldo pendiente de la cuota.');
      const payment = await sql<{ id: number }>`INSERT INTO crm.pagos_cuota(cuota_id,monto,fecha_pago,metodo_pago,referencia_pago,registrado_por_usuario_id) VALUES(${id},${body.monto},${body.fechaPago ?? new Date()},${body.metodoPago ?? null},${body.referenciaPago ?? null},${actor.usuarioId}) RETURNING pago_id AS id`.execute(trx);
      await sql`UPDATE crm.cuotas SET monto_pagado=monto_pagado+${body.monto},fecha_pago=${body.fechaPago ?? new Date()},metodo_pago=${body.metodoPago ?? null},referencia_pago=${body.referenciaPago ?? null} WHERE cuota_id=${id}`.execute(trx);
      return payment.rows[0]!.id;
    });
    return reply.code(201).send({ data: { id: paymentId, cuotaId: id } });
  });

  app.post('/api/v1/pagos/:id/anular', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ motivo: z.string().trim().min(5).max(1000) }).strict(), request.body);
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const payment = await sql<{ cuotaId: number; monto: string }>`SELECT cuota_id AS "cuotaId",monto::text AS monto FROM crm.pagos_cuota WHERE pago_id=${id} AND anulado_en IS NULL FOR UPDATE`.execute(trx);
      const row = payment.rows[0]; if (!row) throw new NotFoundError('El pago activo');
      await sql`UPDATE crm.pagos_cuota SET anulado_en=now(),anulado_por_usuario_id=${actor.usuarioId},motivo_anulacion=${body.motivo} WHERE pago_id=${id}`.execute(trx);
      await sql`UPDATE crm.cuotas SET monto_pagado=GREATEST(0,monto_pagado-${Number(row.monto)}) WHERE cuota_id=${row.cuotaId}`.execute(trx);
    });
    return { data: { id, anulado: true } };
  });

  app.post('/api/v1/pagos/:id/comprobante', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const part = await request.file(); if (!part) throw new DomainRuleError('ARCHIVO_REQUERIDO', 'Debe adjuntar un comprobante.');
    const kind = acceptedDocuments[part.mimetype]; if (!kind) throw new DomainRuleError('TIPO_ARCHIVO_INVALIDO', 'Solo se permiten archivos PDF, JPG o PNG.');
    const content = await part.toBuffer(); if (part.file.truncated || !kind.signature(content)) throw new DomainRuleError('ARCHIVO_INVALIDO', 'El comprobante no coincide con su tipo declarado.');
    const directory = resolve(config.DOCUMENT_STORAGE_PATH); await mkdir(directory, { recursive: true });
    const filename = `pago-${id}-${createHash('sha256').update(content).digest('hex')}.${kind.extension}`; const target = join(directory, filename);
    await writeFile(target, content, { flag: 'wx' }).catch(async (error: NodeJS.ErrnoException) => { if (error.code !== 'EEXIST') throw error; });
    const url = `/api/v1/pagos/${id}/comprobante`;
    await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => { const updated = await sql<{ id: number }>`UPDATE crm.pagos_cuota SET comprobante_url=${url} WHERE pago_id=${id} AND anulado_en IS NULL RETURNING pago_id AS id`.execute(trx); if (!updated.rows[0]) throw new NotFoundError('El pago activo'); });
    return reply.code(201).send({ data: { pagoId: id, urlArchivo: url, nombreOriginal: part.filename, tipo: kind.mime, bytes: content.byteLength } });
  });

  app.get('/api/v1/pagos/:id/comprobante', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const payment = await sql<{ found: boolean }>`SELECT EXISTS(SELECT 1 FROM crm.pagos_cuota WHERE pago_id=${id} AND comprobante_url IS NOT NULL) AS found`.execute(requireDatabase(db)); if (!payment.rows[0]?.found) throw new NotFoundError('El comprobante');
    const directory = resolve(config.DOCUMENT_STORAGE_PATH); const entries = await (await import('node:fs/promises')).readdir(directory); const name = entries.find((entry) => entry.startsWith(`pago-${id}-`)); if (!name) throw new NotFoundError('El comprobante');
    const file = await readFile(join(directory, name)); const kind = name.endsWith('.pdf') ? acceptedDocuments['application/pdf'] : name.endsWith('.png') ? acceptedDocuments['image/png'] : acceptedDocuments['image/jpeg']; if (!kind) throw new NotFoundError('El comprobante');
    return reply.header('Content-Disposition', `attachment; filename="comprobante-${id}.${kind.extension}"`).type(kind.mime).send(file);
  });

  app.post('/api/v1/pagos/:id/conciliar', async (request, reply) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const body = parse(z.object({ fecha: z.coerce.date(), referencia: z.string().trim().min(2).max(160), monto: z.coerce.number().positive() }).strict(), request.body);
    const movement = await new PgUnitOfWork(requireDatabase(db)).run(actor, async (trx) => {
      const payment = await sql<{ monto: string }>`SELECT monto::text AS monto FROM crm.pagos_cuota WHERE pago_id=${id} AND anulado_en IS NULL FOR UPDATE`.execute(trx);
      if (!payment.rows[0]) throw new NotFoundError('El pago activo');
      if (Number(payment.rows[0].monto) !== body.monto) throw new DomainRuleError('CONCILIACION_INVALIDA', 'El importe bancario debe coincidir exactamente con el pago.');
      const result = await sql<{ id: number }>`INSERT INTO crm.movimientos_bancarios(fecha,referencia,monto,conciliado_pago_id,creado_por_usuario_id) VALUES(${body.fecha},${body.referencia},${body.monto},${id},${actor.usuarioId}) RETURNING movimiento_id AS id`.execute(trx);
      return result.rows[0]!.id;
    });
    return reply.code(201).send({ data: { id: movement, pagoId: id } });
  });

  app.get('/api/v1/reportes/morosidad', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const rows = await sql<{ matriculaId: number; estudiante: string; programa: string; cuotaId: number; vencimiento: Date; saldo: string; diasMora: number }>`
      SELECT m.matricula_id AS "matriculaId",concat_ws(' ',c.nombres,c.apellidos) estudiante,pa.nombre_programa programa,q.cuota_id AS "cuotaId",q.fecha_vencimiento AS vencimiento,(q.monto-q.monto_pagado)::text AS saldo,GREATEST(0,CURRENT_DATE-q.fecha_vencimiento)::int AS "diasMora"
      FROM crm.cuotas q JOIN crm.matriculas m ON m.matricula_id=q.matricula_id JOIN crm.contactos c ON c.contacto_id=m.contacto_id JOIN crm.programa_ediciones e ON e.edicion_id=m.edicion_id JOIN crm.programas_academicos pa ON pa.programa_id=e.programa_id
      WHERE q.fecha_vencimiento<CURRENT_DATE AND q.monto_pagado<q.monto AND q.estado_cuota_id<>crm.fn_concepto_id(12,'ANULADA') ORDER BY q.fecha_vencimiento
    `.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/reportes/pagos', async (request) => {
    if (!auth) throw new ServiceUnavailableError(); const actor = await auth.authenticate(bearerToken(request)); if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const query = parse(z.object({ desde: z.coerce.date().optional(), hasta: z.coerce.date().optional() }).refine((value) => !value.desde || !value.hasta || value.desde <= value.hasta, { path: ['hasta'], message: 'Rango de fechas inválido.' }), request.query);
    const rows = await sql<{ id: number; estudiante: string; programa: string; monto: string; fechaPago: Date; metodoPago: string | null; referencia: string | null; anulado: boolean }>`SELECT p.pago_id AS id,concat_ws(' ',c.nombres,c.apellidos) estudiante,pa.nombre_programa programa,p.monto::text AS monto,p.fecha_pago AS "fechaPago",p.metodo_pago AS "metodoPago",p.referencia_pago AS referencia,(p.anulado_en IS NOT NULL) AS anulado FROM crm.pagos_cuota p JOIN crm.cuotas q ON q.cuota_id=p.cuota_id JOIN crm.matriculas m ON m.matricula_id=q.matricula_id JOIN crm.contactos c ON c.contacto_id=m.contacto_id JOIN crm.programa_ediciones e ON e.edicion_id=m.edicion_id JOIN crm.programas_academicos pa ON pa.programa_id=e.programa_id WHERE (${query.desde ?? null}::timestamptz IS NULL OR p.fecha_pago>=${query.desde ?? null}) AND (${query.hasta ?? null}::timestamptz IS NULL OR p.fecha_pago<${query.hasta ?? null}+interval '1 day') ORDER BY p.fecha_pago DESC,p.pago_id DESC`.execute(requireDatabase(db));
    return { data: rows.rows };
  });

  app.get('/api/v1/campanas/:id/rendimiento', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const result = await sql<{ id: number; nombre: string; gastoReal: string; presupuesto: string | null; oportunidades: number; abiertas: number; postulaciones: number; matriculas: number }>`
      SELECT ca.campana_id AS id,ca.nombre,ca.gasto_real::text AS "gastoReal",ca.presupuesto::text AS presupuesto,
             count(DISTINCT o.oportunidad_id)::int AS oportunidades,count(DISTINCT o.oportunidad_id) FILTER(WHERE o.esta_abierta)::int AS abiertas,
             count(DISTINCT p.postulacion_id)::int AS postulaciones,count(DISTINCT m.matricula_id)::int AS matriculas
      FROM crm.campanas ca LEFT JOIN crm.oportunidades o ON o.campana_id=ca.campana_id
      LEFT JOIN crm.postulaciones p ON p.oportunidad_id=o.oportunidad_id LEFT JOIN crm.matriculas m ON m.oportunidad_id=o.oportunidad_id
      WHERE ca.campana_id=${id} GROUP BY ca.campana_id,ca.nombre,ca.gasto_real,ca.presupuesto
    `.execute(requireDatabase(db));
    const campaign = result.rows[0]; if (!campaign) throw new NotFoundError('La campaña');
    const gastoReal = Number(campaign.gastoReal);
    return { data: { ...campaign, costoPorLead: campaign.oportunidades ? Number((gastoReal / campaign.oportunidades).toFixed(2)) : null, costoPorMatricula: campaign.matriculas ? Number((gastoReal / campaign.matriculas).toFixed(2)) : null, conversionPostulacion: campaign.oportunidades ? Number(((campaign.postulaciones / campaign.oportunidades) * 100).toFixed(1)) : 0, conversionMatricula: campaign.oportunidades ? Number(((campaign.matriculas / campaign.oportunidades) * 100).toFixed(1)) : 0 } };
  });

  app.get('/api/v1/fuentes/rendimiento', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError();
    const rows = await sql<{ id: number; nombre: string; oportunidades: number; abiertas: number; postulaciones: number; matriculas: number }>`
      SELECT f.fuente_id AS id,f.nombre_fuente AS nombre,count(DISTINCT o.oportunidad_id)::int AS oportunidades,
             count(DISTINCT o.oportunidad_id) FILTER(WHERE o.esta_abierta)::int AS abiertas,count(DISTINCT p.postulacion_id)::int AS postulaciones,count(DISTINCT m.matricula_id)::int AS matriculas
      FROM crm.fuentes_marketing f LEFT JOIN crm.oportunidades o ON o.fuente_id=f.fuente_id LEFT JOIN crm.postulaciones p ON p.oportunidad_id=o.oportunidad_id LEFT JOIN crm.matriculas m ON m.oportunidad_id=o.oportunidad_id
      GROUP BY f.fuente_id,f.nombre_fuente ORDER BY oportunidades DESC,nombre
    `.execute(requireDatabase(db));
    return { data: rows.rows.map((source) => ({ ...source, conversionPostulacion: source.oportunidades ? Number(((source.postulaciones / source.oportunidades) * 100).toFixed(1)) : 0, conversionMatricula: source.oportunidades ? Number(((source.matriculas / source.oportunidades) * 100).toFixed(1)) : 0 })) };
  });

  app.get('/api/v1/eventos/:id/rendimiento', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'ASESOR_COMERCIAL') throw new ForbiddenError();
    const { id } = parse(z.object({ id: z.coerce.number().int().positive() }), request.params);
    const result = await sql<{ id: number; nombre: string; registrados: number; asistieron: number; sinConfirmar: number }>`
      SELECT e.evento_id AS id,e.nombre,count(ep.contacto_id)::int AS registrados,count(ep.contacto_id) FILTER(WHERE ep.asistio)::int AS asistieron,count(ep.contacto_id) FILTER(WHERE ep.asistio IS NULL)::int AS "sinConfirmar"
      FROM crm.eventos e LEFT JOIN crm.evento_participantes ep ON ep.evento_id=e.evento_id WHERE e.evento_id=${id} GROUP BY e.evento_id,e.nombre
    `.execute(requireDatabase(db));
    const event = result.rows[0]; if (!event) throw new NotFoundError('El evento');
    return { data: { ...event, tasaAsistencia: event.registrados ? Number(((event.asistieron / event.registrados) * 100).toFixed(1)) : 0 } };
  });

  app.get('/api/v1/auditoria', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (!['ADMIN', 'DIRECTOR'].includes(actor.rol)) throw new ForbiddenError();
    const query = parse(z.object({ tabla: z.enum(['contactos', 'oportunidades', 'usuarios', 'campanas', 'postulaciones', 'matriculas', 'cuotas', 'pagos_cuota', 'eventos']).optional(), registroId: z.coerce.number().int().positive().optional(), page: z.coerce.number().int().min(1).default(1), pageSize: z.coerce.number().int().min(1).max(100).default(25) }), request.query);
    const [rows, count] = await Promise.all([sql<{ id: number; tabla: string; registroId: number; usuario: string | null; accion: string; datosAnteriores: unknown; datosNuevos: unknown; fechaEvento: Date }>`
      SELECT a.auditoria_id AS id,a.tabla_afectada AS tabla,a.registro_id AS "registroId",u.nombre_completo AS usuario,a.accion,a.datos_anteriores AS "datosAnteriores",a.datos_nuevos AS "datosNuevos",a.fecha_evento AS "fechaEvento"
      FROM crm.trazabilidad_auditoria a LEFT JOIN crm.usuarios u ON u.usuario_id=a.usuario_id
      WHERE (${query.tabla ?? null}::text IS NULL OR a.tabla_afectada=${query.tabla ?? null}) AND (${query.registroId ?? null}::bigint IS NULL OR a.registro_id=${query.registroId ?? null})
      ORDER BY a.fecha_evento DESC,a.auditoria_id DESC LIMIT ${query.pageSize} OFFSET ${(query.page - 1) * query.pageSize}
    `.execute(requireDatabase(db)), sql<{ total: number }>`SELECT count(*)::int AS total FROM crm.trazabilidad_auditoria a WHERE (${query.tabla ?? null}::text IS NULL OR a.tabla_afectada=${query.tabla ?? null}) AND (${query.registroId ?? null}::bigint IS NULL OR a.registro_id=${query.registroId ?? null})`.execute(requireDatabase(db))]);
    return { data: rows.rows, meta: { page: query.page, pageSize: query.pageSize, total: count.rows[0]?.total ?? 0 } };
  });

  app.get('/api/v1/postulaciones/oportunidad/:oportunidadId', async (request) => {
    if (!auth) throw new ServiceUnavailableError();
    const actor = await auth.authenticate(bearerToken(request));
    if (actor.rol === 'MARKETING') throw new ForbiddenError();
    const { oportunidadId } = parse(z.object({ oportunidadId: z.coerce.number().int().positive() }), request.params);
    const result = await sql<{ id: number; oportunidadId: number; edicionId: number }>`
      SELECT p.postulacion_id AS id,p.oportunidad_id AS "oportunidadId",p.edicion_id AS "edicionId"
      FROM crm.postulaciones p
      JOIN crm.oportunidades o ON o.oportunidad_id=p.oportunidad_id
      WHERE p.oportunidad_id=${oportunidadId} AND (${actor.rol !== 'ASESOR_COMERCIAL'} OR o.responsable_id=${actor.usuarioId})
    `.execute(requireDatabase(db));
    const application = result.rows[0];
    if (!application) throw new NotFoundError('La postulación');
    return { data: { ...application, postulacionId: application.id } };
  });

  return app;
}
