-- Módulos restantes del CRM. Todas las reglas críticas continúan en PostgreSQL.
INSERT INTO crm.catalogos (catalogo_id, nombre, editable) VALUES
  (1, 'DEPARTAMENTO', true), (2, 'GENERO', true), (10, 'ESTADO_POSTULACION', false),
  (11, 'TIPO_DOCUMENTO', true), (12, 'ESTADO_CUOTA', false), (13, 'TIPO_EVENTO', true),
  (16, 'RESULTADO_CONTACTO', true), (17, 'ESTADO_MATRICULA', false)
ON CONFLICT (catalogo_id) DO NOTHING;
INSERT INTO crm.conceptos (codigo, secuencia, clave, descripcion, color, es_sistema) VALUES
  (10,1,'EN_REVISION','En revisión',null,true),(10,2,'OBSERVADA','Observada',null,true),(10,3,'ADMITIDA','Admitida',null,true),(10,4,'RECHAZADA','Rechazada',null,true),
  (11,1,'CI','Carnet de identidad',null,false),(11,2,'DIPLOMA_ACADEMICO','Diploma académico',null,false),(11,3,'TITULO_PROVISION','Título provisional',null,false),(11,4,'CURRICULUM','Currículum',null,false),(11,5,'FOTOGRAFIA','Fotografía',null,false),(11,6,'CERTIFICADO_NACIMIENTO','Certificado de nacimiento',null,false),(11,7,'CARTA_SOLICITUD','Carta de solicitud',null,false),
  (12,1,'PENDIENTE','Pendiente',null,true),(12,2,'PARCIAL','Parcial',null,true),(12,3,'PAGADA','Pagada',null,true),(12,4,'ANULADA','Anulada',null,true),
  (13,1,'CONFERENCIA','Conferencia',null,false),(13,2,'CURSO','Curso',null,false),(13,3,'TALLER','Taller',null,false),(13,4,'WEBINAR','Webinar',null,false),(13,5,'FERIA','Feria',null,false),(13,6,'OTRO','Otro',null,false),
  (16,1,'CONTACTO_EFECTIVO','Contacto efectivo',null,false),(16,2,'NO_CONTESTA','No contesta',null,false),(16,3,'NUMERO_INVALIDO','Número inválido',null,false),(16,4,'PIDE_VOLVER_A_LLAMAR','Pide volver a llamar',null,false),(16,5,'RECHAZA','Rechaza',null,false),
  (17,1,'ACTIVA','Activa',null,true),(17,2,'ANULADA','Anulada',null,true),(17,3,'RETIRADA','Retirada',null,true)
ON CONFLICT (codigo, clave) DO NOTHING;

ALTER TABLE crm.contactos ADD COLUMN IF NOT EXISTS documento_identidad text;
ALTER TABLE crm.contactos ADD COLUMN IF NOT EXISTS genero_id bigint REFERENCES crm.conceptos(concepto_id);
ALTER TABLE crm.contactos ADD COLUMN IF NOT EXISTS ciudad_id bigint REFERENCES crm.conceptos(concepto_id);
ALTER TABLE crm.interacciones ADD COLUMN IF NOT EXISTS resultado_id bigint REFERENCES crm.conceptos(concepto_id);
ALTER TABLE crm.tareas_seguimiento ADD COLUMN IF NOT EXISTS interaccion_id bigint REFERENCES crm.interacciones(interaccion_id);

