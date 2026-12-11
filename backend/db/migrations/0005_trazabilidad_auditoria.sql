-- Auditoría de mutaciones relevantes. El actor se propaga desde PgUnitOfWork.
CREATE OR REPLACE FUNCTION crm.fn_auditar_cambios()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  row_data jsonb;
  row_id bigint;
  before_data jsonb;
  after_data jsonb;
  actor_id bigint;
BEGIN
  row_data := CASE WHEN TG_OP = 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END;
  row_id := coalesce(
    nullif(row_data->>'contacto_id', '')::bigint,
    nullif(row_data->>'oportunidad_id', '')::bigint,
    nullif(row_data->>'usuario_id', '')::bigint,
    nullif(row_data->>'campana_id', '')::bigint,
    nullif(row_data->>'matricula_id', '')::bigint,
    nullif(row_data->>'cuota_id', '')::bigint,
    nullif(row_data->>'pago_id', '')::bigint,
    nullif(row_data->>'postulacion_id', '')::bigint,
    nullif(row_data->>'evento_id', '')::bigint
  );
  IF row_id IS NULL THEN
    RAISE EXCEPTION 'No se pudo identificar el registro para auditoría.';
  END IF;
  before_data := CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) - 'password_hash' ELSE NULL END;
  after_data := CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) - 'password_hash' ELSE NULL END;
  actor_id := nullif(current_setting('app.usuario_id', true), '')::bigint;
  INSERT INTO crm.trazabilidad_auditoria(tabla_afectada, registro_id, usuario_id, accion, datos_anteriores, datos_nuevos)
  VALUES (TG_TABLE_NAME, row_id, actor_id, TG_OP, before_data, after_data);
  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_auditar_contactos ON crm.contactos;
CREATE TRIGGER trg_auditar_contactos AFTER INSERT OR UPDATE OR DELETE ON crm.contactos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_oportunidades ON crm.oportunidades;
CREATE TRIGGER trg_auditar_oportunidades AFTER INSERT OR UPDATE OR DELETE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_usuarios ON crm.usuarios;
CREATE TRIGGER trg_auditar_usuarios AFTER INSERT OR UPDATE OR DELETE ON crm.usuarios FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_campanas ON crm.campanas;
CREATE TRIGGER trg_auditar_campanas AFTER INSERT OR UPDATE OR DELETE ON crm.campanas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_postulaciones ON crm.postulaciones;
CREATE TRIGGER trg_auditar_postulaciones AFTER INSERT OR UPDATE OR DELETE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_matriculas ON crm.matriculas;
CREATE TRIGGER trg_auditar_matriculas AFTER INSERT OR UPDATE OR DELETE ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_cuotas ON crm.cuotas;
CREATE TRIGGER trg_auditar_cuotas AFTER INSERT OR UPDATE OR DELETE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_pagos_cuota ON crm.pagos_cuota;
CREATE TRIGGER trg_auditar_pagos_cuota AFTER INSERT OR UPDATE OR DELETE ON crm.pagos_cuota FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
DROP TRIGGER IF EXISTS trg_auditar_eventos ON crm.eventos;
CREATE TRIGGER trg_auditar_eventos AFTER INSERT OR UPDATE OR DELETE ON crm.eventos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();
