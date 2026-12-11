-- Reglas académicas configurables y controles de capacidad.
ALTER TABLE crm.programa_ediciones ADD COLUMN IF NOT EXISTS inscripciones_cerradas boolean NOT NULL DEFAULT false;
ALTER TABLE crm.postulaciones ADD COLUMN IF NOT EXISTS autorizado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id);
ALTER TABLE crm.postulaciones ADD COLUMN IF NOT EXISTS fecha_autorizacion timestamptz;
CREATE TABLE IF NOT EXISTS crm.requisitos_programa (
  requisito_id bigserial PRIMARY KEY,
  programa_id bigint NOT NULL REFERENCES crm.programas_academicos(programa_id),
  tipo_documento_id bigint NOT NULL REFERENCES crm.conceptos(concepto_id),
  obligatorio boolean NOT NULL DEFAULT true,
  activo boolean NOT NULL DEFAULT true,
  UNIQUE(programa_id, tipo_documento_id)
);
CREATE TABLE IF NOT EXISTS crm.lista_espera_edicion (
  espera_id bigserial PRIMARY KEY,
  edicion_id bigint NOT NULL REFERENCES crm.programa_ediciones(edicion_id),
  postulacion_id bigint NOT NULL UNIQUE REFERENCES crm.postulaciones(postulacion_id),
  posicion integer NOT NULL,
  estado text NOT NULL DEFAULT 'ACTIVA' CHECK (estado IN ('ACTIVA','INVITADA','CANCELADA')),
  creada_en timestamptz NOT NULL DEFAULT now(),
  UNIQUE(edicion_id, posicion)
);
-- Evidencia financiera y conciliación bancaria; no se elimina un pago, se reversa.
ALTER TABLE crm.pagos_cuota ADD COLUMN IF NOT EXISTS comprobante_url text;
ALTER TABLE crm.pagos_cuota ADD COLUMN IF NOT EXISTS anulado_en timestamptz;
ALTER TABLE crm.pagos_cuota ADD COLUMN IF NOT EXISTS anulado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id);
ALTER TABLE crm.pagos_cuota ADD COLUMN IF NOT EXISTS motivo_anulacion text;
CREATE TABLE IF NOT EXISTS crm.movimientos_bancarios (
  movimiento_id bigserial PRIMARY KEY, fecha date NOT NULL, referencia text NOT NULL, monto numeric(12,2) NOT NULL,
  conciliado_pago_id bigint UNIQUE REFERENCES crm.pagos_cuota(pago_id), creado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id), creada_en timestamptz NOT NULL DEFAULT now()
);
