-- Índices para las consultas más frecuentes de oportunidades y seguimiento.
CREATE INDEX IF NOT EXISTS idx_oportunidades_responsable_abiertas_fecha
  ON crm.oportunidades (responsable_id, fecha_creacion DESC)
  WHERE esta_abierta;

CREATE INDEX IF NOT EXISTS idx_oportunidades_contacto_programa_abiertas
  ON crm.oportunidades (contacto_id, programa_id)
  WHERE esta_abierta;

CREATE INDEX IF NOT EXISTS idx_interacciones_oportunidad_fecha
  ON crm.interacciones (oportunidad_id, fecha_interaccion DESC);

CREATE INDEX IF NOT EXISTS idx_historial_oportunidad_fecha
  ON crm.oportunidad_historial (oportunidad_id, fecha_evento DESC);

CREATE INDEX IF NOT EXISTS idx_tareas_responsable_fecha
  ON crm.tareas_seguimiento (responsable_id, fecha_programada);

CREATE INDEX IF NOT EXISTS idx_contactos_correo_normalizado
  ON crm.contactos (lower(correo))
  WHERE correo IS NOT NULL;
