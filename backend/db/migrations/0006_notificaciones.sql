CREATE TABLE IF NOT EXISTS crm.notificaciones (
  notificacion_id bigserial PRIMARY KEY,
  usuario_id bigint NOT NULL REFERENCES crm.usuarios(usuario_id),
  tipo text NOT NULL,
  titulo text NOT NULL,
  mensaje text NOT NULL,
  enlace text,
  leida_en timestamptz,
  creada_en timestamptz NOT NULL DEFAULT now(),
  clave_deduplicacion text NOT NULL,
  UNIQUE(usuario_id, clave_deduplicacion)
);
CREATE INDEX IF NOT EXISTS idx_notificaciones_usuario_pendientes ON crm.notificaciones(usuario_id, creada_en DESC) WHERE leida_en IS NULL;
