-- Libro mayor de pagos: una cuota puede recibir varios abonos sin perder trazabilidad.
CREATE TABLE IF NOT EXISTS crm.pagos_cuota (
  pago_id bigserial PRIMARY KEY,
  cuota_id bigint NOT NULL REFERENCES crm.cuotas(cuota_id),
  monto numeric(12,2) NOT NULL CHECK (monto > 0),
  fecha_pago timestamptz NOT NULL DEFAULT now(),
  metodo_pago text,
  referencia_pago text,
  registrado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id),
  fecha_registro timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_pagos_cuota_fecha ON crm.pagos_cuota(cuota_id, fecha_pago DESC);
