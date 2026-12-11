CREATE TABLE IF NOT EXISTS crm.configuracion_sistema (
  clave text PRIMARY KEY,
  valor_publico jsonb,
  secreto_cifrado text,
  actualizado_por_usuario_id bigint REFERENCES crm.usuarios(usuario_id),
  actualizado_en timestamptz NOT NULL DEFAULT now(),
  CHECK (valor_publico IS NOT NULL OR secreto_cifrado IS NOT NULL)
);
