-- Refuerzos operativos: evita sesiones/tokens duplicados y permite depurar con seguridad.
CREATE INDEX IF NOT EXISTS idx_sesiones_usuario_activa ON crm.sesiones_usuario(usuario_id, expira_en) WHERE revocada_en IS NULL;
CREATE INDEX IF NOT EXISTS idx_tokens_recuperacion_activo ON crm.tokens_recuperacion_contrasena(usuario_id, expira_en) WHERE usado_en IS NULL;
-- Los tokens son hashes SHA-256; las tareas programadas pueden eliminar los vencidos sin afectar auditoría.