CREATE TABLE IF NOT EXISTS crm.postulaciones (
  postulacion_id bigserial PRIMARY KEY, oportunidad_id bigint NOT NULL UNIQUE REFERENCES crm.oportunidades(oportunidad_id),
  edicion_id bigint NOT NULL REFERENCES crm.programa_ediciones(edicion_id), estado_postulacion_id bigint NOT NULL DEFAULT crm.fn_concepto_id(10,'EN_REVISION') REFERENCES crm.conceptos(concepto_id),
  fecha_postulacion timestamptz NOT NULL DEFAULT now(), fecha_revision timestamptz, revisado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id), observaciones text
);
CREATE TABLE IF NOT EXISTS crm.documentos_postulacion (
  documento_id bigserial PRIMARY KEY, postulacion_id bigint NOT NULL REFERENCES crm.postulaciones(postulacion_id), tipo_documento_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  recibido boolean NOT NULL DEFAULT false, fecha_recepcion timestamptz, verificado boolean NOT NULL DEFAULT false, verificado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id), url_archivo text,
  UNIQUE(postulacion_id, tipo_documento_id), CHECK (NOT verificado OR recibido)
);
CREATE TABLE IF NOT EXISTS crm.matriculas (
  matricula_id bigserial PRIMARY KEY, oportunidad_id bigint NOT NULL UNIQUE REFERENCES crm.oportunidades(oportunidad_id), contacto_id bigint NOT NULL REFERENCES crm.contactos(contacto_id),
  edicion_id bigint NOT NULL REFERENCES crm.programa_ediciones(edicion_id), postulacion_id bigint UNIQUE REFERENCES crm.postulaciones(postulacion_id), estado_matricula_id bigint NOT NULL DEFAULT crm.fn_concepto_id(17,'ACTIVA') REFERENCES crm.conceptos(concepto_id),
  fecha_matricula timestamptz NOT NULL DEFAULT now(), monto_total numeric(12,2) NOT NULL CHECK(monto_total>=0), descuento numeric(12,2) NOT NULL DEFAULT 0 CHECK(descuento>=0), moneda char(3) NOT NULL DEFAULT 'BOB', registrado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id)
);
CREATE TABLE IF NOT EXISTS crm.cuotas (
  cuota_id bigserial PRIMARY KEY, matricula_id bigint NOT NULL REFERENCES crm.matriculas(matricula_id), nro_cuota smallint NOT NULL, concepto_cobro text NOT NULL, monto numeric(12,2) NOT NULL CHECK(monto>=0),
  fecha_vencimiento date NOT NULL, estado_cuota_id bigint NOT NULL DEFAULT crm.fn_concepto_id(12,'PENDIENTE') REFERENCES crm.conceptos(concepto_id), monto_pagado numeric(12,2) NOT NULL DEFAULT 0 CHECK(monto_pagado>=0 AND monto_pagado<=monto), fecha_pago timestamptz, metodo_pago text, referencia_pago text, UNIQUE(matricula_id,nro_cuota)
);
CREATE TABLE IF NOT EXISTS crm.eventos (
  evento_id bigserial PRIMARY KEY, nombre text NOT NULL, tipo_evento_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id), fecha_evento timestamptz NOT NULL, lugar text, programa_id bigint REFERENCES crm.programas_academicos(programa_id), campana_id bigint REFERENCES crm.campanas(campana_id), activo boolean NOT NULL DEFAULT true, fecha_creacion timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS crm.evento_participantes (evento_id bigint NOT NULL REFERENCES crm.eventos(evento_id), contacto_id bigint NOT NULL REFERENCES crm.contactos(contacto_id), asistio boolean, fecha_registro timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(evento_id,contacto_id));
CREATE TABLE IF NOT EXISTS crm.segmentos_guardados (segmento_id bigserial PRIMARY KEY, nombre text NOT NULL, descripcion text, filtros jsonb NOT NULL DEFAULT '{}'::jsonb, compartido boolean NOT NULL DEFAULT false, creado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id), fecha_creacion timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS crm.trazabilidad_auditoria (auditoria_id bigserial PRIMARY KEY, tabla_afectada text NOT NULL, registro_id bigint NOT NULL, usuario_id bigint REFERENCES crm.usuarios(usuario_id), accion text NOT NULL CHECK(accion IN('INSERT','UPDATE','DELETE')), datos_anteriores jsonb, datos_nuevos jsonb, fecha_evento timestamptz NOT NULL DEFAULT now());

CREATE OR REPLACE FUNCTION crm.trg_matricula_ganada() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE crm.oportunidades SET estado_embudo_id=crm.fn_concepto_id(4,'MATRICULADO'), estado_cierre_id=crm.fn_concepto_id(5,'GANADO') WHERE oportunidad_id=NEW.oportunidad_id; RETURN NEW; END; $$;
DROP TRIGGER IF EXISTS trg_matricula_ganada ON crm.matriculas; CREATE TRIGGER trg_matricula_ganada AFTER INSERT ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.trg_matricula_ganada();
CREATE OR REPLACE FUNCTION crm.trg_cuota_estado() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.estado_cuota_id <> crm.fn_concepto_id(12,'ANULADA') THEN NEW.estado_cuota_id:=CASE WHEN NEW.monto_pagado>=NEW.monto THEN crm.fn_concepto_id(12,'PAGADA') WHEN NEW.monto_pagado>0 THEN crm.fn_concepto_id(12,'PARCIAL') ELSE crm.fn_concepto_id(12,'PENDIENTE') END; IF NEW.monto_pagado>0 AND NEW.fecha_pago IS NULL THEN NEW.fecha_pago:=now(); END IF; END IF; RETURN NEW; END; $$;
DROP TRIGGER IF EXISTS trg_cuota_estado ON crm.cuotas; CREATE TRIGGER trg_cuota_estado BEFORE INSERT OR UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.trg_cuota_estado();
CREATE OR REPLACE VIEW crm.v_remarketing_base AS SELECT o.oportunidad_id,o.contacto_id,o.programa_id,c.nombres,c.apellidos,c.celular_whatsapp,c.correo,c.no_contactar,o.esta_abierta,ce.clave AS estado_cierre FROM crm.oportunidades o JOIN crm.contactos c ON c.contacto_id=o.contacto_id JOIN crm.conceptos ce ON ce.concepto_id=o.estado_cierre_id;
