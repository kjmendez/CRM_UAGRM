CREATE SCHEMA IF NOT EXISTS crm;

CREATE OR REPLACE FUNCTION crm.fn_normalizar_celular(p_celular text)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
  SELECT CASE
    WHEN length(regexp_replace(coalesce(p_celular, ''), '\D', '', 'g')) = 11
      AND left(regexp_replace(coalesce(p_celular, ''), '\D', '', 'g'), 3) = '591'
    THEN right(regexp_replace(coalesce(p_celular, ''), '\D', '', 'g'), 8)
    ELSE nullif(regexp_replace(coalesce(p_celular, ''), '\D', '', 'g'), '')
  END;
$$;

CREATE TABLE crm.catalogos (
  catalogo_id smallint PRIMARY KEY,
  nombre text NOT NULL UNIQUE,
  editable boolean NOT NULL DEFAULT true
);

CREATE TABLE crm.conceptos (
  concepto_id bigserial PRIMARY KEY,
  codigo smallint NOT NULL REFERENCES crm.catalogos(catalogo_id),
  secuencia smallint NOT NULL,
  clave text NOT NULL,
  descripcion text NOT NULL,
  color text,
  activo boolean NOT NULL DEFAULT true,
  es_sistema boolean NOT NULL DEFAULT false,
  UNIQUE (codigo, secuencia),
  UNIQUE (codigo, clave)
);

INSERT INTO crm.catalogos (catalogo_id, nombre, editable) VALUES
  (3, 'TIPO_PROGRAMA', true),
  (4, 'ESTADO_EMBUDO', false),
  (5, 'ESTADO_CIERRE', false),
  (6, 'MOTIVO_PERDIDA', true),
  (7, 'TIPO_ACTIVIDAD', true),
  (8, 'ESTADO_TAREA', false),
  (9, 'MODALIDAD', true),
  (14, 'TIPO_FUENTE', true),
  (15, 'PRIORIDAD', true),
  (99, 'ROL_USUARIO', false)
ON CONFLICT (catalogo_id) DO NOTHING;

INSERT INTO crm.conceptos (codigo, secuencia, clave, descripcion, color, es_sistema) VALUES
  (3, 1, 'DOCTORADO', 'Doctorado', null, false),
  (3, 2, 'MAESTRIA', 'Maestría', null, false),
  (3, 3, 'DIPLOMADO', 'Diplomado', null, false),
  (3, 4, 'CURSO', 'Curso', null, false),
  (3, 5, 'TALLER', 'Taller', null, false),
  (4, 1, 'NUEVO', 'Nuevo', '#64748B', true),
  (4, 2, 'CONTACTADO', 'Contactado', '#0EA5E9', true),
  (4, 3, 'INFORMACION_ENVIADA', 'Información enviada', '#3B82F6', true),
  (4, 4, 'EN_SEGUIMIENTO', 'En seguimiento', '#8B5CF6', true),
  (4, 5, 'INTERESADO_INSCRIBIRSE', 'Interesado en inscribirse', '#A855F7', true),
  (4, 6, 'DOCUMENTACION_PENDIENTE', 'Documentación pendiente', '#F59E0B', true),
  (4, 7, 'PAGO_PENDIENTE', 'Pago pendiente', '#F97316', true),
  (4, 8, 'MATRICULADO', 'Matriculado', '#22C55E', true),
  (5, 1, 'ACTIVO', 'Activo', null, true),
  (5, 2, 'NO_INTERESADO', 'No interesado', null, true),
  (5, 3, 'NO_RESPONDE', 'No responde', null, true),
  (5, 4, 'POSTERGO', 'Postergó', null, true),
  (5, 5, 'PERDIDO', 'Perdido', null, true),
  (5, 6, 'GANADO', 'Ganado', null, true),
  (6, 1, 'PRECIO', 'Precio', null, false),
  (6, 2, 'HORARIO', 'Horario', null, false),
  (6, 3, 'MODALIDAD', 'Modalidad', null, false),
  (6, 4, 'NO_RESPONDIO', 'No respondió', null, false),
  (6, 5, 'ELIGIO_OTRA_INSTITUCION', 'Eligió otra institución', null, false),
  (6, 6, 'POSTERGO_ESTUDIOS', 'Postergó estudios', null, false),
  (6, 7, 'NO_CUMPLE_REQUISITOS', 'No cumple requisitos', null, false),
  (6, 8, 'OTRO', 'Otro', null, false),
  (7, 1, 'LLAMADA', 'Llamada', null, false),
  (7, 2, 'WHATSAPP', 'WhatsApp', null, false),
  (7, 3, 'CORREO', 'Correo', null, false),
  (7, 4, 'REUNION', 'Reunión', null, false),
  (7, 5, 'NOTA_INTERNA', 'Nota interna', null, false),
  (8, 1, 'PENDIENTE', 'Pendiente', null, true),
  (8, 2, 'COMPLETADA', 'Completada', null, true),
  (8, 3, 'CANCELADA', 'Cancelada', null, true),
  (9, 1, 'PRESENCIAL', 'Presencial', null, false),
  (9, 2, 'VIRTUAL', 'Virtual', null, false),
  (9, 3, 'HIBRIDA', 'Híbrida', null, false),
  (14, 1, 'PAGADO', 'Pagado', null, false),
  (14, 2, 'ORGANICO', 'Orgánico', null, false),
  (14, 3, 'REFERIDO', 'Referido', null, false),
  (14, 4, 'EVENTO', 'Evento', null, false),
  (14, 5, 'BASE_PROPIA', 'Base propia', null, false),
  (14, 6, 'OTRO', 'Otro', null, false),
  (15, 1, 'ALTA', 'Alta', '#EF4444', false),
  (15, 2, 'MEDIA', 'Media', '#F59E0B', true),
  (15, 3, 'BAJA', 'Baja', '#64748B', false),
  (99, 1, 'ADMIN', 'Administrador', null, true),
  (99, 2, 'DIRECTOR', 'Director', null, true),
  (99, 3, 'ASESOR_COMERCIAL', 'Asesor comercial', null, true),
  (99, 4, 'MARKETING', 'Marketing', null, true)
