-- Conserva el detalle opcional del cierre definido por el contrato REST.
-- Migración aditiva: las instalaciones con 0001 aplicada pueden ejecutarla sin pérdida de datos.
ALTER TABLE crm.oportunidades
  ADD COLUMN IF NOT EXISTS motivo_detalle text;

ALTER TABLE crm.oportunidades
  ADD CONSTRAINT ck_oportunidad_motivo_detalle_longitud
  CHECK (motivo_detalle IS NULL OR char_length(motivo_detalle) <= 2000);
