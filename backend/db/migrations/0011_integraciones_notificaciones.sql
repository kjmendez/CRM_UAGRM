-- Bandeja transaccional: un worker externo entrega correo/WhatsApp con reintentos.
CREATE TABLE IF NOT EXISTS crm.notificaciones_salida (
  salida_id bigserial PRIMARY KEY,
  canal text NOT NULL CHECK (canal IN ('EMAIL','WHATSAPP','INTERNA')),
  destinatario text NOT NULL,
  asunto text,
  contenido text NOT NULL,
  estado text NOT NULL DEFAULT 'PENDIENTE' CHECK (estado IN ('PENDIENTE','ENVIADA','FALLIDA','CANCELADA')),
  intentos smallint NOT NULL DEFAULT 0,
  proximo_intento_en timestamptz NOT NULL DEFAULT now(),
  ultimo_error text,
  creada_en timestamptz NOT NULL DEFAULT now(), enviada_en timestamptz
);
CREATE INDEX IF NOT EXISTS idx_notificaciones_salida_pendiente ON crm.notificaciones_salida(estado, proximo_intento_en);
CREATE TABLE IF NOT EXISTS crm.preferencias_notificacion (
  usuario_id bigint PRIMARY KEY REFERENCES crm.usuarios(usuario_id),
  email_habilitado boolean NOT NULL DEFAULT true,
  whatsapp_habilitado boolean NOT NULL DEFAULT false,
  interna_habilitada boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS crm.historial_contrasenas (
  historial_id bigserial PRIMARY KEY, usuario_id bigint NOT NULL REFERENCES crm.usuarios(usuario_id), password_hash text NOT NULL, creada_en timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_historial_contrasenas_usuario ON crm.historial_contrasenas(usuario_id, creada_en DESC);