ON CONFLICT (codigo, clave) DO NOTHING;

CREATE OR REPLACE FUNCTION crm.fn_concepto_id(p_codigo integer, p_clave text)
RETURNS bigint
LANGUAGE sql
STABLE
AS $$
  SELECT concepto_id FROM crm.conceptos
  WHERE codigo = p_codigo AND clave = p_clave AND activo;
$$;

CREATE TABLE crm.usuarios (
  usuario_id bigserial PRIMARY KEY,
  nombre_completo text NOT NULL,
  correo text NOT NULL,
  telefono text,
  password_hash text NOT NULL,
  rol_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  activo boolean NOT NULL DEFAULT true,
  ultimo_acceso timestamptz,
  fecha_creacion timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ck_usuario_correo CHECK (correo ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
);

CREATE UNIQUE INDEX uk_usuarios_correo ON crm.usuarios (lower(correo));

CREATE TABLE crm.programas_academicos (
  programa_id bigserial PRIMARY KEY,
  codigo text NOT NULL UNIQUE,
  nombre_programa text NOT NULL UNIQUE,
  tipo_programa_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  modalidad_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  descripcion text,
  activo boolean NOT NULL DEFAULT true,
  fecha_creacion timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE crm.programa_ediciones (
  edicion_id bigserial PRIMARY KEY,
  programa_id bigint NOT NULL REFERENCES crm.programas_academicos(programa_id),
  codigo_edicion text NOT NULL,
  fecha_inicio_inscripcion date,
  fecha_inicio date,
  fecha_fin date,
  cupo_maximo integer CHECK (cupo_maximo IS NULL OR cupo_maximo > 0),
  precio_total numeric(12, 2) CHECK (precio_total IS NULL OR precio_total >= 0),
  moneda char(3) NOT NULL DEFAULT 'BOB',
  nro_cuotas smallint CHECK (nro_cuotas IS NULL OR nro_cuotas > 0),
  activo boolean NOT NULL DEFAULT true,
  UNIQUE (programa_id, codigo_edicion),
  UNIQUE (edicion_id, programa_id)
);

CREATE TABLE crm.fuentes_marketing (
  fuente_id bigserial PRIMARY KEY,
  nombre_fuente text NOT NULL UNIQUE,
  tipo_fuente_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  activo boolean NOT NULL DEFAULT true,
  fecha_creacion timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE crm.campanas (
  campana_id bigserial PRIMARY KEY,
  fuente_id bigint NOT NULL REFERENCES crm.fuentes_marketing(fuente_id),
  nombre text NOT NULL,
  programa_id bigint REFERENCES crm.programas_academicos(programa_id),
  utm_campaign text UNIQUE,
  fecha_inicio date,
  fecha_fin date,
  presupuesto numeric(12, 2) CHECK (presupuesto IS NULL OR presupuesto >= 0),
  gasto_real numeric(12, 2) NOT NULL DEFAULT 0 CHECK (gasto_real >= 0),
  activo boolean NOT NULL DEFAULT true,
  UNIQUE (fuente_id, nombre),
  UNIQUE (campana_id, fuente_id)
);

CREATE TABLE crm.contactos (
  contacto_id bigserial PRIMARY KEY,
  nombres text NOT NULL,
  apellidos text NOT NULL,
  celular_whatsapp text,
  celular_normalizado text GENERATED ALWAYS AS (crm.fn_normalizar_celular(celular_whatsapp)) STORED,
  correo text,
  profesion text,
  empresa text,
  ciudad text,
  no_contactar boolean NOT NULL DEFAULT false,
  fecha_no_contactar timestamptz,
  notas text,
  creado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id),
  fecha_creacion timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ck_contacto_correo CHECK (correo IS NULL OR correo ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
);

CREATE UNIQUE INDEX uk_contactos_celular ON crm.contactos (celular_normalizado)
WHERE celular_normalizado IS NOT NULL;
CREATE UNIQUE INDEX uk_contactos_correo ON crm.contactos (lower(correo))
WHERE correo IS NOT NULL;

CREATE TABLE crm.oportunidades (
  oportunidad_id bigserial PRIMARY KEY,
  contacto_id bigint NOT NULL REFERENCES crm.contactos(contacto_id),
  programa_id bigint NOT NULL REFERENCES crm.programas_academicos(programa_id),
  edicion_id bigint,
  programa_alternativo_id bigint REFERENCES crm.programas_academicos(programa_id),
  modalidad_interes_id bigint REFERENCES crm.conceptos(concepto_id),
  fuente_id bigint NOT NULL REFERENCES crm.fuentes_marketing(fuente_id),
  campana_id bigint,
  utm_source text,
  utm_medium text,
  utm_campaign text,
  utm_content text,
  responsable_id bigint REFERENCES crm.usuarios(usuario_id),
  prioridad_id bigint NOT NULL,
  estado_embudo_id bigint NOT NULL,
  estado_cierre_id bigint NOT NULL,
  motivo_perdida_id bigint REFERENCES crm.conceptos(concepto_id),
  consulta_inicial text,
  esta_abierta boolean NOT NULL DEFAULT true,
  fecha_asignacion timestamptz,
  fecha_primer_contacto timestamptz,
  fecha_ultimo_contacto timestamptz,
  fecha_proximo_seguimiento timestamptz,
  fecha_cierre timestamptz,
  fecha_creacion timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_oportunidad_prioridad_catalogo FOREIGN KEY (prioridad_id) REFERENCES crm.conceptos(concepto_id),
  CONSTRAINT fk_oportunidad_etapa_catalogo FOREIGN KEY (estado_embudo_id) REFERENCES crm.conceptos(concepto_id),
  CONSTRAINT fk_oportunidad_cierre_catalogo FOREIGN KEY (estado_cierre_id) REFERENCES crm.conceptos(concepto_id),
  CONSTRAINT fk_oportunidad_edicion_programa FOREIGN KEY (edicion_id, programa_id)
    REFERENCES crm.programa_ediciones(edicion_id, programa_id),
  CONSTRAINT fk_oportunidad_campana_fuente FOREIGN KEY (campana_id, fuente_id)
    REFERENCES crm.campanas(campana_id, fuente_id)
);

CREATE UNIQUE INDEX uk_oportunidad_abierta ON crm.oportunidades (contacto_id, programa_id)
WHERE esta_abierta;
CREATE INDEX idx_oportunidades_responsable_abiertas
ON crm.oportunidades (responsable_id, fecha_creacion DESC) WHERE esta_abierta;
CREATE INDEX idx_oportunidades_sin_asignar
ON crm.oportunidades (fecha_creacion DESC) WHERE esta_abierta AND responsable_id IS NULL;

CREATE TABLE crm.oportunidad_historial (
  historial_id bigserial PRIMARY KEY,
  oportunidad_id bigint NOT NULL REFERENCES crm.oportunidades(oportunidad_id),
  tipo_evento text NOT NULL CHECK (tipo_evento IN ('CREACION', 'CAMBIO_ETAPA', 'CAMBIO_CIERRE', 'REASIGNACION', 'MULTIPLE')),
  estado_embudo_anterior_id bigint REFERENCES crm.conceptos(concepto_id),
  estado_embudo_nuevo_id bigint REFERENCES crm.conceptos(concepto_id),
  estado_cierre_anterior_id bigint REFERENCES crm.conceptos(concepto_id),
  estado_cierre_nuevo_id bigint REFERENCES crm.conceptos(concepto_id),
  responsable_anterior_id bigint REFERENCES crm.usuarios(usuario_id),
  responsable_nuevo_id bigint REFERENCES crm.usuarios(usuario_id),
  usuario_id bigint REFERENCES crm.usuarios(usuario_id),
  fecha_evento timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE crm.interacciones (
  interaccion_id bigserial PRIMARY KEY,
  oportunidad_id bigint NOT NULL REFERENCES crm.oportunidades(oportunidad_id),
  usuario_id bigint NOT NULL REFERENCES crm.usuarios(usuario_id),
  tipo_actividad_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  direccion text NOT NULL CHECK (direccion IN ('ENTRANTE', 'SALIENTE', 'INTERNA')),
  observaciones text NOT NULL,
  fecha_interaccion timestamptz NOT NULL,
  fecha_registro timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE crm.tareas_seguimiento (
  tarea_id bigserial PRIMARY KEY,
  oportunidad_id bigint NOT NULL REFERENCES crm.oportunidades(oportunidad_id),
  responsable_id bigint NOT NULL REFERENCES crm.usuarios(usuario_id),
  tipo_actividad_id bigint REFERENCES crm.conceptos(concepto_id),
  descripcion text NOT NULL,
  fecha_programada timestamptz NOT NULL,
  estado_tarea_id bigint NOT NULL,
  fecha_completada timestamptz,
  creado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id),
  fecha_creacion timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_tarea_estado_catalogo FOREIGN KEY (estado_tarea_id) REFERENCES crm.conceptos(concepto_id)
);
CREATE INDEX idx_tareas_estado_fecha ON crm.tareas_seguimiento (estado_tarea_id, fecha_programada);

CREATE OR REPLACE FUNCTION crm.trg_oportunidad_reglas()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  cierre_clave text;
  etapa_clave text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.estado_embudo_id := coalesce(NEW.estado_embudo_id, crm.fn_concepto_id(4, 'NUEVO'));
    NEW.estado_cierre_id := coalesce(NEW.estado_cierre_id, crm.fn_concepto_id(5, 'ACTIVO'));
    NEW.prioridad_id := coalesce(NEW.prioridad_id, crm.fn_concepto_id(15, 'MEDIA'));
    IF NEW.responsable_id IS NOT NULL THEN NEW.fecha_asignacion := now(); END IF;
  ELSE
    IF NEW.responsable_id IS DISTINCT FROM OLD.responsable_id AND NEW.responsable_id IS NOT NULL THEN
      NEW.fecha_asignacion := now();
    END IF;
  END IF;

  IF (SELECT codigo FROM crm.conceptos WHERE concepto_id = NEW.estado_embudo_id) IS DISTINCT FROM 4
     OR (SELECT codigo FROM crm.conceptos WHERE concepto_id = NEW.estado_cierre_id) IS DISTINCT FROM 5
     OR (SELECT codigo FROM crm.conceptos WHERE concepto_id = NEW.prioridad_id) IS DISTINCT FROM 15
     OR (NEW.modalidad_interes_id IS NOT NULL
         AND (SELECT codigo FROM crm.conceptos WHERE concepto_id = NEW.modalidad_interes_id) IS DISTINCT FROM 9)
     OR (NEW.motivo_perdida_id IS NOT NULL
         AND (SELECT codigo FROM crm.conceptos WHERE concepto_id = NEW.motivo_perdida_id) IS DISTINCT FROM 6) THEN
    RAISE EXCEPTION 'El concepto no pertenece al catálogo requerido.' USING ERRCODE = '23514';
  END IF;

  SELECT clave INTO cierre_clave FROM crm.conceptos WHERE concepto_id = NEW.estado_cierre_id;
  SELECT clave INTO etapa_clave FROM crm.conceptos WHERE concepto_id = NEW.estado_embudo_id;

  IF cierre_clave IN ('NO_INTERESADO', 'NO_RESPONDE', 'POSTERGO', 'PERDIDO')
     AND NEW.motivo_perdida_id IS NULL THEN
    RAISE EXCEPTION 'Debe indicar el motivo de pérdida para cerrar la oportunidad.'
      USING ERRCODE = '23514';
  END IF;

  IF cierre_clave = 'GANADO' THEN
    NEW.esta_abierta := false;
    NEW.fecha_cierre := coalesce(NEW.fecha_cierre, now());
    NEW.estado_embudo_id := crm.fn_concepto_id(4, 'MATRICULADO');
  ELSIF cierre_clave = 'ACTIVO' THEN
    NEW.esta_abierta := true;
    NEW.fecha_cierre := null;
  ELSE
    NEW.esta_abierta := false;
    NEW.fecha_cierre := coalesce(NEW.fecha_cierre, now());
  END IF;

  IF etapa_clave = 'MATRICULADO' AND cierre_clave <> 'GANADO' THEN
    NEW.estado_cierre_id := crm.fn_concepto_id(5, 'GANADO');
    NEW.esta_abierta := false;
    NEW.fecha_cierre := coalesce(NEW.fecha_cierre, now());
  END IF;

  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_oportunidad_reglas
BEFORE INSERT OR UPDATE ON crm.oportunidades
FOR EACH ROW EXECUTE FUNCTION crm.trg_oportunidad_reglas();

CREATE OR REPLACE FUNCTION crm.trg_oportunidad_historial()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  evento text;
  actor_id bigint;
BEGIN
  IF TG_OP = 'INSERT' THEN
    evento := 'CREACION';
  ELSE
    evento := CASE
      WHEN NEW.estado_embudo_id IS DISTINCT FROM OLD.estado_embudo_id
        AND NEW.estado_cierre_id IS DISTINCT FROM OLD.estado_cierre_id THEN 'MULTIPLE'
      WHEN NEW.estado_embudo_id IS DISTINCT FROM OLD.estado_embudo_id THEN 'CAMBIO_ETAPA'
      WHEN NEW.estado_cierre_id IS DISTINCT FROM OLD.estado_cierre_id THEN 'CAMBIO_CIERRE'
      WHEN NEW.responsable_id IS DISTINCT FROM OLD.responsable_id THEN 'REASIGNACION'
      ELSE NULL
    END;
  END IF;
  IF evento IS NOT NULL THEN
    actor_id := nullif(current_setting('app.usuario_id', true), '')::bigint;
    INSERT INTO crm.oportunidad_historial (
      oportunidad_id, tipo_evento,
      estado_embudo_anterior_id, estado_embudo_nuevo_id,
      estado_cierre_anterior_id, estado_cierre_nuevo_id,
      responsable_anterior_id, responsable_nuevo_id, usuario_id
    ) VALUES (
      NEW.oportunidad_id, evento,
      CASE WHEN TG_OP = 'UPDATE' THEN OLD.estado_embudo_id END, NEW.estado_embudo_id,
      CASE WHEN TG_OP = 'UPDATE' THEN OLD.estado_cierre_id END, NEW.estado_cierre_id,
      CASE WHEN TG_OP = 'UPDATE' THEN OLD.responsable_id END, NEW.responsable_id, actor_id
    );
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_oportunidad_historial
AFTER INSERT OR UPDATE ON crm.oportunidades
FOR EACH ROW EXECUTE FUNCTION crm.trg_oportunidad_historial();

CREATE OR REPLACE FUNCTION crm.trg_interaccion_sync()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  UPDATE crm.oportunidades
  SET fecha_ultimo_contacto = greatest(coalesce(fecha_ultimo_contacto, NEW.fecha_interaccion), NEW.fecha_interaccion),
      fecha_primer_contacto = CASE
        WHEN NEW.direccion = 'SALIENTE' AND NEW.tipo_actividad_id <> crm.fn_concepto_id(7, 'NOTA_INTERNA')
        THEN least(coalesce(fecha_primer_contacto, NEW.fecha_interaccion), NEW.fecha_interaccion)
        ELSE fecha_primer_contacto
      END
  WHERE oportunidad_id = NEW.oportunidad_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_interaccion_sync AFTER INSERT ON crm.interacciones
FOR EACH ROW EXECUTE FUNCTION crm.trg_interaccion_sync();

CREATE OR REPLACE FUNCTION crm.trg_tarea_set_completada()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.estado_tarea_id = crm.fn_concepto_id(8, 'COMPLETADA') AND NEW.fecha_completada IS NULL THEN
    NEW.fecha_completada := now();
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_tarea_set_completada BEFORE INSERT OR UPDATE ON crm.tareas_seguimiento
FOR EACH ROW EXECUTE FUNCTION crm.trg_tarea_set_completada();

CREATE OR REPLACE FUNCTION crm.trg_tarea_sync()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  UPDATE crm.oportunidades o
  SET fecha_proximo_seguimiento = (
    SELECT min(t.fecha_programada)
    FROM crm.tareas_seguimiento t
    WHERE t.oportunidad_id = NEW.oportunidad_id
      AND t.estado_tarea_id = crm.fn_concepto_id(8, 'PENDIENTE')
  )
  WHERE o.oportunidad_id = NEW.oportunidad_id;
  RETURN NEW;
END;
$$;
CREATE TRIGGER trg_tarea_sync AFTER INSERT OR UPDATE ON crm.tareas_seguimiento
FOR EACH ROW EXECUTE FUNCTION crm.trg_tarea_sync();

CREATE OR REPLACE FUNCTION crm.trg_rechazar_mutacion_historial()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'El historial es inmutable.' USING ERRCODE = '23001';
END;
$$;
CREATE TRIGGER trg_historial_inmutable BEFORE UPDATE OR DELETE ON crm.oportunidad_historial
FOR EACH ROW EXECUTE FUNCTION crm.trg_rechazar_mutacion_historial();
CREATE TRIGGER trg_interaccion_inmutable BEFORE UPDATE OR DELETE ON crm.interacciones
FOR EACH ROW EXECUTE FUNCTION crm.trg_rechazar_mutacion_historial();

CREATE VIEW crm.v_oportunidades_detalle AS
SELECT
  o.oportunidad_id,
  o.contacto_id,
  concat_ws(' ', c.nombres, c.apellidos) AS nombre_completo,
  c.celular_whatsapp,
  c.correo,
  o.programa_id,
  p.nombre_programa,
  o.edicion_id,
  ed.codigo_edicion,
  o.programa_alternativo_id,
  pa.nombre_programa AS programa_alternativo_nombre,
  modalidad.clave AS modalidad_interes,
  o.fuente_id,
  f.nombre_fuente,
  o.campana_id,
  ca.nombre AS campana_nombre,
  o.responsable_id,
  u.nombre_completo AS responsable_nombre,
  etapa.clave AS estado_embudo,
  etapa.descripcion AS etapa_descripcion,
  etapa.color AS etapa_color,
  cierre.clave AS estado_cierre,
  o.esta_abierta,
  o.consulta_inicial,
  o.fecha_creacion,
  o.fecha_primer_contacto,
  o.fecha_ultimo_contacto,
  o.fecha_proximo_seguimiento,
  o.fecha_cierre,
  (o.responsable_id IS NULL AND o.esta_abierta) AS sin_asignar,
  (o.fecha_primer_contacto IS NULL AND o.esta_abierta) AS sin_contactar
FROM crm.oportunidades o
JOIN crm.contactos c ON c.contacto_id = o.contacto_id
JOIN crm.programas_academicos p ON p.programa_id = o.programa_id
LEFT JOIN crm.programa_ediciones ed ON ed.edicion_id = o.edicion_id
LEFT JOIN crm.programas_academicos pa ON pa.programa_id = o.programa_alternativo_id
LEFT JOIN crm.conceptos modalidad ON modalidad.concepto_id = o.modalidad_interes_id
JOIN crm.fuentes_marketing f ON f.fuente_id = o.fuente_id
LEFT JOIN crm.campanas ca ON ca.campana_id = o.campana_id
LEFT JOIN crm.usuarios u ON u.usuario_id = o.responsable_id
JOIN crm.conceptos etapa ON etapa.concepto_id = o.estado_embudo_id
JOIN crm.conceptos cierre ON cierre.concepto_id = o.estado_cierre_id;
