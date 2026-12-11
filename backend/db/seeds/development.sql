WITH programa AS (
  INSERT INTO crm.programas_academicos (
    codigo, nombre_programa, tipo_programa_id, modalidad_id, descripcion
  ) VALUES (
    'MBA-DEMO', 'MBA Gestion Empresarial (Demo)',
    crm.fn_concepto_id(3, 'MAESTRIA'), crm.fn_concepto_id(9, 'HIBRIDA'),
    'Programa de ejemplo para desarrollo local.'
  )
  ON CONFLICT (codigo) DO UPDATE SET nombre_programa = EXCLUDED.nombre_programa
  RETURNING programa_id
),
fuente AS (
  INSERT INTO crm.fuentes_marketing (nombre_fuente, tipo_fuente_id)
  VALUES ('Meta Ads - Demo', crm.fn_concepto_id(14, 'PAGADO'))
  ON CONFLICT (nombre_fuente) DO UPDATE SET nombre_fuente = EXCLUDED.nombre_fuente
  RETURNING fuente_id
)
INSERT INTO crm.campanas (fuente_id, nombre, programa_id, utm_campaign)
SELECT fuente.fuente_id, 'Campana MBA - Demo', programa.programa_id, 'mba-demo'
FROM fuente CROSS JOIN programa
ON CONFLICT (fuente_id, nombre) DO NOTHING;
