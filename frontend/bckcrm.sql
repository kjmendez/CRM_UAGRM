--
-- PostgreSQL database dump
--

\restrict VYwCcTZcpGyezqyzeNKkdv9V3x0ww2bxqjfg0CJO0KITWwRhOD1ZiwReXE9CdAS

-- Dumped from database version 18.4
-- Dumped by pg_dump version 18.4

-- Started on 2026-12-11 07:12:57

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 7 (class 2615 OID 18958)
-- Name: crm; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA crm;


ALTER SCHEMA crm OWNER TO postgres;

--
-- TOC entry 2 (class 3079 OID 18008)
-- Name: pg_trgm; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;


--
-- TOC entry 5648 (class 0 OID 0)
-- Dependencies: 2
-- Name: EXTENSION pg_trgm; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pg_trgm IS 'text similarity measurement and index searching based on trigrams';


--
-- TOC entry 332 (class 1255 OID 19005)
-- Name: fn_auditar(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_auditar() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    v_old     jsonb;
    v_new     jsonb;
    v_pk      text   := TG_ARGV[0];
    v_secreto text[] := ARRAY['password_hash'];
    -- columnas denormalizadas que no merecen un registro de auditoría por sí solas
    v_ignorar text[] := ARRAY['fecha_actualizacion','fecha_ultimo_contacto',
                              'fecha_primer_contacto','fecha_proximo_seguimiento','ultimo_acceso'];
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_new := to_jsonb(NEW) - v_secreto;
    ELSIF TG_OP = 'UPDATE' THEN
        v_old := to_jsonb(OLD) - v_secreto;
        v_new := to_jsonb(NEW) - v_secreto;
        IF (v_old - v_ignorar) = (v_new - v_ignorar) THEN
            RETURN NULL;
        END IF;
    ELSE
        v_old := to_jsonb(OLD) - v_secreto;
    END IF;

    INSERT INTO trazabilidad_auditoria
        (tabla_afectada, registro_id, usuario_id, accion, datos_anteriores, datos_nuevos)
    VALUES (
        TG_TABLE_NAME,
        ((CASE WHEN TG_OP = 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END) ->> v_pk)::bigint,
        fn_usuario_actual(), TG_OP, v_old, v_new
    );
    RETURN NULL;
END $$;


ALTER FUNCTION crm.fn_auditar() OWNER TO postgres;

--
-- TOC entry 346 (class 1255 OID 19865)
-- Name: fn_auditar_cambios(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_auditar_cambios() RETURNS trigger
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


ALTER FUNCTION crm.fn_auditar_cambios() OWNER TO postgres;

--
-- TOC entry 310 (class 1255 OID 18997)
-- Name: fn_normalizar_celular(text); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_normalizar_celular(p_celular text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $_$
    SELECT regexp_replace(regexp_replace(p_celular, '\D', '', 'g'), '^591(\d{8})$', '\1')
$_$;


ALTER FUNCTION crm.fn_normalizar_celular(p_celular text) OWNER TO postgres;

--
-- TOC entry 336 (class 1255 OID 18996)
-- Name: fn_usuario_actual(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_usuario_actual() RETURNS bigint
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT NULLIF(current_setting('app.usuario_id', true), '')::bigint
$$;


ALTER FUNCTION crm.fn_usuario_actual() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 235 (class 1259 OID 19156)
-- Name: contactos; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.contactos (
    contacto_id bigint NOT NULL,
    nombres character varying(100) NOT NULL,
    apellidos character varying(100) NOT NULL,
    celular_whatsapp character varying(30) NOT NULL,
    celular_normalizado character varying(30) GENERATED ALWAYS AS (crm.fn_normalizar_celular((celular_whatsapp)::text)) STORED,
    correo character varying(150),
    documento_identidad character varying(30),
    genero_id bigint,
    profesion character varying(100),
    empresa character varying(150),
    ciudad_id bigint,
    no_contactar boolean DEFAULT false NOT NULL,
    fecha_no_contactar timestamp with time zone,
    notas text,
    fecha_primera_consulta timestamp with time zone DEFAULT now() NOT NULL,
    creado_por_usuario_id bigint DEFAULT crm.fn_usuario_actual(),
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    ciudad text,
    CONSTRAINT ck_contactos_celular CHECK (((length((celular_normalizado)::text) >= 7) AND (length((celular_normalizado)::text) <= 15))),
    CONSTRAINT ck_contactos_correo CHECK (((correo IS NULL) OR ((correo)::text ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text)))
);


ALTER TABLE crm.contactos OWNER TO postgres;

--
-- TOC entry 340 (class 1255 OID 19741)
-- Name: fn_buscar_contacto_duplicado(text, text); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_buscar_contacto_duplicado(p_celular text, p_correo text DEFAULT NULL::text) RETURNS SETOF crm.contactos
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT c.* FROM contactos c
    WHERE c.celular_normalizado = fn_normalizar_celular(p_celular)
       OR (p_correo IS NOT NULL AND lower(c.correo) = lower(p_correo))
$$;


ALTER FUNCTION crm.fn_buscar_contacto_duplicado(p_celular text, p_correo text) OWNER TO postgres;

--
-- TOC entry 327 (class 1255 OID 18999)
-- Name: fn_concepto_clave(bigint); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_concepto_clave(p_id bigint) RETURNS text
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT clave::text FROM conceptos WHERE concepto_id = p_id
$$;


ALTER FUNCTION crm.fn_concepto_clave(p_id bigint) OWNER TO postgres;

--
-- TOC entry 326 (class 1255 OID 18998)
-- Name: fn_concepto_id(integer, text); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_concepto_id(p_codigo integer, p_clave text) RETURNS bigint
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT concepto_id FROM conceptos WHERE codigo = p_codigo AND clave = p_clave
$$;


ALTER FUNCTION crm.fn_concepto_id(p_codigo integer, p_clave text) OWNER TO postgres;

--
-- TOC entry 335 (class 1255 OID 18995)
-- Name: fn_hoy(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_hoy() RETURNS date
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT (now() AT TIME ZONE 'America/La_Paz')::date
$$;


ALTER FUNCTION crm.fn_hoy() OWNER TO postgres;

--
-- TOC entry 341 (class 1255 OID 19796)
-- Name: fn_dashboard_kpis(date, date, bigint, bigint, bigint, bigint); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_dashboard_kpis(p_desde date DEFAULT (date_trunc('month'::text, (crm.fn_hoy())::timestamp with time zone))::date, p_hasta date DEFAULT crm.fn_hoy(), p_tipo_programa_id bigint DEFAULT NULL::bigint, p_programa_id bigint DEFAULT NULL::bigint, p_responsable_id bigint DEFAULT NULL::bigint, p_fuente_id bigint DEFAULT NULL::bigint) RETURNS TABLE(interesados_nuevos bigint, interesados_activos bigint, seguimientos_hoy bigint, seguimientos_vencidos bigint, sin_contactar bigint, sin_asignar bigint, matriculas_periodo bigint, tasa_conversion_pct numeric, postulaciones_en_revision bigint, cuotas_por_regularizar bigint, tiempo_prom_primera_respuesta interval)
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    WITH base AS (
        SELECT o.*
        FROM oportunidades o
        JOIN programas_academicos p ON p.programa_id = o.programa_id
        WHERE (p_tipo_programa_id IS NULL OR p.tipo_programa_id = p_tipo_programa_id)
          AND (p_programa_id      IS NULL OR o.programa_id      = p_programa_id)
          AND (p_responsable_id   IS NULL OR o.responsable_id   = p_responsable_id)
          AND (p_fuente_id        IS NULL OR o.fuente_id        = p_fuente_id)
    ),
    rango AS (
        SELECT (p_desde::timestamp AT TIME ZONE 'America/La_Paz')        AS ini,
               ((p_hasta + 1)::timestamp AT TIME ZONE 'America/La_Paz')  AS fin
    ),
    nuevos AS (
        SELECT b.* FROM base b, rango r
        WHERE b.fecha_creacion >= r.ini AND b.fecha_creacion < r.fin
    )
    SELECT
        (SELECT count(*) FROM nuevos),
        (SELECT count(*) FROM base WHERE esta_abierta),
        (SELECT count(DISTINCT t.oportunidad_id) FROM tareas_seguimiento t
           JOIN base b ON b.oportunidad_id = t.oportunidad_id AND b.esta_abierta
          WHERE t.estado_tarea_id = crm.fn_concepto_id(8,'PENDIENTE')
            AND (t.fecha_programada AT TIME ZONE 'America/La_Paz')::date = crm.fn_hoy()),
        (SELECT count(*) FROM base WHERE esta_abierta AND fecha_proximo_seguimiento < now()),
        (SELECT count(*) FROM base WHERE esta_abierta AND fecha_primer_contacto IS NULL),
        (SELECT count(*) FROM base WHERE esta_abierta AND responsable_id IS NULL),
        (SELECT count(*) FROM base b, rango r
          WHERE b.estado_cierre_id = crm.fn_concepto_id(5,'GANADO')
            AND b.fecha_cierre >= r.ini AND b.fecha_cierre < r.fin),
        (SELECT round(100.0 * count(*) FILTER (WHERE estado_cierre_id = crm.fn_concepto_id(5,'GANADO'))
                      / NULLIF(count(*), 0), 2) FROM nuevos),
        (SELECT count(*) FROM postulaciones po JOIN base b ON b.oportunidad_id = po.oportunidad_id
          WHERE po.estado_postulacion_id = crm.fn_concepto_id(10,'EN_REVISION')),
        (SELECT count(*) FROM cuotas cu
           JOIN matriculas m ON m.matricula_id = cu.matricula_id
           JOIN base b ON b.oportunidad_id = m.oportunidad_id
          WHERE cu.estado_cuota_id IN (crm.fn_concepto_id(12,'PENDIENTE'), crm.fn_concepto_id(12,'PARCIAL'))
            AND cu.fecha_vencimiento < crm.fn_hoy()),
        (SELECT avg(fecha_primer_contacto - fecha_creacion) FROM nuevos WHERE fecha_primer_contacto IS NOT NULL)
$$;


ALTER FUNCTION crm.fn_dashboard_kpis(p_desde date, p_hasta date, p_tipo_programa_id bigint, p_programa_id bigint, p_responsable_id bigint, p_fuente_id bigint) OWNER TO postgres;

--
-- TOC entry 342 (class 1255 OID 19797)
-- Name: fn_embudo_conversion(date, date, bigint, bigint, bigint, bigint); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_embudo_conversion(p_desde date DEFAULT (date_trunc('month'::text, (crm.fn_hoy())::timestamp with time zone))::date, p_hasta date DEFAULT crm.fn_hoy(), p_tipo_programa_id bigint DEFAULT NULL::bigint, p_programa_id bigint DEFAULT NULL::bigint, p_responsable_id bigint DEFAULT NULL::bigint, p_fuente_id bigint DEFAULT NULL::bigint) RETURNS TABLE(orden integer, estado_clave text, etapa text, color text, oportunidades bigint, pct_sobre_total numeric, pct_vs_etapa_anterior numeric)
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    WITH base AS (
        SELECT o.oportunidad_id
        FROM oportunidades o
        JOIN programas_academicos p ON p.programa_id = o.programa_id
        WHERE o.fecha_creacion >= (p_desde::timestamp AT TIME ZONE 'America/La_Paz')
          AND o.fecha_creacion <  ((p_hasta + 1)::timestamp AT TIME ZONE 'America/La_Paz')
          AND (p_tipo_programa_id IS NULL OR p.tipo_programa_id = p_tipo_programa_id)
          AND (p_programa_id      IS NULL OR o.programa_id      = p_programa_id)
          AND (p_responsable_id   IS NULL OR o.responsable_id   = p_responsable_id)
          AND (p_fuente_id        IS NULL OR o.fuente_id        = p_fuente_id)
    ),
    max_etapa AS (
        SELECT h.oportunidad_id, max(c.secuencia) AS max_sec
        FROM oportunidad_historial h
        JOIN base b ON b.oportunidad_id = h.oportunidad_id
        JOIN conceptos c ON c.concepto_id = h.estado_embudo_nuevo_id
        GROUP BY h.oportunidad_id
    ),
    conteo AS (
        SELECT e.secuencia, e.clave, e.descripcion, e.color, count(m.oportunidad_id) AS n
        FROM conceptos e
        LEFT JOIN max_etapa m ON m.max_sec >= e.secuencia
        WHERE e.codigo = 4 AND e.activo
        GROUP BY e.secuencia, e.clave, e.descripcion, e.color
    )
    SELECT secuencia::int, clave::text, descripcion::text, color::text, n,
           round(100.0 * n / NULLIF(first_value(n) OVER (ORDER BY secuencia), 0), 2),
           round(100.0 * n / NULLIF(lag(n) OVER (ORDER BY secuencia), 0), 2)
    FROM conteo
    ORDER BY secuencia
$$;


ALTER FUNCTION crm.fn_embudo_conversion(p_desde date, p_hasta date, p_tipo_programa_id bigint, p_programa_id bigint, p_responsable_id bigint, p_fuente_id bigint) OWNER TO postgres;

--
-- TOC entry 345 (class 1255 OID 19800)
-- Name: fn_kpis_responsables(date, date); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_kpis_responsables(p_desde date DEFAULT (date_trunc('month'::text, (crm.fn_hoy())::timestamp with time zone))::date, p_hasta date DEFAULT crm.fn_hoy()) RETURNS TABLE(responsable_id bigint, responsable text, asignados bigint, contactados bigint, en_seguimiento bigint, matriculados bigint, sin_gestion_o_vencidos bigint, tiempo_prom_primera_respuesta interval)
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT u.usuario_id, u.nombre_completo::text,
           count(*),
           count(*) FILTER (WHERE o.fecha_primer_contacto IS NOT NULL),
           count(*) FILTER (WHERE o.esta_abierta),
           count(*) FILTER (WHERE o.estado_cierre_id = crm.fn_concepto_id(5,'GANADO')),
           count(*) FILTER (WHERE o.esta_abierta
                            AND (o.fecha_primer_contacto IS NULL OR o.fecha_proximo_seguimiento < now())),
           avg(o.fecha_primer_contacto - o.fecha_creacion)
    FROM oportunidades o
    JOIN usuarios u ON u.usuario_id = o.responsable_id
    WHERE o.fecha_creacion >= (p_desde::timestamp AT TIME ZONE 'America/La_Paz')
      AND o.fecha_creacion <  ((p_hasta + 1)::timestamp AT TIME ZONE 'America/La_Paz')
    GROUP BY u.usuario_id, u.nombre_completo
    ORDER BY 3 DESC
$$;


ALTER FUNCTION crm.fn_kpis_responsables(p_desde date, p_hasta date) OWNER TO postgres;

--
-- TOC entry 344 (class 1255 OID 19799)
-- Name: fn_origen_interesados(date, date); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_origen_interesados(p_desde date DEFAULT (date_trunc('month'::text, (crm.fn_hoy())::timestamp with time zone))::date, p_hasta date DEFAULT crm.fn_hoy()) RETURNS TABLE(fuente text, campana text, interesados bigint, contactados bigint, matriculados bigint, conversion_pct numeric, gasto_campana numeric, costo_por_lead numeric, costo_por_matricula numeric)
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    SELECT f.nombre_fuente::text,
           COALESCE(c.nombre, '(Sin campaña)')::text,
           count(*),
           count(*) FILTER (WHERE o.fecha_primer_contacto IS NOT NULL),
           count(*) FILTER (WHERE o.estado_cierre_id = crm.fn_concepto_id(5,'GANADO')),
           round(100.0 * count(*) FILTER (WHERE o.estado_cierre_id = crm.fn_concepto_id(5,'GANADO'))
                 / NULLIF(count(*), 0), 2),
           c.gasto_real,
           round(c.gasto_real / NULLIF(count(*), 0), 2),
           round(c.gasto_real / NULLIF(count(*) FILTER (WHERE o.estado_cierre_id = crm.fn_concepto_id(5,'GANADO')), 0), 2)
    FROM oportunidades o
    JOIN fuentes_marketing f ON f.fuente_id = o.fuente_id
    LEFT JOIN campanas c     ON c.campana_id = o.campana_id
    WHERE o.fecha_creacion >= (p_desde::timestamp AT TIME ZONE 'America/La_Paz')
      AND o.fecha_creacion <  ((p_hasta + 1)::timestamp AT TIME ZONE 'America/La_Paz')
    GROUP BY f.nombre_fuente, c.campana_id, c.nombre, c.gasto_real
    ORDER BY 3 DESC
$$;


ALTER FUNCTION crm.fn_origen_interesados(p_desde date, p_hasta date) OWNER TO postgres;

--
-- TOC entry 343 (class 1255 OID 19798)
-- Name: fn_reporte_programas(date, date, bigint, bigint, bigint); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.fn_reporte_programas(p_desde date DEFAULT (date_trunc('month'::text, (crm.fn_hoy())::timestamp with time zone))::date, p_hasta date DEFAULT crm.fn_hoy(), p_tipo_programa_id bigint DEFAULT NULL::bigint, p_programa_id bigint DEFAULT NULL::bigint, p_responsable_id bigint DEFAULT NULL::bigint) RETURNS TABLE(programa_id bigint, programa text, tipo_programa text, interesados bigint, contactados bigint, interesados_efectivos bigint, en_proceso bigint, matriculados bigint, perdidos bigint, conversion_pct numeric)
    LANGUAGE sql STABLE
    SET search_path TO 'crm', 'public'
    AS $$
    WITH base AS (
        SELECT o.*
        FROM oportunidades o
        JOIN programas_academicos p ON p.programa_id = o.programa_id
        WHERE o.fecha_creacion >= (p_desde::timestamp AT TIME ZONE 'America/La_Paz')
          AND o.fecha_creacion <  ((p_hasta + 1)::timestamp AT TIME ZONE 'America/La_Paz')
          AND (p_tipo_programa_id IS NULL OR p.tipo_programa_id = p_tipo_programa_id)
          AND (p_programa_id      IS NULL OR o.programa_id      = p_programa_id)
          AND (p_responsable_id   IS NULL OR o.responsable_id   = p_responsable_id)
    ),
    efectivos AS (
        SELECT DISTINCT h.oportunidad_id
        FROM oportunidad_historial h
        JOIN conceptos c ON c.concepto_id = h.estado_embudo_nuevo_id
        WHERE c.codigo = 4
          AND c.secuencia >= (SELECT secuencia FROM conceptos WHERE codigo = 4 AND clave = 'INTERESADO_INSCRIBIRSE')
    )
    SELECT p.programa_id, p.nombre_programa::text, t.descripcion::text,
           count(*),
           count(*) FILTER (WHERE b.fecha_primer_contacto IS NOT NULL),
           count(*) FILTER (WHERE e.oportunidad_id IS NOT NULL),
           count(*) FILTER (WHERE b.esta_abierta),
           count(*) FILTER (WHERE b.estado_cierre_id = crm.fn_concepto_id(5,'GANADO')),
           count(*) FILTER (WHERE NOT b.esta_abierta AND b.estado_cierre_id <> crm.fn_concepto_id(5,'GANADO')),
           round(100.0 * count(*) FILTER (WHERE b.estado_cierre_id = crm.fn_concepto_id(5,'GANADO'))
                 / NULLIF(count(*), 0), 2)
    FROM base b
    JOIN programas_academicos p ON p.programa_id = b.programa_id
    JOIN conceptos t            ON t.concepto_id = p.tipo_programa_id
    LEFT JOIN efectivos e       ON e.oportunidad_id = b.oportunidad_id
    GROUP BY p.programa_id, p.nombre_programa, t.descripcion
    ORDER BY 4 DESC
$$;


ALTER FUNCTION crm.fn_reporte_programas(p_desde date, p_hasta date, p_tipo_programa_id bigint, p_programa_id bigint, p_responsable_id bigint) OWNER TO postgres;

--
-- TOC entry 331 (class 1255 OID 19004)
-- Name: trg_conceptos_proteger(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_conceptos_proteger() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    IF OLD.es_sistema THEN
        IF TG_OP = 'DELETE' THEN
            RAISE EXCEPTION 'El concepto de sistema % (catálogo %) no puede eliminarse; desactívelo.',
                OLD.clave, OLD.codigo USING ERRCODE = 'restrict_violation';
        END IF;
        IF NEW.clave <> OLD.clave OR NEW.codigo <> OLD.codigo THEN
            RAISE EXCEPTION 'No se puede cambiar clave/catálogo del concepto de sistema %.', OLD.clave
                USING ERRCODE = 'restrict_violation';
        END IF;
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_conceptos_proteger() OWNER TO postgres;

--
-- TOC entry 339 (class 1255 OID 19740)
-- Name: trg_cuotas_reglas(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_cuotas_reglas() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    IF fn_concepto_clave(NEW.estado_cuota_id) <> 'ANULADA' THEN
        NEW.estado_cuota_id := fn_concepto_id(12,
            CASE WHEN NEW.monto_pagado >= NEW.monto AND NEW.monto > 0 THEN 'PAGADA'
                 WHEN NEW.monto_pagado > 0 THEN 'PARCIAL'
                 ELSE 'PENDIENTE' END);
        IF fn_concepto_clave(NEW.estado_cuota_id) = 'PAGADA' THEN
            NEW.fecha_pago := COALESCE(NEW.fecha_pago, fn_hoy());
        END IF;
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_cuotas_reglas() OWNER TO postgres;

--
-- TOC entry 329 (class 1255 OID 19002)
-- Name: trg_default_concepto(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_default_concepto() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    v_par text; v_col text;
BEGIN
    FOREACH v_par IN ARRAY TG_ARGV LOOP
        v_col := split_part(v_par, ':', 1);
        IF (to_jsonb(NEW) ->> v_col) IS NULL THEN
            NEW := jsonb_populate_record(
                NEW,
                jsonb_build_object(v_col, fn_concepto_id(split_part(v_par, ':', 2)::int,
                                                         split_part(v_par, ':', 3)))
            );
        END IF;
    END LOOP;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_default_concepto() OWNER TO postgres;

--
-- TOC entry 324 (class 1255 OID 19003)
-- Name: trg_inmutable(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_inmutable() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    RAISE EXCEPTION 'La tabla % es de solo-inserción (historial inmutable). Registre una nueva entrada correctiva.',
        TG_TABLE_NAME USING ERRCODE = 'restrict_violation';
END $$;


ALTER FUNCTION crm.trg_inmutable() OWNER TO postgres;

--
-- TOC entry 337 (class 1255 OID 19735)
-- Name: trg_interacciones_sync_oportunidad(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_interacciones_sync_oportunidad() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    IF NEW.direccion <> 'INTERNA' THEN
        UPDATE oportunidades SET
            fecha_ultimo_contacto = GREATEST(COALESCE(fecha_ultimo_contacto, NEW.fecha_interaccion), NEW.fecha_interaccion),
            fecha_primer_contacto = CASE
                WHEN NEW.direccion = 'SALIENTE'
                THEN LEAST(COALESCE(fecha_primer_contacto, NEW.fecha_interaccion), NEW.fecha_interaccion)
                ELSE fecha_primer_contacto END
        WHERE oportunidad_id = NEW.oportunidad_id;
    END IF;
    RETURN NULL;
END $$;


ALTER FUNCTION crm.trg_interacciones_sync_oportunidad() OWNER TO postgres;

--
-- TOC entry 312 (class 1255 OID 19739)
-- Name: trg_matriculas_sync_oportunidad(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_matriculas_sync_oportunidad() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    UPDATE oportunidades SET
        estado_embudo_id = fn_concepto_id(4, 'MATRICULADO'),
        estado_cierre_id = fn_concepto_id(5, 'GANADO')
    WHERE oportunidad_id = NEW.oportunidad_id
      AND estado_cierre_id <> fn_concepto_id(5, 'GANADO');
    RETURN NULL;
END $$;


ALTER FUNCTION crm.trg_matriculas_sync_oportunidad() OWNER TO postgres;

--
-- TOC entry 334 (class 1255 OID 19734)
-- Name: trg_oportunidades_historial(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_oportunidades_historial() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    c_etapa boolean; c_cierre boolean; c_resp boolean; v_tipo text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO oportunidad_historial
            (oportunidad_id, tipo_evento, estado_embudo_nuevo_id, estado_cierre_nuevo_id,
             responsable_nuevo_id, motivo_perdida_id, usuario_id)
        VALUES (NEW.oportunidad_id, 'CREACION', NEW.estado_embudo_id, NEW.estado_cierre_id,
                NEW.responsable_id, NEW.motivo_perdida_id, COALESCE(fn_usuario_actual(), NEW.creado_por_usuario_id));
        RETURN NULL;
    END IF;

    c_etapa  := NEW.estado_embudo_id IS DISTINCT FROM OLD.estado_embudo_id;
    c_cierre := NEW.estado_cierre_id IS DISTINCT FROM OLD.estado_cierre_id;
    c_resp   := NEW.responsable_id   IS DISTINCT FROM OLD.responsable_id;

    IF c_etapa OR c_cierre OR c_resp THEN
        v_tipo := CASE
            WHEN (c_etapa::int + c_cierre::int + c_resp::int) > 1 THEN 'MULTIPLE'
            WHEN c_etapa  THEN 'CAMBIO_ETAPA'
            WHEN c_cierre THEN 'CAMBIO_CIERRE'
            ELSE 'REASIGNACION' END;
        INSERT INTO oportunidad_historial
            (oportunidad_id, tipo_evento,
             estado_embudo_anterior_id, estado_embudo_nuevo_id,
             estado_cierre_anterior_id, estado_cierre_nuevo_id,
             responsable_anterior_id, responsable_nuevo_id,
             motivo_perdida_id, comentario, usuario_id)
        VALUES (NEW.oportunidad_id, v_tipo,
                OLD.estado_embudo_id, NEW.estado_embudo_id,
                OLD.estado_cierre_id, NEW.estado_cierre_id,
                OLD.responsable_id, NEW.responsable_id,
                NEW.motivo_perdida_id, NEW.motivo_detalle, fn_usuario_actual());
    END IF;
    RETURN NULL;
END $$;


ALTER FUNCTION crm.trg_oportunidades_historial() OWNER TO postgres;

--
-- TOC entry 333 (class 1255 OID 19733)
-- Name: trg_oportunidades_reglas(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_oportunidades_reglas() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    v_cierre text;
    v_embudo text;
BEGIN
    v_cierre := fn_concepto_clave(NEW.estado_cierre_id);
    v_embudo := fn_concepto_clave(NEW.estado_embudo_id);

    -- Coherencia: GANADO <-> MATRICULADO
    IF v_cierre = 'GANADO' AND v_embudo <> 'MATRICULADO' THEN
        NEW.estado_embudo_id := fn_concepto_id(4, 'MATRICULADO');
        v_embudo := 'MATRICULADO';
    ELSIF v_embudo = 'MATRICULADO' AND v_cierre = 'ACTIVO' THEN
        NEW.estado_cierre_id := fn_concepto_id(5, 'GANADO');
        v_cierre := 'GANADO';
    END IF;

    -- Motivo de pérdida obligatorio al cerrar sin matrícula (requerimiento 4)
    IF v_cierre IN ('NO_INTERESADO','NO_RESPONDE','POSTERGO','PERDIDO')
       AND NEW.motivo_perdida_id IS NULL THEN
        RAISE EXCEPTION 'Debe indicar el motivo de pérdida al cerrar la oportunidad como %', v_cierre
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_cierre IN ('ACTIVO','GANADO') THEN
        NEW.motivo_perdida_id := NULL;
        NEW.motivo_detalle := NULL;
    END IF;

    NEW.esta_abierta := (v_cierre = 'ACTIVO');
    IF NEW.esta_abierta THEN
        NEW.fecha_cierre := NULL;
    ELSE
        NEW.fecha_cierre := COALESCE(NEW.fecha_cierre, now());
    END IF;

    -- Fecha de asignación
    IF TG_OP = 'INSERT' THEN
        IF NEW.responsable_id IS NOT NULL THEN NEW.fecha_asignacion := now(); END IF;
    ELSIF NEW.responsable_id IS DISTINCT FROM OLD.responsable_id THEN
        NEW.fecha_asignacion := CASE WHEN NEW.responsable_id IS NOT NULL THEN now() END;
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_oportunidades_reglas() OWNER TO postgres;

--
-- TOC entry 330 (class 1255 OID 19738)
-- Name: trg_postulaciones_reglas(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_postulaciones_reglas() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    IF fn_concepto_clave(NEW.estado_postulacion_id) <> 'EN_REVISION' THEN
        NEW.fecha_revision := COALESCE(NEW.fecha_revision, now());
        NEW.revisado_por_usuario_id := COALESCE(NEW.revisado_por_usuario_id, fn_usuario_actual());
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_postulaciones_reglas() OWNER TO postgres;

--
-- TOC entry 311 (class 1255 OID 19000)
-- Name: trg_set_updated_at(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    NEW.fecha_actualizacion := now();
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_set_updated_at() OWNER TO postgres;

--
-- TOC entry 325 (class 1255 OID 19736)
-- Name: trg_tareas_reglas(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_tareas_reglas() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
BEGIN
    IF fn_concepto_clave(NEW.estado_tarea_id) = 'COMPLETADA' THEN
        NEW.fecha_completada := COALESCE(NEW.fecha_completada, now());
    ELSE
        NEW.fecha_completada := NULL;
    END IF;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_tareas_reglas() OWNER TO postgres;

--
-- TOC entry 338 (class 1255 OID 19737)
-- Name: trg_tareas_sync_oportunidad(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_tareas_sync_oportunidad() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    v_ids bigint[];
    v_id  bigint;
BEGIN
    v_ids := ARRAY[CASE WHEN TG_OP = 'DELETE' THEN OLD.oportunidad_id ELSE NEW.oportunidad_id END];
    IF TG_OP = 'UPDATE' AND NEW.oportunidad_id <> OLD.oportunidad_id THEN
        v_ids := v_ids || OLD.oportunidad_id;
    END IF;
    FOREACH v_id IN ARRAY v_ids LOOP
        UPDATE oportunidades o SET fecha_proximo_seguimiento = (
            SELECT min(t.fecha_programada) FROM tareas_seguimiento t
            WHERE t.oportunidad_id = v_id
              AND t.estado_tarea_id = fn_concepto_id(8, 'PENDIENTE'))
        WHERE o.oportunidad_id = v_id;
    END LOOP;
    RETURN NULL;
END $$;


ALTER FUNCTION crm.trg_tareas_sync_oportunidad() OWNER TO postgres;

--
-- TOC entry 328 (class 1255 OID 19001)
-- Name: trg_validar_catalogos(); Type: FUNCTION; Schema: crm; Owner: postgres
--

CREATE FUNCTION crm.trg_validar_catalogos() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'crm', 'public'
    AS $$
DECLARE
    v_par text; v_col text; v_cod int; v_val text; v_real int;
BEGIN
    FOREACH v_par IN ARRAY TG_ARGV LOOP
        v_col := split_part(v_par, ':', 1);
        v_cod := split_part(v_par, ':', 2)::int;
        v_val := to_jsonb(NEW) ->> v_col;
        IF v_val IS NOT NULL THEN
            SELECT c.codigo INTO v_real FROM conceptos c WHERE c.concepto_id = v_val::bigint;
            IF v_real IS DISTINCT FROM v_cod THEN
                RAISE EXCEPTION '%.% debe pertenecer al catálogo % (pertenece al %)',
                    TG_TABLE_NAME, v_col, v_cod, v_real USING ERRCODE = 'check_violation';
            END IF;
        END IF;
    END LOOP;
    RETURN NEW;
END $$;


ALTER FUNCTION crm.trg_validar_catalogos() OWNER TO postgres;

--
-- TOC entry 233 (class 1259 OID 19120)
-- Name: campanas; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.campanas (
    campana_id bigint NOT NULL,
    fuente_id bigint NOT NULL,
    nombre character varying(150) NOT NULL,
    programa_id bigint,
    utm_campaign character varying(100),
    fecha_inicio date,
    fecha_fin date,
    presupuesto numeric(12,2) DEFAULT 0 NOT NULL,
    gasto_real numeric(12,2) DEFAULT 0 NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT campanas_gasto_real_check CHECK ((gasto_real >= (0)::numeric)),
    CONSTRAINT campanas_presupuesto_check CHECK ((presupuesto >= (0)::numeric)),
    CONSTRAINT ck_campana_fechas CHECK (((fecha_fin IS NULL) OR (fecha_inicio IS NULL) OR (fecha_fin >= fecha_inicio)))
);


ALTER TABLE crm.campanas OWNER TO postgres;

--
-- TOC entry 232 (class 1259 OID 19119)
-- Name: campanas_campana_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.campanas_campana_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.campanas_campana_id_seq OWNER TO postgres;

--
-- TOC entry 5649 (class 0 OID 0)
-- Dependencies: 232
-- Name: campanas_campana_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.campanas_campana_id_seq OWNED BY crm.campanas.campana_id;


--
-- TOC entry 221 (class 1259 OID 18959)
-- Name: catalogos; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.catalogos (
    codigo integer NOT NULL,
    nombre character varying(80) NOT NULL,
    descripcion character varying(255),
    editable boolean DEFAULT true NOT NULL
);


ALTER TABLE crm.catalogos OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 18971)
-- Name: conceptos; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.conceptos (
    concepto_id bigint NOT NULL,
    codigo integer NOT NULL,
    secuencia integer NOT NULL,
    clave character varying(50) NOT NULL,
    descripcion character varying(150) NOT NULL,
    color character varying(9),
    activo boolean DEFAULT true NOT NULL,
    es_sistema boolean DEFAULT false NOT NULL
);


ALTER TABLE crm.conceptos OWNER TO postgres;

--
-- TOC entry 222 (class 1259 OID 18970)
-- Name: conceptos_concepto_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.conceptos_concepto_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.conceptos_concepto_id_seq OWNER TO postgres;

--
-- TOC entry 5650 (class 0 OID 0)
-- Dependencies: 222
-- Name: conceptos_concepto_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.conceptos_concepto_id_seq OWNED BY crm.conceptos.concepto_id;


--
-- TOC entry 270 (class 1259 OID 19909)
-- Name: configuracion_sistema; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.configuracion_sistema (
    clave text NOT NULL,
    valor_publico jsonb,
    secreto_cifrado text,
    actualizado_por_usuario_id bigint,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT configuracion_sistema_check CHECK (((valor_publico IS NOT NULL) OR (secreto_cifrado IS NOT NULL)))
);


ALTER TABLE crm.configuracion_sistema OWNER TO postgres;

--
-- TOC entry 234 (class 1259 OID 19155)
-- Name: contactos_contacto_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.contactos_contacto_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.contactos_contacto_id_seq OWNER TO postgres;

--
-- TOC entry 5651 (class 0 OID 0)
-- Dependencies: 234
-- Name: contactos_contacto_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.contactos_contacto_id_seq OWNED BY crm.contactos.contacto_id;


--
-- TOC entry 251 (class 1259 OID 19600)
-- Name: cuotas; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.cuotas (
    cuota_id bigint NOT NULL,
    matricula_id bigint NOT NULL,
    nro_cuota smallint NOT NULL,
    concepto_cobro character varying(100) DEFAULT 'Cuota'::character varying NOT NULL,
    monto numeric(12,2) NOT NULL,
    fecha_vencimiento date NOT NULL,
    estado_cuota_id bigint NOT NULL,
    monto_pagado numeric(12,2) DEFAULT 0 NOT NULL,
    fecha_pago date,
    metodo_pago character varying(50),
    referencia_pago character varying(100),
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_cuota_pagado CHECK ((monto_pagado <= monto)),
    CONSTRAINT cuotas_monto_check CHECK ((monto >= (0)::numeric)),
    CONSTRAINT cuotas_monto_pagado_check CHECK ((monto_pagado >= (0)::numeric)),
    CONSTRAINT cuotas_nro_cuota_check CHECK ((nro_cuota >= 0))
);


ALTER TABLE crm.cuotas OWNER TO postgres;

--
-- TOC entry 250 (class 1259 OID 19599)
-- Name: cuotas_cuota_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.cuotas_cuota_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.cuotas_cuota_id_seq OWNER TO postgres;

--
-- TOC entry 5652 (class 0 OID 0)
-- Dependencies: 250
-- Name: cuotas_cuota_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.cuotas_cuota_id_seq OWNED BY crm.cuotas.cuota_id;


--
-- TOC entry 247 (class 1259 OID 19502)
-- Name: documentos_postulacion; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.documentos_postulacion (
    documento_id bigint NOT NULL,
    postulacion_id bigint NOT NULL,
    tipo_documento_id bigint NOT NULL,
    recibido boolean DEFAULT false NOT NULL,
    fecha_recepcion timestamp with time zone,
    verificado boolean DEFAULT false NOT NULL,
    verificado_por_usuario_id bigint,
    url_archivo character varying(500),
    observaciones text,
    CONSTRAINT ck_documento_recibido CHECK (((NOT verificado) OR recibido))
);


ALTER TABLE crm.documentos_postulacion OWNER TO postgres;

--
-- TOC entry 246 (class 1259 OID 19501)
-- Name: documentos_postulacion_documento_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.documentos_postulacion_documento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.documentos_postulacion_documento_id_seq OWNER TO postgres;

--
-- TOC entry 5653 (class 0 OID 0)
-- Dependencies: 246
-- Name: documentos_postulacion_documento_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.documentos_postulacion_documento_id_seq OWNED BY crm.documentos_postulacion.documento_id;


--
-- TOC entry 254 (class 1259 OID 19666)
-- Name: evento_participantes; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.evento_participantes (
    evento_id bigint NOT NULL,
    contacto_id bigint NOT NULL,
    asistio boolean,
    fecha_registro timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.evento_participantes OWNER TO postgres;

--
-- TOC entry 253 (class 1259 OID 19636)
-- Name: eventos; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.eventos (
    evento_id bigint NOT NULL,
    nombre character varying(200) NOT NULL,
    tipo_evento_id bigint NOT NULL,
    fecha_evento timestamp with time zone NOT NULL,
    lugar character varying(200),
    programa_id bigint,
    campana_id bigint,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.eventos OWNER TO postgres;

--
-- TOC entry 252 (class 1259 OID 19635)
-- Name: eventos_evento_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.eventos_evento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.eventos_evento_id_seq OWNER TO postgres;

--
-- TOC entry 5654 (class 0 OID 0)
-- Dependencies: 252
-- Name: eventos_evento_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.eventos_evento_id_seq OWNED BY crm.eventos.evento_id;


--
-- TOC entry 231 (class 1259 OID 19098)
-- Name: fuentes_marketing; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.fuentes_marketing (
    fuente_id bigint NOT NULL,
    nombre_fuente character varying(100) NOT NULL,
    tipo_fuente_id bigint,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.fuentes_marketing OWNER TO postgres;

--
-- TOC entry 230 (class 1259 OID 19097)
-- Name: fuentes_marketing_fuente_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.fuentes_marketing_fuente_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.fuentes_marketing_fuente_id_seq OWNER TO postgres;

--
-- TOC entry 5655 (class 0 OID 0)
-- Dependencies: 230
-- Name: fuentes_marketing_fuente_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.fuentes_marketing_fuente_id_seq OWNED BY crm.fuentes_marketing.fuente_id;


--
-- TOC entry 241 (class 1259 OID 19366)
-- Name: interacciones; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.interacciones (
    interaccion_id bigint NOT NULL,
    oportunidad_id bigint NOT NULL,
    usuario_id bigint NOT NULL,
    tipo_actividad_id bigint NOT NULL,
    direccion character varying(10) DEFAULT 'SALIENTE'::character varying NOT NULL,
    resultado_id bigint,
    observaciones text NOT NULL,
    fecha_interaccion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_registro timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT interacciones_direccion_check CHECK (((direccion)::text = ANY ((ARRAY['ENTRANTE'::character varying, 'SALIENTE'::character varying, 'INTERNA'::character varying])::text[])))
);


ALTER TABLE crm.interacciones OWNER TO postgres;

--
-- TOC entry 240 (class 1259 OID 19365)
-- Name: interacciones_interaccion_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.interacciones_interaccion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.interacciones_interaccion_id_seq OWNER TO postgres;

--
-- TOC entry 5656 (class 0 OID 0)
-- Dependencies: 240
-- Name: interacciones_interaccion_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.interacciones_interaccion_id_seq OWNED BY crm.interacciones.interaccion_id;


--
-- TOC entry 276 (class 1259 OID 19999)
-- Name: lista_espera_edicion; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.lista_espera_edicion (
    espera_id bigint NOT NULL,
    edicion_id bigint NOT NULL,
    postulacion_id bigint NOT NULL,
    posicion integer NOT NULL,
    estado text DEFAULT 'ACTIVA'::text NOT NULL,
    creada_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT lista_espera_edicion_estado_check CHECK ((estado = ANY (ARRAY['ACTIVA'::text, 'INVITADA'::text, 'CANCELADA'::text])))
);


ALTER TABLE crm.lista_espera_edicion OWNER TO postgres;

--
-- TOC entry 275 (class 1259 OID 19998)
-- Name: lista_espera_edicion_espera_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.lista_espera_edicion_espera_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.lista_espera_edicion_espera_id_seq OWNER TO postgres;

--
-- TOC entry 5657 (class 0 OID 0)
-- Dependencies: 275
-- Name: lista_espera_edicion_espera_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.lista_espera_edicion_espera_id_seq OWNED BY crm.lista_espera_edicion.espera_id;


--
-- TOC entry 249 (class 1259 OID 19536)
-- Name: matriculas; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.matriculas (
    matricula_id bigint NOT NULL,
    oportunidad_id bigint NOT NULL,
    contacto_id bigint NOT NULL,
    edicion_id bigint NOT NULL,
    postulacion_id bigint,
    estado_matricula_id bigint NOT NULL,
    fecha_matricula date DEFAULT crm.fn_hoy() NOT NULL,
    monto_total numeric(12,2) NOT NULL,
    descuento numeric(12,2) DEFAULT 0 NOT NULL,
    moneda character(3) DEFAULT 'BOB'::bpchar NOT NULL,
    observaciones text,
    registrado_por_usuario_id bigint DEFAULT crm.fn_usuario_actual(),
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_matricula_descuento CHECK ((descuento <= monto_total)),
    CONSTRAINT matriculas_descuento_check CHECK ((descuento >= (0)::numeric)),
    CONSTRAINT matriculas_monto_total_check CHECK ((monto_total >= (0)::numeric))
);


ALTER TABLE crm.matriculas OWNER TO postgres;

--
-- TOC entry 248 (class 1259 OID 19535)
-- Name: matriculas_matricula_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.matriculas_matricula_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.matriculas_matricula_id_seq OWNER TO postgres;

--
-- TOC entry 5658 (class 0 OID 0)
-- Dependencies: 248
-- Name: matriculas_matricula_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.matriculas_matricula_id_seq OWNED BY crm.matriculas.matricula_id;


--
-- TOC entry 278 (class 1259 OID 20036)
-- Name: movimientos_bancarios; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.movimientos_bancarios (
    movimiento_id bigint NOT NULL,
    fecha date NOT NULL,
    referencia text NOT NULL,
    monto numeric(12,2) NOT NULL,
    conciliado_pago_id bigint,
    creado_por_usuario_id bigint,
    creada_en timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.movimientos_bancarios OWNER TO postgres;

--
-- TOC entry 277 (class 1259 OID 20035)
-- Name: movimientos_bancarios_movimiento_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.movimientos_bancarios_movimiento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.movimientos_bancarios_movimiento_id_seq OWNER TO postgres;

--
-- TOC entry 5659 (class 0 OID 0)
-- Dependencies: 277
-- Name: movimientos_bancarios_movimiento_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.movimientos_bancarios_movimiento_id_seq OWNED BY crm.movimientos_bancarios.movimiento_id;


--
-- TOC entry 269 (class 1259 OID 19885)
-- Name: notificaciones; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.notificaciones (
    notificacion_id bigint NOT NULL,
    usuario_id bigint NOT NULL,
    tipo text NOT NULL,
    titulo text NOT NULL,
    mensaje text NOT NULL,
    enlace text,
    leida_en timestamp with time zone,
    creada_en timestamp with time zone DEFAULT now() NOT NULL,
    clave_deduplicacion text NOT NULL
);


ALTER TABLE crm.notificaciones OWNER TO postgres;

--
-- TOC entry 268 (class 1259 OID 19884)
-- Name: notificaciones_notificacion_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.notificaciones_notificacion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.notificaciones_notificacion_id_seq OWNER TO postgres;

--
-- TOC entry 5660 (class 0 OID 0)
-- Dependencies: 268
-- Name: notificaciones_notificacion_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.notificaciones_notificacion_id_seq OWNED BY crm.notificaciones.notificacion_id;


--
-- TOC entry 239 (class 1259 OID 19304)
-- Name: oportunidad_historial; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.oportunidad_historial (
    historial_id bigint NOT NULL,
    oportunidad_id bigint NOT NULL,
    tipo_evento character varying(20) NOT NULL,
    estado_embudo_anterior_id bigint,
    estado_embudo_nuevo_id bigint,
    estado_cierre_anterior_id bigint,
    estado_cierre_nuevo_id bigint,
    responsable_anterior_id bigint,
    responsable_nuevo_id bigint,
    motivo_perdida_id bigint,
    comentario text,
    usuario_id bigint,
    fecha_evento timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT oportunidad_historial_tipo_evento_check CHECK (((tipo_evento)::text = ANY ((ARRAY['CREACION'::character varying, 'CAMBIO_ETAPA'::character varying, 'CAMBIO_CIERRE'::character varying, 'REASIGNACION'::character varying, 'MULTIPLE'::character varying])::text[])))
);


ALTER TABLE crm.oportunidad_historial OWNER TO postgres;

--
-- TOC entry 238 (class 1259 OID 19303)
-- Name: oportunidad_historial_historial_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.oportunidad_historial_historial_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.oportunidad_historial_historial_id_seq OWNER TO postgres;

--
-- TOC entry 5661 (class 0 OID 0)
-- Dependencies: 238
-- Name: oportunidad_historial_historial_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.oportunidad_historial_historial_id_seq OWNED BY crm.oportunidad_historial.historial_id;


--
-- TOC entry 237 (class 1259 OID 19199)
-- Name: oportunidades; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.oportunidades (
    oportunidad_id bigint NOT NULL,
    contacto_id bigint NOT NULL,
    programa_id bigint NOT NULL,
    edicion_id bigint,
    programa_alternativo_id bigint,
    modalidad_interes_id bigint,
    fuente_id bigint NOT NULL,
    campana_id bigint,
    utm_source character varying(100),
    utm_medium character varying(100),
    utm_campaign character varying(100),
    utm_content character varying(100),
    referido_por_contacto_id bigint,
    consulta_inicial text,
    responsable_id bigint,
    prioridad_id bigint,
    estado_embudo_id bigint NOT NULL,
    estado_cierre_id bigint NOT NULL,
    motivo_perdida_id bigint,
    motivo_detalle text,
    esta_abierta boolean DEFAULT true NOT NULL,
    fecha_asignacion timestamp with time zone,
    fecha_primer_contacto timestamp with time zone,
    fecha_ultimo_contacto timestamp with time zone,
    fecha_proximo_seguimiento timestamp with time zone,
    fecha_cierre timestamp with time zone,
    creado_por_usuario_id bigint DEFAULT crm.fn_usuario_actual(),
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_oportunidad_alternativo CHECK (((programa_alternativo_id IS NULL) OR (programa_alternativo_id <> programa_id))),
    CONSTRAINT ck_oportunidad_cierre CHECK (((esta_abierta AND (fecha_cierre IS NULL)) OR ((NOT esta_abierta) AND (fecha_cierre IS NOT NULL))))
);


ALTER TABLE crm.oportunidades OWNER TO postgres;

--
-- TOC entry 236 (class 1259 OID 19198)
-- Name: oportunidades_oportunidad_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.oportunidades_oportunidad_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.oportunidades_oportunidad_id_seq OWNER TO postgres;

--
-- TOC entry 5662 (class 0 OID 0)
-- Dependencies: 236
-- Name: oportunidades_oportunidad_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.oportunidades_oportunidad_id_seq OWNED BY crm.oportunidades.oportunidad_id;


--
-- TOC entry 267 (class 1259 OID 19838)
-- Name: pagos_cuota; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.pagos_cuota (
    pago_id bigint NOT NULL,
    cuota_id bigint NOT NULL,
    monto numeric(12,2) NOT NULL,
    fecha_pago timestamp with time zone DEFAULT now() NOT NULL,
    metodo_pago text,
    referencia_pago text,
    registrado_por_usuario_id bigint,
    fecha_registro timestamp with time zone DEFAULT now() NOT NULL,
    comprobante_url text,
    anulado_en timestamp with time zone,
    anulado_por_usuario_id bigint,
    motivo_anulacion text,
    CONSTRAINT pagos_cuota_monto_check CHECK ((monto > (0)::numeric))
);


ALTER TABLE crm.pagos_cuota OWNER TO postgres;

--
-- TOC entry 266 (class 1259 OID 19837)
-- Name: pagos_cuota_pago_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.pagos_cuota_pago_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.pagos_cuota_pago_id_seq OWNER TO postgres;

--
-- TOC entry 5663 (class 0 OID 0)
-- Dependencies: 266
-- Name: pagos_cuota_pago_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.pagos_cuota_pago_id_seq OWNED BY crm.pagos_cuota.pago_id;


--
-- TOC entry 245 (class 1259 OID 19461)
-- Name: postulaciones; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.postulaciones (
    postulacion_id bigint NOT NULL,
    oportunidad_id bigint NOT NULL,
    edicion_id bigint NOT NULL,
    estado_postulacion_id bigint NOT NULL,
    fecha_postulacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_revision timestamp with time zone,
    revisado_por_usuario_id bigint,
    observaciones text,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    autorizado_por_usuario_id bigint,
    fecha_autorizacion timestamp with time zone
);


ALTER TABLE crm.postulaciones OWNER TO postgres;

--
-- TOC entry 244 (class 1259 OID 19460)
-- Name: postulaciones_postulacion_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.postulaciones_postulacion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.postulaciones_postulacion_id_seq OWNER TO postgres;

--
-- TOC entry 5664 (class 0 OID 0)
-- Dependencies: 244
-- Name: postulaciones_postulacion_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.postulaciones_postulacion_id_seq OWNED BY crm.postulaciones.postulacion_id;


--
-- TOC entry 229 (class 1259 OID 19067)
-- Name: programa_ediciones; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.programa_ediciones (
    edicion_id bigint NOT NULL,
    programa_id bigint NOT NULL,
    codigo_edicion character varying(30) NOT NULL,
    fecha_inicio_inscripcion date,
    fecha_inicio date,
    fecha_fin date,
    cupo_maximo integer,
    precio_total numeric(12,2),
    moneda character(3) DEFAULT 'BOB'::bpchar NOT NULL,
    nro_cuotas smallint,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL,
    inscripciones_cerradas boolean DEFAULT false NOT NULL,
    CONSTRAINT ck_edicion_fechas CHECK (((fecha_fin IS NULL) OR (fecha_inicio IS NULL) OR (fecha_fin >= fecha_inicio))),
    CONSTRAINT programa_ediciones_cupo_maximo_check CHECK (((cupo_maximo IS NULL) OR (cupo_maximo > 0))),
    CONSTRAINT programa_ediciones_nro_cuotas_check CHECK (((nro_cuotas IS NULL) OR (nro_cuotas > 0))),
    CONSTRAINT programa_ediciones_precio_total_check CHECK (((precio_total IS NULL) OR (precio_total >= (0)::numeric)))
);


ALTER TABLE crm.programa_ediciones OWNER TO postgres;

--
-- TOC entry 228 (class 1259 OID 19066)
-- Name: programa_ediciones_edicion_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.programa_ediciones_edicion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.programa_ediciones_edicion_id_seq OWNER TO postgres;

--
-- TOC entry 5665 (class 0 OID 0)
-- Dependencies: 228
-- Name: programa_ediciones_edicion_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.programa_ediciones_edicion_id_seq OWNED BY crm.programa_ediciones.edicion_id;


--
-- TOC entry 227 (class 1259 OID 19033)
-- Name: programas_academicos; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.programas_academicos (
    programa_id bigint NOT NULL,
    codigo character varying(30),
    nombre_programa character varying(150) NOT NULL,
    tipo_programa_id bigint NOT NULL,
    modalidad_id bigint NOT NULL,
    descripcion text,
    activo boolean DEFAULT true NOT NULL,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.programas_academicos OWNER TO postgres;

--
-- TOC entry 226 (class 1259 OID 19032)
-- Name: programas_academicos_programa_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.programas_academicos_programa_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.programas_academicos_programa_id_seq OWNER TO postgres;

--
-- TOC entry 5666 (class 0 OID 0)
-- Dependencies: 226
-- Name: programas_academicos_programa_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.programas_academicos_programa_id_seq OWNED BY crm.programas_academicos.programa_id;


--
-- TOC entry 274 (class 1259 OID 19973)
-- Name: requisitos_programa; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.requisitos_programa (
    requisito_id bigint NOT NULL,
    programa_id bigint NOT NULL,
    tipo_documento_id bigint NOT NULL,
    obligatorio boolean DEFAULT true NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


ALTER TABLE crm.requisitos_programa OWNER TO postgres;

--
-- TOC entry 273 (class 1259 OID 19972)
-- Name: requisitos_programa_requisito_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.requisitos_programa_requisito_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.requisitos_programa_requisito_id_seq OWNER TO postgres;

--
-- TOC entry 5667 (class 0 OID 0)
-- Dependencies: 273
-- Name: requisitos_programa_requisito_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.requisitos_programa_requisito_id_seq OWNED BY crm.requisitos_programa.requisito_id;


--
-- TOC entry 256 (class 1259 OID 19687)
-- Name: segmentos_guardados; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.segmentos_guardados (
    segmento_id bigint NOT NULL,
    nombre character varying(150) NOT NULL,
    descripcion text,
    filtros jsonb DEFAULT '{}'::jsonb NOT NULL,
    compartido boolean DEFAULT false NOT NULL,
    creado_por_usuario_id bigint DEFAULT crm.fn_usuario_actual(),
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.segmentos_guardados OWNER TO postgres;

--
-- TOC entry 255 (class 1259 OID 19686)
-- Name: segmentos_guardados_segmento_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.segmentos_guardados_segmento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.segmentos_guardados_segmento_id_seq OWNER TO postgres;

--
-- TOC entry 5668 (class 0 OID 0)
-- Dependencies: 255
-- Name: segmentos_guardados_segmento_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.segmentos_guardados_segmento_id_seq OWNED BY crm.segmentos_guardados.segmento_id;


--
-- TOC entry 271 (class 1259 OID 19925)
-- Name: sesiones_usuario; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.sesiones_usuario (
    sesion_id uuid NOT NULL,
    usuario_id bigint NOT NULL,
    refresh_token_hash text NOT NULL,
    expira_en timestamp with time zone NOT NULL,
    revocada_en timestamp with time zone,
    creada_en timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.sesiones_usuario OWNER TO postgres;

--
-- TOC entry 243 (class 1259 OID 19409)
-- Name: tareas_seguimiento; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.tareas_seguimiento (
    tarea_id bigint NOT NULL,
    oportunidad_id bigint NOT NULL,
    responsable_id bigint NOT NULL,
    tipo_actividad_id bigint,
    descripcion text,
    fecha_programada timestamp with time zone NOT NULL,
    estado_tarea_id bigint NOT NULL,
    fecha_completada timestamp with time zone,
    interaccion_id bigint,
    creado_por_usuario_id bigint DEFAULT crm.fn_usuario_actual(),
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.tareas_seguimiento OWNER TO postgres;

--
-- TOC entry 242 (class 1259 OID 19408)
-- Name: tareas_seguimiento_tarea_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.tareas_seguimiento_tarea_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.tareas_seguimiento_tarea_id_seq OWNER TO postgres;

--
-- TOC entry 5669 (class 0 OID 0)
-- Dependencies: 242
-- Name: tareas_seguimiento_tarea_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.tareas_seguimiento_tarea_id_seq OWNED BY crm.tareas_seguimiento.tarea_id;


--
-- TOC entry 272 (class 1259 OID 19945)
-- Name: tokens_recuperacion_contrasena; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.tokens_recuperacion_contrasena (
    token_id uuid NOT NULL,
    usuario_id bigint NOT NULL,
    token_hash text NOT NULL,
    expira_en timestamp with time zone NOT NULL,
    usado_en timestamp with time zone,
    creada_en timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.tokens_recuperacion_contrasena OWNER TO postgres;

--
-- TOC entry 258 (class 1259 OID 19710)
-- Name: trazabilidad_auditoria; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.trazabilidad_auditoria (
    auditoria_id bigint NOT NULL,
    tabla_afectada character varying(60) NOT NULL,
    registro_id bigint NOT NULL,
    usuario_id bigint,
    accion character varying(10) NOT NULL,
    datos_anteriores jsonb,
    datos_nuevos jsonb,
    fecha_evento timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT trazabilidad_auditoria_accion_check CHECK (((accion)::text = ANY ((ARRAY['INSERT'::character varying, 'UPDATE'::character varying, 'DELETE'::character varying])::text[])))
);


ALTER TABLE crm.trazabilidad_auditoria OWNER TO postgres;

--
-- TOC entry 257 (class 1259 OID 19709)
-- Name: trazabilidad_auditoria_auditoria_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.trazabilidad_auditoria_auditoria_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.trazabilidad_auditoria_auditoria_id_seq OWNER TO postgres;

--
-- TOC entry 5670 (class 0 OID 0)
-- Dependencies: 257
-- Name: trazabilidad_auditoria_auditoria_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.trazabilidad_auditoria_auditoria_id_seq OWNED BY crm.trazabilidad_auditoria.auditoria_id;


--
-- TOC entry 225 (class 1259 OID 19007)
-- Name: usuarios; Type: TABLE; Schema: crm; Owner: postgres
--

CREATE TABLE crm.usuarios (
    usuario_id bigint NOT NULL,
    nombre_completo character varying(150) NOT NULL,
    correo character varying(150) NOT NULL,
    telefono character varying(30),
    password_hash character varying(255) NOT NULL,
    rol_id bigint NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    ultimo_acceso timestamp with time zone,
    fecha_creacion timestamp with time zone DEFAULT now() NOT NULL,
    fecha_actualizacion timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE crm.usuarios OWNER TO postgres;

--
-- TOC entry 224 (class 1259 OID 19006)
-- Name: usuarios_usuario_id_seq; Type: SEQUENCE; Schema: crm; Owner: postgres
--

CREATE SEQUENCE crm.usuarios_usuario_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE crm.usuarios_usuario_id_seq OWNER TO postgres;

--
-- TOC entry 5671 (class 0 OID 0)
-- Dependencies: 224
-- Name: usuarios_usuario_id_seq; Type: SEQUENCE OWNED BY; Schema: crm; Owner: postgres
--

ALTER SEQUENCE crm.usuarios_usuario_id_seq OWNED BY crm.usuarios.usuario_id;


--
-- TOC entry 259 (class 1259 OID 19771)
-- Name: v_oportunidades_detalle; Type: VIEW; Schema: crm; Owner: postgres
--

CREATE VIEW crm.v_oportunidades_detalle AS
 SELECT o.oportunidad_id,
    o.contacto_id,
    c.nombres,
    c.apellidos,
    (((c.nombres)::text || ' '::text) || (c.apellidos)::text) AS nombre_completo,
    c.celular_whatsapp,
    c.correo,
    c.profesion,
    c.empresa,
    ciu.descripcion AS ciudad,
    o.programa_id,
    p.nombre_programa,
    p.tipo_programa_id,
    tp.descripcion AS tipo_programa,
    o.edicion_id,
    ed.codigo_edicion,
    mi.descripcion AS modalidad_interes,
    pa.nombre_programa AS programa_alternativo,
    o.fuente_id,
    f.nombre_fuente,
    o.campana_id,
    ca.nombre AS campana,
    o.responsable_id,
    u.nombre_completo AS responsable,
    pr.clave AS prioridad,
    eb.clave AS estado_embudo,
    eb.descripcion AS estado_embudo_desc,
    eb.secuencia AS estado_embudo_orden,
    eb.color AS estado_embudo_color,
    ec.clave AS estado_cierre,
    ec.descripcion AS estado_cierre_desc,
    mp.descripcion AS motivo_perdida,
    o.esta_abierta,
    o.fecha_creacion,
    o.fecha_asignacion,
    o.fecha_primer_contacto,
    o.fecha_ultimo_contacto,
    o.fecha_proximo_seguimiento,
    o.fecha_cierre,
    (o.fecha_primer_contacto - o.fecha_creacion) AS tiempo_primera_respuesta,
    (o.esta_abierta AND (o.responsable_id IS NULL)) AS sin_asignar,
    (o.esta_abierta AND (o.fecha_primer_contacto IS NULL)) AS sin_contactar,
    (o.esta_abierta AND (o.fecha_proximo_seguimiento < now())) AS seguimiento_vencido,
    (o.esta_abierta AND (EXISTS ( SELECT 1
           FROM crm.tareas_seguimiento t
          WHERE ((t.oportunidad_id = o.oportunidad_id) AND (t.estado_tarea_id = crm.fn_concepto_id(8, 'PENDIENTE'::text)) AND (((t.fecha_programada AT TIME ZONE 'America/La_Paz'::text))::date = crm.fn_hoy()))))) AS seguimiento_hoy
   FROM ((((((((((((((crm.oportunidades o
     JOIN crm.contactos c ON ((c.contacto_id = o.contacto_id)))
     JOIN crm.programas_academicos p ON ((p.programa_id = o.programa_id)))
     JOIN crm.conceptos tp ON ((tp.concepto_id = p.tipo_programa_id)))
     JOIN crm.fuentes_marketing f ON ((f.fuente_id = o.fuente_id)))
     JOIN crm.conceptos eb ON ((eb.concepto_id = o.estado_embudo_id)))
     JOIN crm.conceptos ec ON ((ec.concepto_id = o.estado_cierre_id)))
     LEFT JOIN crm.conceptos ciu ON ((ciu.concepto_id = c.ciudad_id)))
     LEFT JOIN crm.programa_ediciones ed ON ((ed.edicion_id = o.edicion_id)))
     LEFT JOIN crm.conceptos mi ON ((mi.concepto_id = o.modalidad_interes_id)))
     LEFT JOIN crm.programas_academicos pa ON ((pa.programa_id = o.programa_alternativo_id)))
     LEFT JOIN crm.campanas ca ON ((ca.campana_id = o.campana_id)))
     LEFT JOIN crm.usuarios u ON ((u.usuario_id = o.responsable_id)))
     LEFT JOIN crm.conceptos pr ON ((pr.concepto_id = o.prioridad_id)))
     LEFT JOIN crm.conceptos mp ON ((mp.concepto_id = o.motivo_perdida_id)));


ALTER VIEW crm.v_oportunidades_detalle OWNER TO postgres;

--
-- TOC entry 260 (class 1259 OID 19776)
-- Name: v_atencion_inmediata; Type: VIEW; Schema: crm; Owner: postgres
--

CREATE VIEW crm.v_atencion_inmediata AS
 SELECT count(*) FILTER (WHERE sin_asignar) AS consultas_sin_asignar,
    count(*) FILTER (WHERE sin_contactar) AS sin_contactar,
    count(*) FILTER (WHERE seguimiento_vencido) AS seguimientos_vencidos,
    count(*) FILTER (WHERE seguimiento_hoy) AS seguimientos_hoy,
    count(*) FILTER (WHERE (esta_abierta AND ((estado_embudo)::text = 'DOCUMENTACION_PENDIENTE'::text))) AS documentacion_pendiente,
    count(*) FILTER (WHERE (esta_abierta AND ((estado_embudo)::text = 'PAGO_PENDIENTE'::text))) AS pagos_pendientes
   FROM crm.v_oportunidades_detalle;


ALTER VIEW crm.v_atencion_inmediata OWNER TO postgres;

--
-- TOC entry 263 (class 1259 OID 19791)
-- Name: v_causas_perdida; Type: VIEW; Schema: crm; Owner: postgres
--

CREATE VIEW crm.v_causas_perdida AS
 SELECT p.programa_id,
    p.nombre_programa,
    COALESCE(mp.descripcion, 'Sin motivo'::character varying) AS motivo,
    count(*) AS cantidad
   FROM ((crm.oportunidades o
     JOIN crm.programas_academicos p ON ((p.programa_id = o.programa_id)))
     LEFT JOIN crm.conceptos mp ON ((mp.concepto_id = o.motivo_perdida_id)))
  WHERE ((NOT o.esta_abierta) AND (o.estado_cierre_id <> crm.fn_concepto_id(5, 'GANADO'::text)))
  GROUP BY p.programa_id, p.nombre_programa, mp.descripcion;


ALTER VIEW crm.v_causas_perdida OWNER TO postgres;

--
-- TOC entry 261 (class 1259 OID 19781)
-- Name: v_linea_tiempo_oportunidad; Type: VIEW; Schema: crm; Owner: postgres
--

CREATE VIEW crm.v_linea_tiempo_oportunidad AS
 SELECT i.oportunidad_id,
    o.contacto_id,
    i.fecha_interaccion AS fecha,
    'INTERACCION'::text AS tipo_evento,
    ((ta.descripcion)::text ||
        CASE
            WHEN (rs.descripcion IS NOT NULL) THEN (' - '::text || (rs.descripcion)::text)
            ELSE ''::text
        END) AS titulo,
    i.observaciones AS detalle,
    (u.nombre_completo)::text AS usuario
   FROM ((((crm.interacciones i
     JOIN crm.oportunidades o ON ((o.oportunidad_id = i.oportunidad_id)))
     JOIN crm.conceptos ta ON ((ta.concepto_id = i.tipo_actividad_id)))
     JOIN crm.usuarios u ON ((u.usuario_id = i.usuario_id)))
     LEFT JOIN crm.conceptos rs ON ((rs.concepto_id = i.resultado_id)))
UNION ALL
 SELECT h.oportunidad_id,
    o.contacto_id,
    h.fecha_evento AS fecha,
    (h.tipo_evento)::text AS tipo_evento,
        CASE h.tipo_evento
            WHEN 'CREACION'::text THEN 'Interesado registrado'::text
            WHEN 'CAMBIO_ETAPA'::text THEN 'Cambio de etapa'::text
            WHEN 'CAMBIO_CIERRE'::text THEN 'Cambio de estado de cierre'::text
            WHEN 'REASIGNACION'::text THEN 'Reasignación de responsable'::text
            ELSE 'Actualización de gestión'::text
        END AS titulo,
    concat_ws(' | '::text,
        CASE
            WHEN ((en.concepto_id IS NOT NULL) AND (((h.tipo_evento)::text = 'CREACION'::text) OR (ea.concepto_id IS DISTINCT FROM en.concepto_id))) THEN (('Etapa: '::text || COALESCE(((ea.descripcion)::text || ' → '::text), ''::text)) || (en.descripcion)::text)
            ELSE NULL::text
        END,
        CASE
            WHEN ((cn.concepto_id IS NOT NULL) AND ((h.tipo_evento)::text <> 'CREACION'::text) AND (ca.concepto_id IS DISTINCT FROM cn.concepto_id)) THEN ((('Cierre: '::text || (COALESCE(ca.descripcion, '—'::character varying))::text) || ' → '::text) || (cn.descripcion)::text)
            ELSE NULL::text
        END,
        CASE
            WHEN (h.motivo_perdida_id IS NOT NULL) THEN ('Motivo: '::text || (mp.descripcion)::text)
            ELSE NULL::text
        END,
        CASE
            WHEN ((h.responsable_nuevo_id IS NOT NULL) AND (h.responsable_nuevo_id IS DISTINCT FROM h.responsable_anterior_id)) THEN (('Responsable: '::text || COALESCE(((ra.nombre_completo)::text || ' → '::text), ''::text)) || (rn.nombre_completo)::text)
            ELSE NULL::text
        END, h.comentario) AS detalle,
    (u.nombre_completo)::text AS usuario
   FROM (((((((((crm.oportunidad_historial h
     JOIN crm.oportunidades o ON ((o.oportunidad_id = h.oportunidad_id)))
     LEFT JOIN crm.conceptos ea ON ((ea.concepto_id = h.estado_embudo_anterior_id)))
     LEFT JOIN crm.conceptos en ON ((en.concepto_id = h.estado_embudo_nuevo_id)))
     LEFT JOIN crm.conceptos ca ON ((ca.concepto_id = h.estado_cierre_anterior_id)))
     LEFT JOIN crm.conceptos cn ON ((cn.concepto_id = h.estado_cierre_nuevo_id)))
     LEFT JOIN crm.conceptos mp ON ((mp.concepto_id = h.motivo_perdida_id)))
     LEFT JOIN crm.usuarios ra ON ((ra.usuario_id = h.responsable_anterior_id)))
     LEFT JOIN crm.usuarios rn ON ((rn.usuario_id = h.responsable_nuevo_id)))
     LEFT JOIN crm.usuarios u ON ((u.usuario_id = h.usuario_id)));


ALTER VIEW crm.v_linea_tiempo_oportunidad OWNER TO postgres;

--
-- TOC entry 262 (class 1259 OID 19786)
-- Name: v_remarketing_base; Type: VIEW; Schema: crm; Owner: postgres
--

CREATE VIEW crm.v_remarketing_base AS
 SELECT o.oportunidad_id,
    c.contacto_id,
    c.nombres,
    c.apellidos,
    c.celular_whatsapp,
    c.correo,
    c.profesion,
    c.empresa,
    ciu.descripcion AS ciudad,
    c.no_contactar,
    o.programa_id,
    p.nombre_programa,
    tp.descripcion AS tipo_programa,
    o.fecha_creacion,
    to_char((o.fecha_creacion AT TIME ZONE 'America/La_Paz'::text), 'YYYY-MM'::text) AS periodo,
    f.nombre_fuente,
    ca.nombre AS campana,
    eb.clave AS estado_embudo,
    ec.clave AS estado_cierre,
    mp.descripcion AS motivo_perdida,
    o.esta_abierta,
    (o.estado_cierre_id = crm.fn_concepto_id(5, 'GANADO'::text)) AS matriculado_en_este_programa,
    (EXISTS ( SELECT 1
           FROM crm.oportunidades x
          WHERE ((x.contacto_id = c.contacto_id) AND (x.estado_cierre_id = crm.fn_concepto_id(5, 'GANADO'::text))))) AS matriculado_en_algun_programa,
    ( SELECT count(*) AS count
           FROM crm.evento_participantes ep
          WHERE ((ep.contacto_id = c.contacto_id) AND (ep.asistio IS TRUE))) AS eventos_asistidos
   FROM (((((((((crm.oportunidades o
     JOIN crm.contactos c ON ((c.contacto_id = o.contacto_id)))
     JOIN crm.programas_academicos p ON ((p.programa_id = o.programa_id)))
     JOIN crm.conceptos tp ON ((tp.concepto_id = p.tipo_programa_id)))
     JOIN crm.fuentes_marketing f ON ((f.fuente_id = o.fuente_id)))
     JOIN crm.conceptos eb ON ((eb.concepto_id = o.estado_embudo_id)))
     JOIN crm.conceptos ec ON ((ec.concepto_id = o.estado_cierre_id)))
     LEFT JOIN crm.conceptos ciu ON ((ciu.concepto_id = c.ciudad_id)))
     LEFT JOIN crm.campanas ca ON ((ca.campana_id = o.campana_id)))
     LEFT JOIN crm.conceptos mp ON ((mp.concepto_id = o.motivo_perdida_id)));


ALTER VIEW crm.v_remarketing_base OWNER TO postgres;

--
-- TOC entry 265 (class 1259 OID 19828)
-- Name: pgmigrations; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.pgmigrations (
    id integer NOT NULL,
    name character varying(255) NOT NULL,
    run_on timestamp without time zone NOT NULL
);


ALTER TABLE public.pgmigrations OWNER TO postgres;

--
-- TOC entry 264 (class 1259 OID 19827)
-- Name: pgmigrations_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.pgmigrations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.pgmigrations_id_seq OWNER TO postgres;

--
-- TOC entry 5672 (class 0 OID 0)
-- Dependencies: 264
-- Name: pgmigrations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.pgmigrations_id_seq OWNED BY public.pgmigrations.id;


--
-- TOC entry 5061 (class 2604 OID 19123)
-- Name: campanas campana_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.campanas ALTER COLUMN campana_id SET DEFAULT nextval('crm.campanas_campana_id_seq'::regclass);


--
-- TOC entry 5040 (class 2604 OID 18974)
-- Name: conceptos concepto_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.conceptos ALTER COLUMN concepto_id SET DEFAULT nextval('crm.conceptos_concepto_id_seq'::regclass);


--
-- TOC entry 5067 (class 2604 OID 19159)
-- Name: contactos contacto_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.contactos ALTER COLUMN contacto_id SET DEFAULT nextval('crm.contactos_contacto_id_seq'::regclass);


--
-- TOC entry 5101 (class 2604 OID 19603)
-- Name: cuotas cuota_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.cuotas ALTER COLUMN cuota_id SET DEFAULT nextval('crm.cuotas_cuota_id_seq'::regclass);


--
-- TOC entry 5091 (class 2604 OID 19505)
-- Name: documentos_postulacion documento_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion ALTER COLUMN documento_id SET DEFAULT nextval('crm.documentos_postulacion_documento_id_seq'::regclass);


--
-- TOC entry 5105 (class 2604 OID 19639)
-- Name: eventos evento_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.eventos ALTER COLUMN evento_id SET DEFAULT nextval('crm.eventos_evento_id_seq'::regclass);


--
-- TOC entry 5057 (class 2604 OID 19101)
-- Name: fuentes_marketing fuente_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.fuentes_marketing ALTER COLUMN fuente_id SET DEFAULT nextval('crm.fuentes_marketing_fuente_id_seq'::regclass);


--
-- TOC entry 5080 (class 2604 OID 19369)
-- Name: interacciones interaccion_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones ALTER COLUMN interaccion_id SET DEFAULT nextval('crm.interacciones_interaccion_id_seq'::regclass);


--
-- TOC entry 5128 (class 2604 OID 20002)
-- Name: lista_espera_edicion espera_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion ALTER COLUMN espera_id SET DEFAULT nextval('crm.lista_espera_edicion_espera_id_seq'::regclass);


--
-- TOC entry 5094 (class 2604 OID 19539)
-- Name: matriculas matricula_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas ALTER COLUMN matricula_id SET DEFAULT nextval('crm.matriculas_matricula_id_seq'::regclass);


--
-- TOC entry 5131 (class 2604 OID 20039)
-- Name: movimientos_bancarios movimiento_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.movimientos_bancarios ALTER COLUMN movimiento_id SET DEFAULT nextval('crm.movimientos_bancarios_movimiento_id_seq'::regclass);


--
-- TOC entry 5120 (class 2604 OID 19888)
-- Name: notificaciones notificacion_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.notificaciones ALTER COLUMN notificacion_id SET DEFAULT nextval('crm.notificaciones_notificacion_id_seq'::regclass);


--
-- TOC entry 5078 (class 2604 OID 19307)
-- Name: oportunidad_historial historial_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial ALTER COLUMN historial_id SET DEFAULT nextval('crm.oportunidad_historial_historial_id_seq'::regclass);


--
-- TOC entry 5073 (class 2604 OID 19202)
-- Name: oportunidades oportunidad_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades ALTER COLUMN oportunidad_id SET DEFAULT nextval('crm.oportunidades_oportunidad_id_seq'::regclass);


--
-- TOC entry 5117 (class 2604 OID 19841)
-- Name: pagos_cuota pago_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.pagos_cuota ALTER COLUMN pago_id SET DEFAULT nextval('crm.pagos_cuota_pago_id_seq'::regclass);


--
-- TOC entry 5088 (class 2604 OID 19464)
-- Name: postulaciones postulacion_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones ALTER COLUMN postulacion_id SET DEFAULT nextval('crm.postulaciones_postulacion_id_seq'::regclass);


--
-- TOC entry 5051 (class 2604 OID 19070)
-- Name: programa_ediciones edicion_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programa_ediciones ALTER COLUMN edicion_id SET DEFAULT nextval('crm.programa_ediciones_edicion_id_seq'::regclass);


--
-- TOC entry 5047 (class 2604 OID 19036)
-- Name: programas_academicos programa_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos ALTER COLUMN programa_id SET DEFAULT nextval('crm.programas_academicos_programa_id_seq'::regclass);


--
-- TOC entry 5125 (class 2604 OID 19976)
-- Name: requisitos_programa requisito_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.requisitos_programa ALTER COLUMN requisito_id SET DEFAULT nextval('crm.requisitos_programa_requisito_id_seq'::regclass);


--
-- TOC entry 5109 (class 2604 OID 19690)
-- Name: segmentos_guardados segmento_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.segmentos_guardados ALTER COLUMN segmento_id SET DEFAULT nextval('crm.segmentos_guardados_segmento_id_seq'::regclass);


--
-- TOC entry 5084 (class 2604 OID 19412)
-- Name: tareas_seguimiento tarea_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento ALTER COLUMN tarea_id SET DEFAULT nextval('crm.tareas_seguimiento_tarea_id_seq'::regclass);


--
-- TOC entry 5114 (class 2604 OID 19713)
-- Name: trazabilidad_auditoria auditoria_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.trazabilidad_auditoria ALTER COLUMN auditoria_id SET DEFAULT nextval('crm.trazabilidad_auditoria_auditoria_id_seq'::regclass);


--
-- TOC entry 5043 (class 2604 OID 19010)
-- Name: usuarios usuario_id; Type: DEFAULT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.usuarios ALTER COLUMN usuario_id SET DEFAULT nextval('crm.usuarios_usuario_id_seq'::regclass);


--
-- TOC entry 5116 (class 2604 OID 19831)
-- Name: pgmigrations id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.pgmigrations ALTER COLUMN id SET DEFAULT nextval('public.pgmigrations_id_seq'::regclass);


--
-- TOC entry 5602 (class 0 OID 19120)
-- Dependencies: 233
-- Data for Name: campanas; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.campanas (campana_id, fuente_id, nombre, programa_id, utm_campaign, fecha_inicio, fecha_fin, presupuesto, gasto_real, activo, fecha_creacion, fecha_actualizacion) FROM stdin;
1	1	Campaña Postgrado 2026 - Q1	\N	postgrado_2026_q1	2026-01-01	2026-03-31	0.00	0.00	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
2	3	Orgánico Redes Sociales	\N	\N	\N	\N	0.00	0.00	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
3	7	Programa Alumni / Estudiantes	\N	\N	\N	\N	0.00	0.00	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
\.


--
-- TOC entry 5590 (class 0 OID 18959)
-- Dependencies: 221
-- Data for Name: catalogos; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.catalogos (codigo, nombre, descripcion, editable) FROM stdin;
1	DEPARTAMENTO	Departamentos / ciudades de procedencia	t
2	GENERO	Género de la persona	t
3	TIPO_PROGRAMA	Doctorado, Maestría, Diplomado, Curso, Taller	t
4	ESTADO_EMBUDO	Etapas del embudo comercial	f
5	ESTADO_CIERRE	Estado de cierre de la oportunidad	f
6	MOTIVO_PERDIDA	Motivos por los que se pierde un interesado	t
7	TIPO_ACTIVIDAD	Tipos de gestión / interacción	t
8	ESTADO_TAREA	Estado de las tareas de seguimiento	f
9	MODALIDAD	Presencial, virtual, híbrida	t
10	ESTADO_POSTULACION	Estado del proceso de admisión	f
11	TIPO_DOCUMENTO	Documentos requeridos en la postulación	t
12	ESTADO_CUOTA	Estado de cuotas de pago	f
13	TIPO_EVENTO	Conferencias, talleres, webinars, ferias	t
14	TIPO_FUENTE	Clasificación de fuentes de marketing	t
15	PRIORIDAD	Prioridad / temperatura del interesado	t
16	RESULTADO_CONTACTO	Resultado de una interacción	t
17	ESTADO_MATRICULA	Estado de la matrícula	f
99	ROL_USUARIO	Roles de acceso (RBAC)	f
\.


--
-- TOC entry 5592 (class 0 OID 18971)
-- Dependencies: 223
-- Data for Name: conceptos; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.conceptos (concepto_id, codigo, secuencia, clave, descripcion, color, activo, es_sistema) FROM stdin;
1	1	1	SANTA_CRUZ	Santa Cruz de la Sierra	\N	t	f
2	1	2	BENI	Beni	\N	t	f
3	1	3	LA_PAZ	La Paz	\N	t	f
4	1	4	COCHABAMBA	Cochabamba	\N	t	f
5	1	5	CHUQUISACA	Chuquisaca	\N	t	f
6	1	6	ORURO	Oruro	\N	t	f
7	1	7	POTOSI	Potosí	\N	t	f
8	1	8	TARIJA	Tarija	\N	t	f
9	1	9	PANDO	Pando	\N	t	f
10	1	10	OTRO	Otro / Exterior	\N	t	f
11	2	1	FEMENINO	Femenino	\N	t	f
12	2	2	MASCULINO	Masculino	\N	t	f
13	2	3	OTRO	Otro	\N	t	f
14	3	1	DOCTORADO	Doctorado	\N	t	f
15	3	2	MAESTRIA	Maestría	\N	t	f
16	3	3	DIPLOMADO	Diplomado	\N	t	f
17	3	4	CURSO	Curso	\N	t	f
18	3	5	TALLER	Taller	\N	t	f
33	6	1	PRECIO	Precio	\N	t	f
34	6	2	HORARIO	Horario	\N	t	f
35	6	3	MODALIDAD	Modalidad	\N	t	f
36	6	4	NO_RESPONDIO	No respondió	\N	t	f
37	6	5	ELIGIO_OTRA_INSTITUCION	Eligió otra institución	\N	t	f
38	6	6	POSTERGO_ESTUDIOS	Postergó estudios	\N	t	f
39	6	7	NO_CUMPLE_REQUISITOS	No cumple requisitos	\N	t	f
40	6	8	OTRO	Otro	\N	t	f
41	7	1	LLAMADA	Llamada	\N	t	f
42	7	2	WHATSAPP	WhatsApp	\N	t	f
43	7	3	CORREO	Correo electrónico	\N	t	f
44	7	4	REUNION	Reunión	\N	t	f
49	9	1	PRESENCIAL	Presencial	\N	t	f
50	9	2	VIRTUAL	Virtual	\N	t	f
51	9	3	HIBRIDA	Híbrida	\N	t	f
56	11	1	CI	Cédula de identidad	\N	t	f
57	11	2	DIPLOMA_ACADEMICO	Diploma académico	\N	t	f
58	11	3	TITULO_PROVISION	Título en provisión nacional	\N	t	f
59	11	4	CURRICULUM	Currículum vitae	\N	t	f
60	11	5	FOTOGRAFIA	Fotografía	\N	t	f
61	11	6	CERTIFICADO_NACIMIENTO	Certificado de nacimiento	\N	t	f
62	11	7	CARTA_SOLICITUD	Carta de solicitud	\N	t	f
67	13	1	CONFERENCIA	Conferencia	\N	t	f
68	13	2	CURSO	Curso	\N	t	f
69	13	3	TALLER	Taller	\N	t	f
70	13	4	WEBINAR	Webinar	\N	t	f
71	13	5	FERIA	Feria / Expo	\N	t	f
72	13	6	OTRO	Otro	\N	t	f
73	14	1	PAGADO	Pagado	\N	t	f
74	14	2	ORGANICO	Orgánico	\N	t	f
75	14	3	REFERIDO	Referido	\N	t	f
76	14	4	EVENTO	Evento	\N	t	f
77	14	5	BASE_PROPIA	Base propia / histórica	\N	t	f
78	14	6	OTRO	Otro	\N	t	f
79	15	1	ALTA	Alta	#EF4444	t	f
80	15	2	MEDIA	Media	#F59E0B	t	f
81	15	3	BAJA	Baja	#9CA3AF	t	f
82	16	1	CONTACTO_EFECTIVO	Contacto efectivo	\N	t	f
83	16	2	NO_CONTESTA	No contesta	\N	t	f
84	16	3	NUMERO_INVALIDO	Número inválido	\N	t	f
85	16	4	PIDE_VOLVER_A_LLAMAR	Pide volver a llamar	\N	t	f
86	16	5	RECHAZA	Rechaza la oferta	\N	t	f
19	4	1	NUEVO	Nuevo	#3B82F6	t	t
20	4	2	CONTACTADO	Contactado	#06B6D4	t	t
21	4	3	INFORMACION_ENVIADA	Información enviada	#8B5CF6	t	t
22	4	4	EN_SEGUIMIENTO	En seguimiento	#F59E0B	t	t
23	4	5	INTERESADO_INSCRIBIRSE	Interesado en inscribirse	#F97316	t	t
24	4	6	DOCUMENTACION_PENDIENTE	Documentación pendiente	#EAB308	t	t
25	4	7	PAGO_PENDIENTE	Pago pendiente	#EC4899	t	t
26	4	8	MATRICULADO	Matriculado	#22C55E	t	t
27	5	1	ACTIVO	Activo	#64748B	t	t
28	5	2	NO_INTERESADO	No interesado	#9CA3AF	t	t
29	5	3	NO_RESPONDE	No responde	#9CA3AF	t	t
30	5	4	POSTERGO	Postergó inscripción	#F59E0B	t	t
31	5	5	PERDIDO	Perdido	#EF4444	t	t
32	5	6	GANADO	Ganado (matriculado)	#22C55E	t	t
45	7	5	NOTA_INTERNA	Nota interna	\N	t	t
46	8	1	PENDIENTE	Pendiente	#F59E0B	t	t
47	8	2	COMPLETADA	Completada	#22C55E	t	t
48	8	3	CANCELADA	Cancelada	#9CA3AF	t	t
52	10	1	EN_REVISION	En revisión	#F59E0B	t	t
53	10	2	OBSERVADA	Observada	#F97316	t	t
54	10	3	ADMITIDA	Admitida	#22C55E	t	t
55	10	4	RECHAZADA	Rechazada	#EF4444	t	t
63	12	1	PENDIENTE	Pendiente	#F59E0B	t	t
64	12	2	PARCIAL	Pago parcial	#F97316	t	t
65	12	3	PAGADA	Pagada	#22C55E	t	t
66	12	4	ANULADA	Anulada	#9CA3AF	t	t
87	17	1	ACTIVA	Activa	#22C55E	t	t
88	17	2	ANULADA	Anulada	#EF4444	t	t
89	17	3	RETIRADA	Retirada	#9CA3AF	t	t
90	99	1	ADMIN	Administrador	\N	t	t
91	99	2	DIRECTOR	Director	\N	t	t
92	99	3	ASESOR_COMERCIAL	Asesor comercial	\N	t	t
93	99	4	MARKETING	Marketing	\N	t	t
\.


--
-- TOC entry 5634 (class 0 OID 19909)
-- Dependencies: 270
-- Data for Name: configuracion_sistema; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.configuracion_sistema (clave, valor_publico, secreto_cifrado, actualizado_por_usuario_id, actualizado_en) FROM stdin;
\.


--
-- TOC entry 5604 (class 0 OID 19156)
-- Dependencies: 235
-- Data for Name: contactos; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.contactos (contacto_id, nombres, apellidos, celular_whatsapp, correo, documento_identidad, genero_id, profesion, empresa, ciudad_id, no_contactar, fecha_no_contactar, notas, fecha_primera_consulta, creado_por_usuario_id, fecha_actualizacion, ciudad) FROM stdin;
1	Jimy	Cespedes	7211214	k.j.mendez@gmail.com	\N	\N	\N	\N	\N	f	\N	\N	2026-11-18 11:45:21.292362-04	2	2026-11-19 11:16:04.586931-04	Santa Cruz de la Sierra
\.


--
-- TOC entry 5620 (class 0 OID 19600)
-- Dependencies: 251
-- Data for Name: cuotas; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.cuotas (cuota_id, matricula_id, nro_cuota, concepto_cobro, monto, fecha_vencimiento, estado_cuota_id, monto_pagado, fecha_pago, metodo_pago, referencia_pago, fecha_actualizacion) FROM stdin;
\.


--
-- TOC entry 5616 (class 0 OID 19502)
-- Dependencies: 247
-- Data for Name: documentos_postulacion; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.documentos_postulacion (documento_id, postulacion_id, tipo_documento_id, recibido, fecha_recepcion, verificado, verificado_por_usuario_id, url_archivo, observaciones) FROM stdin;
\.


--
-- TOC entry 5623 (class 0 OID 19666)
-- Dependencies: 254
-- Data for Name: evento_participantes; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.evento_participantes (evento_id, contacto_id, asistio, fecha_registro) FROM stdin;
\.


--
-- TOC entry 5622 (class 0 OID 19636)
-- Dependencies: 253
-- Data for Name: eventos; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.eventos (evento_id, nombre, tipo_evento_id, fecha_evento, lugar, programa_id, campana_id, activo, fecha_creacion) FROM stdin;
\.


--
-- TOC entry 5600 (class 0 OID 19098)
-- Dependencies: 231
-- Data for Name: fuentes_marketing; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.fuentes_marketing (fuente_id, nombre_fuente, tipo_fuente_id, activo, fecha_creacion, fecha_actualizacion) FROM stdin;
1	Meta Ads	73	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
2	Google Ads	73	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
3	WhatsApp Directo	74	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
4	Orgánico Redes Sociales	74	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
5	Sitio Web / Landing	74	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
6	Correo / Email Marketing	77	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
7	Referido	75	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
8	Evento / Conferencia	76	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
9	Base histórica	77	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
\.


--
-- TOC entry 5610 (class 0 OID 19366)
-- Dependencies: 241
-- Data for Name: interacciones; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.interacciones (interaccion_id, oportunidad_id, usuario_id, tipo_actividad_id, direccion, resultado_id, observaciones, fecha_interaccion, fecha_registro) FROM stdin;
1	1	2	41	SALIENTE	\N	llamada1	2026-11-18 15:32:44.153-04	2026-11-18 15:32:44.555412-04
\.


--
-- TOC entry 5640 (class 0 OID 19999)
-- Dependencies: 276
-- Data for Name: lista_espera_edicion; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.lista_espera_edicion (espera_id, edicion_id, postulacion_id, posicion, estado, creada_en) FROM stdin;
\.


--
-- TOC entry 5618 (class 0 OID 19536)
-- Dependencies: 249
-- Data for Name: matriculas; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.matriculas (matricula_id, oportunidad_id, contacto_id, edicion_id, postulacion_id, estado_matricula_id, fecha_matricula, monto_total, descuento, moneda, observaciones, registrado_por_usuario_id, fecha_creacion, fecha_actualizacion) FROM stdin;
\.


--
-- TOC entry 5642 (class 0 OID 20036)
-- Dependencies: 278
-- Data for Name: movimientos_bancarios; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.movimientos_bancarios (movimiento_id, fecha, referencia, monto, conciliado_pago_id, creado_por_usuario_id, creada_en) FROM stdin;
\.


--
-- TOC entry 5633 (class 0 OID 19885)
-- Dependencies: 269
-- Data for Name: notificaciones; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.notificaciones (notificacion_id, usuario_id, tipo, titulo, mensaje, enlace, leida_en, creada_en, clave_deduplicacion) FROM stdin;
1	2	TAREA_VENCIDA	Seguimiento vencido	Jimy Cespedes: Llamar para confirmar	/dashboard/tareas	\N	2026-11-18 15:46:36.464396-04	late:1:2026-11-18
3	2	TAREA_VENCIDA	Seguimiento vencido	Jimy Cespedes: Llamar para confirmar	/dashboard/tareas	\N	2026-11-18 15:46:37.041613-04	late:2:2026-11-18
77	2	TAREA_VENCIDA	Seguimiento vencido	Jimy Cespedes: Llamar para confirmar	/dashboard/tareas	\N	2026-11-18 20:10:34.986721-04	late:1:2026-11-19
78	2	TAREA_VENCIDA	Seguimiento vencido	Jimy Cespedes: Llamar para confirmar	/dashboard/tareas	\N	2026-11-18 20:10:35.148507-04	late:2:2026-11-19
173	2	TAREA_VENCIDA	Seguimiento vencido	Jimy Cespedes: Llamar para confirmar	/dashboard/tareas	\N	2026-11-20 09:55:58.445698-04	late:1:2026-11-20
\.


--
-- TOC entry 5608 (class 0 OID 19304)
-- Dependencies: 239
-- Data for Name: oportunidad_historial; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.oportunidad_historial (historial_id, oportunidad_id, tipo_evento, estado_embudo_anterior_id, estado_embudo_nuevo_id, estado_cierre_anterior_id, estado_cierre_nuevo_id, responsable_anterior_id, responsable_nuevo_id, motivo_perdida_id, comentario, usuario_id, fecha_evento) FROM stdin;
1	1	CREACION	\N	19	\N	27	\N	\N	\N	\N	2	2026-11-18 11:45:21.292362-04
2	1	CAMBIO_ETAPA	19	20	27	27	\N	\N	\N	\N	2	2026-11-18 15:32:44.555412-04
3	1	CAMBIO_ETAPA	20	21	27	27	\N	\N	\N	\N	2	2026-11-18 15:47:44.667217-04
\.


--
-- TOC entry 5606 (class 0 OID 19199)
-- Dependencies: 237
-- Data for Name: oportunidades; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.oportunidades (oportunidad_id, contacto_id, programa_id, edicion_id, programa_alternativo_id, modalidad_interes_id, fuente_id, campana_id, utm_source, utm_medium, utm_campaign, utm_content, referido_por_contacto_id, consulta_inicial, responsable_id, prioridad_id, estado_embudo_id, estado_cierre_id, motivo_perdida_id, motivo_detalle, esta_abierta, fecha_asignacion, fecha_primer_contacto, fecha_ultimo_contacto, fecha_proximo_seguimiento, fecha_cierre, creado_por_usuario_id, fecha_creacion, fecha_actualizacion) FROM stdin;
1	1	3	\N	\N	50	7	\N	\N	\N	\N	\N	\N	consulta inicial	\N	80	21	27	\N	\N	t	\N	2026-11-18 15:32:44.153-04	2026-11-18 15:32:44.153-04	2026-11-18 15:33:00-04	\N	2	2026-11-18 11:45:21.292362-04	2026-11-18 20:17:40.076056-04
\.


--
-- TOC entry 5631 (class 0 OID 19838)
-- Dependencies: 267
-- Data for Name: pagos_cuota; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.pagos_cuota (pago_id, cuota_id, monto, fecha_pago, metodo_pago, referencia_pago, registrado_por_usuario_id, fecha_registro, comprobante_url, anulado_en, anulado_por_usuario_id, motivo_anulacion) FROM stdin;
\.


--
-- TOC entry 5614 (class 0 OID 19461)
-- Dependencies: 245
-- Data for Name: postulaciones; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.postulaciones (postulacion_id, oportunidad_id, edicion_id, estado_postulacion_id, fecha_postulacion, fecha_revision, revisado_por_usuario_id, observaciones, fecha_actualizacion, autorizado_por_usuario_id, fecha_autorizacion) FROM stdin;
1	1	3	52	2026-11-19 16:43:36.005202-04	\N	\N	\N	2026-11-19 16:43:36.005202-04	\N	\N
\.


--
-- TOC entry 5598 (class 0 OID 19067)
-- Dependencies: 229
-- Data for Name: programa_ediciones; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.programa_ediciones (edicion_id, programa_id, codigo_edicion, fecha_inicio_inscripcion, fecha_inicio, fecha_fin, cupo_maximo, precio_total, moneda, nro_cuotas, activo, fecha_creacion, fecha_actualizacion, inscripciones_cerradas) FROM stdin;
1	1	2027-I	2026-11-01	2027-03-01	2028-12-15	40	24000.00	BOB	12	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04	f
2	2	2027-I	2026-11-01	2027-03-01	2028-12-15	40	24000.00	BOB	12	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04	f
3	3	2027-I	2026-11-01	2027-02-15	2027-07-15	60	4500.00	BOB	5	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04	f
\.


--
-- TOC entry 5596 (class 0 OID 19033)
-- Dependencies: 227
-- Data for Name: programas_academicos; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.programas_academicos (programa_id, codigo, nombre_programa, tipo_programa_id, modalidad_id, descripcion, activo, fecha_creacion, fecha_actualizacion) FROM stdin;
1	MBA	Maestría en Administración de Empresas (MBA)	15	49	\N	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
2	GTH	Maestría en Gestión de Talento Humano (GTH)	15	51	\N	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
3	DES	Diplomado en Educación Superior	16	50	\N	t	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
\.


--
-- TOC entry 5638 (class 0 OID 19973)
-- Dependencies: 274
-- Data for Name: requisitos_programa; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.requisitos_programa (requisito_id, programa_id, tipo_documento_id, obligatorio, activo) FROM stdin;
\.


--
-- TOC entry 5625 (class 0 OID 19687)
-- Dependencies: 256
-- Data for Name: segmentos_guardados; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.segmentos_guardados (segmento_id, nombre, descripcion, filtros, compartido, creado_por_usuario_id, fecha_creacion) FROM stdin;
\.


--
-- TOC entry 5635 (class 0 OID 19925)
-- Dependencies: 271
-- Data for Name: sesiones_usuario; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.sesiones_usuario (sesion_id, usuario_id, refresh_token_hash, expira_en, revocada_en, creada_en) FROM stdin;
b6ad48a6-93a8-4e83-ba22-b2e533d4a42c	2	bc3b4aed6b9cbff81a25c69b215add023f677e5bb405df82ef1ee7228bdbe479	2026-12-17 11:12:14.283-04	2026-11-17 11:29:45.553462-04	2026-11-17 11:12:14.284906-04
a0d485fc-9076-43aa-98a5-9d1d0d227a0a	2	865e71839b62487eaf722fce402f28f031e7a16efc4a481fa8fa57ba94663e45	2026-12-17 11:29:45.711-04	\N	2026-11-17 11:29:45.713424-04
99a354fd-9739-4c4b-a133-6d66cb6e6b80	2	999aad2ca522527a73e0a8347a69fab2cc6c7747bf618024657805b8e9a14a7b	2026-12-17 11:30:32.414-04	\N	2026-11-17 11:30:32.41506-04
78640781-132a-4277-bd5f-f47bd8c3e95e	2	d4c6837342952d09f8d7568127806b0ea301ae68ea5135f923ae2ce079766c33	2026-12-17 11:31:15.786-04	\N	2026-11-17 11:31:15.792189-04
bb1f9612-d85d-47ea-930c-eec0372078f5	2	f21f988e63fddfff4d21150b3c9e8a0ce76640ee50205b475458b3d83f844d85	2026-12-17 11:31:36.543-04	\N	2026-11-17 11:31:36.548825-04
8e97acff-2bd5-4764-b271-d0970c23d0f7	2	92e7a17b30465c21885b20b8e821d1e0633df1f9445f37ccbbac306ca61680a6	2026-12-17 11:32:39.135-04	\N	2026-11-17 11:32:39.140517-04
099c9c14-ed92-4a22-a1b9-140e5d7c3178	2	d027763f056404889600f2c3d225ce23b2fd6b787606347ae1218e639e2bb202	2026-12-17 11:33:22.944-04	\N	2026-11-17 11:33:22.949658-04
9225951d-bc40-4167-a652-c5d5a6d03324	2	2b3ae2bddbcb3f5823833fc8c11bf6abcb8e87d7552554e1ac1297f24c0b9c09	2026-12-17 11:29:53.315-04	2026-11-17 11:46:07.939342-04	2026-11-17 11:29:53.316581-04
e629075f-f2fb-4943-819b-3c3b3256f563	2	5ea3192e7a3ebf7c9dcc621ac922c138b4591bdb18e690b9a31fb4aaa2383773	2026-12-17 11:46:08.083-04	\N	2026-11-17 11:46:08.084042-04
3edfab8d-971f-4195-8898-585e47383b2d	2	75ebc83bdbd6b59c366f01242e40b386f056aec3b3eebbdcb8e8827ac070ae3e	2026-12-17 11:59:09.601-04	\N	2026-11-17 11:59:09.602315-04
96a1aaa5-4575-4413-8710-c1f705553d79	2	85956ffba6caf8e8747ef6280cf5fe719f43990d63faf224b0a584f8a971c542	2026-12-17 11:59:50.329-04	\N	2026-11-17 11:59:50.341469-04
03f66640-61b3-4cae-9493-e16b8de9bad6	2	14aefc67ffab8b3a626744702b463b27fcb8177b52d05813d88819c0fe9bb741	2026-12-17 11:46:25.843-04	2026-11-17 12:03:01.824441-04	2026-11-17 11:46:25.843898-04
de39c2f9-9db0-43bf-82ad-bcb0ccdeac74	2	3f5b2b023666b5912346eb510b7deaaf7ed920927339e64ee7796f440c4a9c81	2026-12-17 12:03:02.026-04	\N	2026-11-17 12:03:02.0281-04
a8997d36-54c7-4e85-9a41-b3b13f4d9208	2	78c4392b2d881c1d82db47f7ee70a043d9058c9f9b2a5d4e5acdedaf349a4277	2026-12-17 12:05:01.857-04	\N	2026-11-17 12:05:01.861971-04
aefb5d90-9ce4-4988-85f9-27eceb8ecb66	2	256286a306426f1ca18989154463e89b04fb2bba613dba9c7b0e4a01d6c37982	2026-12-17 12:08:34.888-04	\N	2026-11-17 12:08:34.890004-04
65fda7a7-5bcb-4e55-853e-8344468a5973	2	649eea6873cc7150b76105aa8d71c93a065840b02fb67d78335efc6d228e9623	2026-12-17 12:08:50.797-04	\N	2026-11-17 12:08:50.798653-04
c67e4263-eed3-4d03-adf5-fa07ddb27ffc	2	872a4f6c172afcea7e95686eda34efec770a96fb5600a636e25128dfd722045e	2026-12-17 12:03:20.779-04	2026-11-17 15:43:00.703548-04	2026-11-17 12:03:20.780513-04
e6b901b4-f819-4b91-b1dc-5cfa5f2c75b9	2	636f2869c3b543709ac369b580223dda6fb28864820f2bfe0472e316133ecff2	2026-12-17 15:43:03.269-04	\N	2026-11-17 15:43:03.275074-04
e1025f42-9960-466c-b1d6-33edd81bb170	2	1e09919470e347cff37819233dda2cc795de03c4ee3d02df54cdcbb2b8e1ed18	2026-12-17 15:48:19.658-04	2026-11-17 16:11:52.390858-04	2026-11-17 15:48:19.659598-04
483924cb-a969-49e7-8cff-01e131f973d6	2	815ab4006626dd3d56061c3840be4edfb573dae52a8139ddcb2bd7fd7e6d474d	2026-12-17 16:11:52.537-04	\N	2026-11-17 16:11:52.538377-04
2c7310e9-d15f-436f-abcf-c0bf5b8fe466	2	b57f0d4570ef68774d3f04153da02bc3b63a40bda90e518b211fec71dead152b	2026-12-17 16:12:07.563-04	\N	2026-11-17 16:12:07.564859-04
b647bc3d-a664-411a-a301-6e809630d8d4	2	dade177e8f80e5afac389396d22a0d55cfa1831b5035b70bf8bb8ec082260c16	2026-12-17 16:58:55.498-04	2026-11-17 17:25:59.079915-04	2026-11-17 16:58:55.499977-04
4973832c-2b81-42e6-adbd-cf52d66360c0	2	1231b6b6d7f61978ad7227e4986097ff97dcde367a0f9da801b32cdb8910bb00	2026-12-17 17:25:59.184-04	\N	2026-11-17 17:25:59.186152-04
0a3f802f-8dc2-4a76-a5f5-43ea4296cd52	2	f2e607977c68265d0a04d5363c616259c10e694e70a0fee5a23df6ffdd033bab	2026-12-17 18:11:19.179-04	\N	2026-11-17 18:11:19.181664-04
637b4434-fa9d-4e2e-a011-f9219d6f08ca	2	70b5e873c7c47f4741b4eae69f7faceb84c89436b0d86c75648b9b61259769b8	2026-12-17 17:55:22.273-04	2026-11-18 05:26:43.984523-04	2026-11-17 17:55:22.27449-04
0d2f5b26-0a25-49d7-a6b8-6a704933632b	2	6e6da6820527bb8b2b2503e3159dae6b7fefd063e404873ba7c244d666fd4017	2026-12-18 05:26:44.198-04	\N	2026-11-18 05:26:44.200316-04
8cdf225d-57c0-469c-93c3-8b4f0c4d4f5e	2	9678c16e91b952f3dfd028688f4b07769ce0b7ce22c70d185a63ad98e1e252df	2026-12-18 05:26:55.246-04	2026-11-18 05:42:33.354741-04	2026-11-18 05:26:55.247976-04
4ac53a7f-df18-41c3-b16e-e46edc3c5e0d	2	762dd9a01b0917bc8935856f051ef9df39aa2388c59f945df6ea7a8331070a2f	2026-12-18 05:42:33.482-04	\N	2026-11-18 05:42:33.482676-04
d385b343-7a75-4bab-8e59-cfb4ae09c2bd	2	102fbb1d1c83e4a7be887097ac289bc7019d58c3b0d4f20eb03dbaa710d07269	2026-12-18 05:46:18.033-04	2026-11-18 06:06:03.032837-04	2026-11-18 05:46:18.033912-04
b7c504fb-cfb7-47af-b1bb-c9816951f128	2	e7ca0168ab1a90381378a96fda21352f903265bf283b580efb29f77947aa67b4	2026-12-18 06:06:03.12-04	\N	2026-11-18 06:06:03.12049-04
dbc5d2d5-e91f-4841-8c66-2e665bd7ebd4	2	3a3cf338b426992d102b1b89f02a0b07b2de2fb09f11ab0d6a7260adf18bce9b	2026-12-18 06:06:15.555-04	2026-11-18 06:28:52.400561-04	2026-11-18 06:06:15.556304-04
d67d39b1-0357-462c-b398-9d9d07a6bb10	2	0b409f440bcb7c57e882e6b680ba5cff4ac50556a999cd9666aded96bf28dabe	2026-12-18 06:28:52.487-04	\N	2026-11-18 06:28:52.48773-04
48b3931d-7571-483f-8a23-ac9f8a75a738	2	d31de0a858ca3ba09c66c40527f2b76c5511b32f6ebc36709251094ffd4e1f23	2026-12-18 06:37:44.907-04	2026-11-18 06:53:49.095197-04	2026-11-18 06:37:44.908286-04
9fc5a2b2-9d8a-4d78-b213-a413b6709d65	2	e6286e52060132a6694c342185a8281f2ca045246a6b1916804a34751a10ff9b	2026-12-18 06:53:49.199-04	2026-11-18 07:10:18.873936-04	2026-11-18 06:53:49.205614-04
268383ec-9ee3-41a4-8ab8-50882874bcfb	2	5847905e5514fe373dc639b7d72da536822d0856be0b2dce35ecae054a625516	2026-12-18 07:18:38.717-04	\N	2026-11-18 07:18:38.720351-04
d5362de0-b580-45f9-81c8-92dce9afe8ad	2	cca6c3e9fafcae7c0b907a4b2b8984bcf0d43d536977b27cee10a26b0a297368	2026-12-18 07:24:49.878-04	\N	2026-11-18 07:24:49.879322-04
df0dfce6-b683-4c3c-8b12-17d54d4d90f3	2	60e7a8b73df93a2024ca6f353eb489284e69debdfe3b9ac3dbe4ae7eb2824fcf	2026-12-18 07:27:34.737-04	\N	2026-11-18 07:27:34.74436-04
d3a3eb8d-951c-48be-8185-4a61e2dd971d	2	2b06e24bf2b5d13051263910e82d76e093d13d731ad7722f04f7cb0ff06e4c43	2026-12-18 07:29:23.714-04	\N	2026-11-18 07:29:23.73003-04
8285e553-63ba-434e-9c04-fbe31107638c	2	e35d51a8e8b15685ff678920bcea44afb94461e4248abfcd6aeed89b726c4a91	2026-12-18 07:10:18.962-04	2026-11-18 07:32:51.281507-04	2026-11-18 07:10:18.96427-04
2f76d4b1-94d2-4dd9-afdd-2e8127dfb0f2	2	ec77051127bff80e6f3ba3cc4176cce10a032c07dd6bd2f96f0dd2604ece5551	2026-12-18 07:32:51.403-04	2026-11-18 07:48:16.965712-04	2026-11-18 07:32:51.40949-04
7a2fe6bd-2091-4180-87a5-843c434034a2	2	5ff7da1f1eb1ab2b0d702a0e79186ce373d6b5621bba8538efa61daf288d2d1c	2026-12-18 07:48:17.058-04	2026-11-18 09:06:28.836962-04	2026-11-18 07:48:17.0606-04
a27029ee-4103-434e-8bcf-cbe6e30c674f	2	c04990e8bc7cb97378c18ee94cd85a018af9aeab59d004c39009dfa3c93a024f	2026-12-18 09:06:29.165-04	2026-11-18 09:35:27.517157-04	2026-11-18 09:06:29.167267-04
5f2aca11-9814-4a14-a696-cabf258cfaae	2	7bcafa224fe7d0236e5914a268df04b1bff30b5d8b20a1acacc773812296480c	2026-12-18 09:48:15.437-04	\N	2026-11-18 09:48:15.438501-04
78949958-406e-41ce-a23c-a02eb2f29181	2	08d6276434ac8c5faef77ecc65b99ba5ad0457dd1e03836b3663665530483805	2026-12-18 09:35:27.593-04	2026-11-18 09:52:37.730605-04	2026-11-18 09:35:27.59386-04
9bb11a5c-e2ff-4adc-baa3-515b61de227f	2	3d15b569686e59318a130be410560ce834bc065cf5bc9cf32010af0c9afaa9fd	2026-12-18 09:52:37.782-04	2026-11-18 10:17:38.100233-04	2026-11-18 09:52:37.783713-04
42227e9b-7c88-4cab-96f5-7d5dfa63495a	2	51aeab487381032ac93f50593feb7b46236bdc25c6b55f6775cd59587a29ca46	2026-12-18 10:17:38.172-04	2026-11-18 10:36:42.634826-04	2026-11-18 10:17:38.173475-04
81c6b1a7-0c1a-4681-85c7-1276962e8c13	2	e9d3e9944c9a09e8368db39746a981a799fd483c910dee9fd22c19e56d06e078	2026-12-18 10:36:42.769-04	2026-11-18 10:51:54.314812-04	2026-11-18 10:36:42.770916-04
d960d4b4-77d2-4eb3-8f10-36d802d105aa	2	aa3ca84ee83e839b9af954cc72596fd1c4a31e090c32dc461c2dea71ddada5f3	2026-12-18 10:51:54.427-04	2026-11-18 11:06:55.014135-04	2026-11-18 10:51:54.428763-04
a223097a-e465-45d0-8407-3bd4f0820f31	2	7dc5c34adac4976b05876ac533addbf3b1584c0c17c6ccf8c45b2455d7edd9c1	2026-12-18 11:06:55.112-04	2026-11-18 11:26:08.835119-04	2026-11-18 11:06:55.110827-04
6f7ed02a-926c-42d4-89cc-6e7adba9cdd2	2	e23c26f6fd3cde00de37b3d7628dd032587d77210ad77a3bd888a6c77353061c	2026-12-18 11:26:08.923-04	2026-11-18 11:41:57.418785-04	2026-11-18 11:26:08.925212-04
e89fa857-c2b1-4a41-94ca-0d81edee88d5	2	6ed30371295ff6d613cfbafce0421242d4817c1ff66b0fd4b5b3f4f8401ca7d3	2026-12-18 11:41:57.55-04	2026-11-18 11:56:58.016214-04	2026-11-18 11:41:57.550826-04
7b80ffaf-8c4a-4cc1-a069-b5f183415b07	2	2b2bb38d47b6bc522a21ff48b732fc9903091d362280e65207d4a1cba4892846	2026-12-18 11:56:58.084-04	2026-11-18 12:15:07.990784-04	2026-11-18 11:56:58.086773-04
d8cc2014-b3e4-44fd-9781-b8b0c1a36861	2	7c9c4621fa4b2a6809507d14ab96b4f55b8749a97d5dfcb80bbd54083bfe6e9c	2026-12-18 12:15:08.094-04	2026-11-18 15:18:06.203012-04	2026-11-18 12:15:08.095035-04
c116bfff-2292-4117-968c-a29d22588f7f	2	342b13d4830fd879ab6b53be0c627bda73e925c1d37b11eb18841d2f64f937ee	2026-12-18 15:18:06.438-04	2026-11-18 15:33:09.956445-04	2026-11-18 15:18:06.442036-04
a14bbce3-47c5-4fda-a0d5-bf11566ed5bf	2	d148d05b43fe8e23ca2a4c23ce360885c23cb4c91cbbe9bcfca3f98c1beff15d	2026-12-18 15:33:10.033-04	2026-11-18 15:50:01.787498-04	2026-11-18 15:33:10.035659-04
dd1ec91c-4977-4e92-9d28-6d257fe448f7	2	b72a2f6a7fb63014b9db1c13a9d74adc889ece379f4bb18b81014dbeacbf4158	2026-12-18 15:50:01.906-04	2026-11-18 16:50:04.380887-04	2026-11-18 15:50:01.907706-04
7fe0accb-4560-47ef-b5f9-fd3c63fb7257	2	7b98fef959fdedc95b24e4aaa50f821d3830438a335e3fa4e48ef1fa983c4ce3	2026-12-18 16:50:04.466-04	2026-11-18 18:35:34.485759-04	2026-11-18 16:50:04.468686-04
412210f0-a60c-48b6-88c4-7fa3b508f283	2	9c06db862314a260ce6b6fcaf4554e4d841ba66ff916a71f85259199956d93fb	2026-12-18 18:35:34.573-04	2026-11-18 18:58:52.908859-04	2026-11-18 18:35:34.574869-04
0a6febb0-3eac-4816-a004-e21c1f68d3e7	2	9d747bfce89d21903f21a7506b6bd307a9efb0293afde785893a00633d09354d	2026-12-18 18:58:53.042-04	2026-11-18 19:28:53.052936-04	2026-11-18 18:58:53.0433-04
c64de449-c694-4787-96e2-e5bd783c023b	2	053b41525ea07d21e308fbc893ba18cc48032ddde6634036d9403f20e279488c	2026-12-18 19:28:53.142-04	2026-11-18 20:16:06.730693-04	2026-11-18 19:28:53.143292-04
18d73213-c4a4-4aea-84ce-f7aaec17fd34	2	759385751e34f12012bafd365dff8b24c691ec3584cd29d322a84428a6ff7d17	2026-12-18 20:16:06.833-04	2026-11-18 20:32:17.627474-04	2026-11-18 20:16:06.834026-04
30e9acc2-5dd6-478f-b38f-ef4347f7b151	2	9504cdbfe88f01df209b33c2275dfb51116d9c59901051339bc19c7f29f7fede	2026-12-18 20:32:17.788-04	2026-11-18 20:47:25.801313-04	2026-11-18 20:32:17.789549-04
1dea37e9-73d0-4884-a67a-ce7e7eb5219a	2	65af4fc7c8ae0110db034c27a55c6162700bb26803aa2eb98a788dce3789b996	2026-12-18 20:47:25.911-04	2026-11-18 21:18:53.50884-04	2026-11-18 20:47:25.912082-04
95a4d097-2794-4714-97c8-07584991c4a5	2	96e5be7b883b995c83210867a55ed89ffd3efb3b394040a79934f18c934d04cc	2026-12-18 21:18:53.613-04	2026-11-18 21:37:20.682886-04	2026-11-18 21:18:53.614789-04
fc31e417-90b7-42f1-98bc-0e373375bd1e	2	28d6e94c7ba99ece33c84a177c22b4e1b2e47f523d705c4793ead35127a68609	2026-12-18 21:37:20.793-04	2026-11-18 21:56:58.327335-04	2026-11-18 21:37:20.793968-04
bd7f1fc9-4e61-4b77-99a7-506f3dee1bbc	2	042136d056290dfcb50097bba80d52dadcdf8874b98d2121a1a9fdcf7198bc3f	2026-12-18 21:56:58.441-04	2026-11-18 22:16:07.262104-04	2026-11-18 21:56:58.443049-04
d5b29ed9-e3a8-4003-b0f6-504c8e7b82ac	2	1427eddcfc706ecb478eb328f7944dcd5a5e65844af7850c14bd1fcf114340d2	2026-12-18 22:16:07.42-04	2026-11-18 22:37:02.631538-04	2026-11-18 22:16:07.421175-04
1731d113-3843-464a-be5e-45b8c7e98540	2	668c2e73e3efecc256efb08809bc813f24c706a026be271a28f7fee108b2d3df	2026-12-18 22:37:02.739-04	2026-11-18 22:52:59.801895-04	2026-11-18 22:37:02.74123-04
d7fc228b-3321-49d2-b34f-893cb75cc96c	2	adb0df02f6d960e7c317fdd471af4a1ab22e0b59eee86ef37714329145d48bf4	2026-12-18 22:52:59.949-04	2026-11-18 22:53:05.172128-04	2026-11-18 22:52:59.949918-04
c3d4e013-de84-4322-a306-74cba5e2d48c	2	b82daa27e0ef41db61345edd38c4f7594847f7a711ca07c0adec93875decccfb	2026-12-18 22:53:05.389-04	2026-11-18 23:09:09.678782-04	2026-11-18 22:53:05.389978-04
ef364473-2b59-4084-a192-f703ff9a9ac1	2	9d7e2c3d4eb310b4bafa87a3b81cd60707841f1a40b1997e6961a95095f30be6	2026-12-18 23:09:09.799-04	\N	2026-11-18 23:09:09.801554-04
482e0100-eaa4-4a09-85ff-8e12c1256c77	2	f869d7959db090be767470929dd3b712f12a4ef010f1ab24151a353879ae6a10	2026-12-19 07:38:22.335-04	2026-11-19 10:06:05.896307-04	2026-11-19 07:38:22.337425-04
cf1a29aa-85c8-43dd-8505-bdf0b0ca87aa	2	c913d4486d73b62d3c142ad70a2e282b23e63eb8137abd949e7298dd0d346f7d	2026-12-19 10:06:05.977-04	2026-11-19 11:12:24.861792-04	2026-11-19 10:06:05.978334-04
c674a970-fd1b-4d7b-8fbf-65d03bfe28eb	2	52914533331a1b6c9d1fa46b66372a383c7e303389c38881a124f4dde4c1853a	2026-12-19 11:12:25.164-04	2026-11-19 11:28:56.971891-04	2026-11-19 11:12:25.16628-04
22ee120e-d02f-463e-a10b-19046f9bd97f	2	a097a424db9c37565191887ad96da9fe71353299d96b928782a65b06a2c0394b	2026-12-19 11:28:57.07-04	2026-11-19 14:35:05.926266-04	2026-11-19 11:28:57.071623-04
997dda3f-da80-4074-8ebc-74a577acd63a	2	fb326f285c1526225de2ab4a28608157aad075f67edd91a46e38b285d2d3e832	2026-12-19 14:35:06.05-04	2026-11-19 14:55:50.848953-04	2026-11-19 14:35:06.052409-04
c6b72ad8-891e-4a85-8a39-b141e221beda	2	11de41e8f79beeb74ac0979f4eb3313f469d174f6978263d8d64927e7e526ffb	2026-12-19 14:55:50.956-04	2026-11-19 15:12:51.858222-04	2026-11-19 14:55:50.956936-04
5302f06e-d5fb-4616-93cd-e2ffafcb2c56	2	93109abb1fa2288547a02a4302b8f89eabb01c750c5bf665d078d5e3f37ac25a	2026-12-19 15:12:52.015-04	2026-11-19 15:28:28.585705-04	2026-11-19 15:12:52.017538-04
2c8b116c-f92d-4b06-afc0-9bc09edf3aaf	2	cc5e5f83f4461d8adcba8060a2df47a64e62c8de0788624a0cbe12f7e47db0a6	2026-12-19 15:28:28.856-04	2026-11-19 16:03:14.924589-04	2026-11-19 15:28:28.860412-04
49c509e1-969a-4581-99a5-9b24958eaf9d	2	4c8d1bbb405fb0117aba1b43a3194e58cf4793f9597f303bc5deef0198958d28	2026-12-19 16:03:15.036-04	2026-11-19 16:43:35.635222-04	2026-11-19 16:03:15.043127-04
a2dce52f-1068-4a62-b814-f4c138de1ece	2	b27f5d66a0ea85a4225c9adbdf44743a17dfdf5928c738a5016cc8997bc7999d	2026-12-19 16:43:35.937-04	\N	2026-11-19 16:43:35.940136-04
14f02911-e1c9-42bf-bcc0-2da2f0abf4f8	2	6d0be7b38a8fbd58ff7e0ef2ad9b224b384b8cca8db759b191ba6cc07be2b2e9	2026-12-20 10:11:04.132-04	2026-11-20 10:13:44.410313-04	2026-11-20 10:11:04.134326-04
989b9fc6-4a5c-40ca-bbad-5a76767862dd	2	a638d96948846529764120a45cae775112897109bdad23107899c7e61edfe761	2026-12-20 10:13:44.883-04	2026-11-20 10:14:40.358914-04	2026-11-20 10:13:44.884988-04
9255b542-ebf9-4667-9f02-cce04b7a6415	2	d1f06f264bf647db2efa151d54d31042fe0ff69a44452f0e62ecc568894af317	2026-12-20 10:14:40.858-04	2026-11-20 10:32:17.23625-04	2026-11-20 10:14:40.858914-04
785f9887-60de-48cc-95cd-f8681a36f4d6	2	160aa5f63f96f93c1789af7b683bfc2ef2c772f56900d56b860f5a8f37381838	2026-12-20 10:32:17.496-04	2026-11-20 10:50:59.345927-04	2026-11-20 10:32:17.497731-04
c9df00d4-4f5d-4635-b922-19c679f1c64b	2	8a87c0f3b610fa1fedfb7213fffef1eab68f930943498db4142013fc1da02551	2026-12-20 10:50:59.464-04	2026-11-20 11:10:02.204351-04	2026-11-20 10:50:59.465999-04
9aece50b-a286-4e80-a616-112075e5cfeb	2	bec7a1fb3cb801750536b6059857c977221ccc906717ee934c7ccf3ddb44e5dc	2026-12-20 11:10:02.301-04	2026-11-20 11:26:59.423921-04	2026-11-20 11:10:02.309224-04
a9ad1454-6c40-429d-8633-4044fd596977	2	2ec9c1180105b9c917b2f0d2e87b0d51a7cda50b39bb2b60b65c546ab1da9768	2026-12-20 11:26:59.545-04	2026-11-20 11:42:03.354475-04	2026-11-20 11:26:59.546261-04
65b25871-e9dc-4aa2-9c1b-9a44fcf95195	2	274da2991480c74d6d180289cf06d13a0cda6f0066d29cd6483735f6869d655c	2026-12-20 11:42:03.457-04	\N	2026-11-20 11:42:03.458623-04
5995cb81-d79d-41bf-92e1-d18c3f4b4c7c	2	c32f15d76ee130604db35f6f0795d5afe6b854d21d25f1897c1fcfe943a9e25c	2026-12-20 11:51:05.956-04	\N	2026-11-20 11:51:05.957973-04
1bbe9f11-b795-4bd0-8129-96a6e244c4cf	2	031a5d8259504b8c1862dde8aaf9aa6945a81b8e272fac8b2eb0e41addf916a3	2026-12-20 12:02:26.983-04	2026-11-20 12:08:03.718822-04	2026-11-20 12:02:26.984311-04
47e29c27-2168-44e5-aedc-41e30ea58209	2	2c4d16d68111e60d5df739b50bc3eade402dc9463731840df40faec7546e8ef9	2026-12-20 12:08:04.101-04	\N	2026-11-20 12:08:04.107979-04
2ff4a9c2-dd62-4a24-a3d7-ac3c4bbc60d4	2	abeea427146ddebe80242beb526e83a80fcb314c7f9bbf383b14016544768ccf	2026-12-20 12:11:10.031-04	\N	2026-11-20 12:11:10.031936-04
bf1ba844-e2ac-4940-8ab4-881976140ca4	2	91d30ef8ca0496769a3731b17fe1bace140487abb821164051168a4d06e17e47	2026-12-20 12:16:00.286-04	2026-11-20 13:51:15.952623-04	2026-11-20 12:16:00.287843-04
df12c9c6-bb53-443c-9ebd-98fb21833d63	2	736d8eae5cbeaef6eb286eb624d1c1d60564712d1b3694cd6246eaf97c2fc892	2026-12-20 13:51:16.793-04	2026-11-20 13:51:33.664897-04	2026-11-20 13:51:16.796302-04
04c24c6a-c334-4e21-867d-72b08c1d5bdc	2	a0717e1492135e78325216bd756cea2587707b747cb94ff2c0757bafd61fdb4b	2026-12-20 13:51:34.345-04	\N	2026-11-20 13:51:34.346521-04
6f0e2c74-ed5f-42f7-8318-9b13c71c53b6	2	0636aeb115a8b36c2695a99f75ab75d37f8a345e053e55d70748d1d92611cb28	2026-12-20 18:01:25.307-04	2026-11-20 18:02:21.414714-04	2026-11-20 18:01:25.312056-04
13b42723-2285-45ce-82fc-7d6b3a7904d9	2	e069a7a14c490b41e512409d2c576a1c4812586d8d2e76f47d2c81fc3f9c64a7	2026-12-20 18:02:21.801-04	2026-11-20 18:02:28.089322-04	2026-11-20 18:02:21.802271-04
c62e6513-6a63-40fe-bfe3-52270948973d	2	2569fc26d1294d691f2a1f541f90ef5aaf80f7b0cf85e669d5f2d0ac992a30f5	2026-12-20 18:03:06.805-04	\N	2026-11-20 18:03:06.806367-04
2600ac74-4eba-496c-921e-f7f774ad98cd	2	02625d17e4f7aba932551c054cbf547cfdced4e52518a64ec314a9269fb331a6	2026-12-20 18:03:32.424-04	2026-11-20 18:06:36.381875-04	2026-11-20 18:03:32.426605-04
c442a84f-164b-4492-b069-0758affecca8	2	d14a1b38419a60628a4539ccc8196b583af6948204018b95c6a4f136999208f4	2026-12-20 18:06:36.782-04	2026-11-20 18:07:53.009046-04	2026-11-20 18:06:36.784174-04
e8be96a4-b793-497c-a3d0-6786040f5e0f	2	9935fbce633530064cc2efb94909a9f1431eded2ea6472a462f322c979f28395	2026-12-20 18:07:53.736-04	\N	2026-11-20 18:07:53.738426-04
8f9a760d-3843-4fb0-89b8-1449f5ee66c1	2	6c2dffb590fe291e0530bcc1e6e7dc9a01d5e87c8a10ba6112f9607d9cab6a70	2026-12-20 18:17:04.645-04	2026-11-20 18:20:03.174062-04	2026-11-20 18:17:04.646591-04
\.


--
-- TOC entry 5612 (class 0 OID 19409)
-- Dependencies: 243
-- Data for Name: tareas_seguimiento; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.tareas_seguimiento (tarea_id, oportunidad_id, responsable_id, tipo_actividad_id, descripcion, fecha_programada, estado_tarea_id, fecha_completada, interaccion_id, creado_por_usuario_id, fecha_creacion, fecha_actualizacion) FROM stdin;
1	1	2	41	Llamar para confirmar	2026-11-18 15:33:00-04	46	\N	\N	2	2026-11-18 15:33:10.04357-04	2026-11-18 15:33:10.04357-04
2	1	2	41	Llamar para confirmar	2026-11-18 15:33:00-04	48	\N	\N	2	2026-11-18 15:34:03.141448-04	2026-11-18 20:17:28.793269-04
3	1	2	41	Llamar para confirmar	2026-11-26 15:34:00-04	47	2026-11-18 20:17:40.076056-04	\N	2	2026-11-18 15:34:28.602508-04	2026-11-18 20:17:40.076056-04
\.


--
-- TOC entry 5636 (class 0 OID 19945)
-- Dependencies: 272
-- Data for Name: tokens_recuperacion_contrasena; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.tokens_recuperacion_contrasena (token_id, usuario_id, token_hash, expira_en, usado_en, creada_en) FROM stdin;
\.


--
-- TOC entry 5627 (class 0 OID 19710)
-- Dependencies: 258
-- Data for Name: trazabilidad_auditoria; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.trazabilidad_auditoria (auditoria_id, tabla_afectada, registro_id, usuario_id, accion, datos_anteriores, datos_nuevos, fecha_evento) FROM stdin;
1	usuarios	2	\N	INSERT	\N	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": null, "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-15T16:11:31.273079-04:00"}	2026-11-15 16:11:31.273079-04
2	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-16T10:29:50.30855-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-16T10:29:50.30855-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-16T11:49:43.827297-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-16T11:49:43.827297-04:00"}	2026-11-16 11:49:43.827297-04
3	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-16T11:49:43.827297-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-16T11:49:43.827297-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-16T15:22:54.550254-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-16T15:22:54.550254-04:00"}	2026-11-16 15:22:54.550254-04
4	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-16T15:22:54.550254-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-16T15:22:54.550254-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:12:14.115285-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:12:14.115285-04:00"}	2026-11-17 11:12:14.115285-04
5	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:12:14.115285-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:12:14.115285-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:29:53.208253-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:29:53.208253-04:00"}	2026-11-17 11:29:53.208253-04
6	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:29:53.208253-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:29:53.208253-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:30:32.320975-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:30:32.320975-04:00"}	2026-11-17 11:30:32.320975-04
7	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:30:32.320975-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:30:32.320975-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:31:15.669148-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:31:15.669148-04:00"}	2026-11-17 11:31:15.669148-04
8	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:31:15.669148-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:31:15.669148-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:31:36.426029-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:31:36.426029-04:00"}	2026-11-17 11:31:36.426029-04
9	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:31:36.426029-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:31:36.426029-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:32:39.000782-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:32:39.000782-04:00"}	2026-11-17 11:32:39.000782-04
10	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:32:39.000782-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:32:39.000782-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:33:22.838577-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:33:22.838577-04:00"}	2026-11-17 11:33:22.838577-04
11	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:33:22.838577-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:33:22.838577-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:46:25.759343-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:46:25.759343-04:00"}	2026-11-17 11:46:25.759343-04
12	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:46:25.759343-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:46:25.759343-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:59:09.491071-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:59:09.491071-04:00"}	2026-11-17 11:59:09.491071-04
13	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:59:09.491071-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:59:09.491071-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:59:50.215012-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:59:50.215012-04:00"}	2026-11-17 11:59:50.215012-04
14	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T11:59:50.215012-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T11:59:50.215012-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:03:20.688027-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:03:20.688027-04:00"}	2026-11-17 12:03:20.688027-04
15	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:03:20.688027-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:03:20.688027-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:05:01.763146-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:05:01.763146-04:00"}	2026-11-17 12:05:01.763146-04
16	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:05:01.763146-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:05:01.763146-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:08:34.811166-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:08:34.811166-04:00"}	2026-11-17 12:08:34.811166-04
17	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:08:34.811166-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:08:34.811166-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:08:50.70263-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:08:50.70263-04:00"}	2026-11-17 12:08:50.70263-04
18	contactos	1	2	INSERT	\N	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validaci�n", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	2026-11-17 12:08:50.936239-04
19	contactos	1	2	INSERT	\N	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validaci�n", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	2026-11-17 12:08:50.936239-04
20	oportunidades	1	2	INSERT	\N	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-17 12:08:50.936239-04
21	oportunidades	1	2	INSERT	\N	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-17 12:08:50.936239-04
22	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T12:08:50.70263-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T12:08:50.70263-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T15:48:19.553546-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T15:48:19.553546-04:00"}	2026-11-17 15:48:19.553546-04
23	oportunidades	1	2	UPDATE	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T15:49:10.062448-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-17 15:49:10.062448-04
24	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T15:48:19.553546-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T15:48:19.553546-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T16:12:07.302808-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T16:12:07.302808-04:00"}	2026-11-17 16:12:07.302808-04
25	oportunidades	1	2	UPDATE	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T15:49:10.062448-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 3, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-17T12:08:50.936239-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Prueba t�cnica de registro.", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-17T16:18:51.454579-04:00", "modalidad_interes_id": null, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-17 16:18:51.454579-04
26	contactos	1	\N	UPDATE	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validaci�n", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validación", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T16:22:35.899673-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	2026-11-17 16:22:35.899673-04
27	contactos	1	\N	UPDATE	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validaci�n", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T12:08:50.936239-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	{"notas": null, "correo": "validacion.registro.991@example.test", "empresa": null, "nombres": "Validación", "apellidos": "Sistema", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "+59170000991", "fecha_no_contactar": null, "celular_normalizado": "70000991", "documento_identidad": null, "fecha_actualizacion": "2026-11-17T16:22:35.899673-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-17T12:08:50.936239-04:00"}	2026-11-17 16:22:35.899673-04
28	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T16:12:07.302808-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T16:12:07.302808-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T16:58:55.391372-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T16:58:55.391372-04:00"}	2026-11-17 16:58:55.391372-04
29	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T16:58:55.391372-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T16:58:55.391372-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T17:55:22.188111-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T17:55:22.188111-04:00"}	2026-11-17 17:55:22.188111-04
30	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T17:55:22.188111-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T17:55:22.188111-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T18:11:19.042178-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T18:11:19.042178-04:00"}	2026-11-17 18:11:19.042178-04
31	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-17T18:11:19.042178-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-17T18:11:19.042178-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T05:26:54.981488-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T05:26:54.981488-04:00"}	2026-11-18 05:26:54.981488-04
32	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T05:26:54.981488-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T05:26:54.981488-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T05:46:17.795133-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T05:46:17.795133-04:00"}	2026-11-18 05:46:17.795133-04
33	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T05:46:17.795133-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T05:46:17.795133-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T06:06:15.425409-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T06:06:15.425409-04:00"}	2026-11-18 06:06:15.425409-04
34	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T06:06:15.425409-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T06:06:15.425409-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T06:37:44.778897-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T06:37:44.778897-04:00"}	2026-11-18 06:37:44.778897-04
35	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:16:19.934174-04
36	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:16:19.934174-04
37	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:16:19.934174-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:16:19.934174-04
38	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 1, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:16:19.934174-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:16:19.934174-04
39	oportunidades	2	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:17:18.440879-04:00", "motivo_detalle": null, "oportunidad_id": 2, "responsable_id": null, "consulta_inicial": "precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:17:18.440879-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:17:18.440879-04
40	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:17:18.440879-04:00", "motivo_detalle": null, "oportunidad_id": 2, "responsable_id": null, "consulta_inicial": "precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:17:18.440879-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:17:18.440879-04
41	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T06:37:44.778897-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T06:37:44.778897-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:18:38.587516-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:18:38.587516-04:00"}	2026-11-18 07:18:38.587516-04
42	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:18:38.587516-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:18:38.587516-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:24:49.728655-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:24:49.728655-04:00"}	2026-11-18 07:24:49.728655-04
43	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:24:49.728655-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:24:49.728655-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:27:34.59315-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:27:34.59315-04:00"}	2026-11-18 07:27:34.59315-04
44	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:27:34.59315-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:27:34.59315-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:29:23.581421-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:29:23.581421-04:00"}	2026-11-18 07:29:23.581421-04
45	contactos	1	2	UPDATE	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-18T07:33:13.257727-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:13.257727-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:33:13.257727-04
46	contactos	1	2	UPDATE	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:16:19.934174-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-18T07:33:13.257727-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:13.257727-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:33:13.257727-04
47	contactos	1	2	UPDATE	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-18T07:33:13.257727-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:13.257727-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:15.059493-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:33:15.059493-04
48	contactos	1	2	UPDATE	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-18T07:33:13.257727-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:13.257727-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:33:15.059493-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:16:19.934174-04:00"}	2026-11-18 07:33:15.059493-04
49	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:43:22.470687-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:43:22.470687-04:00"}	2026-11-18 07:43:22.470687-04
50	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:43:22.470687-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:43:22.470687-04:00"}	2026-11-18 07:43:22.470687-04
51	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:43:22.470687-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Pregunta por precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:43:22.470687-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:43:22.470687-04
52	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:43:22.470687-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Pregunta por precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:43:22.470687-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:43:22.470687-04
53	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:50:13.257253-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:50:13.257253-04:00"}	2026-11-18 07:50:13.257253-04
54	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": null, "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T07:50:13.257253-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T07:50:13.257253-04:00"}	2026-11-18 07:50:13.257253-04
55	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:50:13.257253-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:50:13.257253-04
56	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:50:13.257253-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 07:50:13.257253-04
83	contactos	3	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 3, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:19:30.864561-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:19:30.864561-04:00"}	2026-11-18 11:19:30.864561-04
57	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T07:50:13.257253-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:36:19.589908-04
58	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:36:19.589908-04
59	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:36:19.589908-04
60	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:36:19.589908-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:36:19.277-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:46:54.004251-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:46:53.714-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:46:54.004251-04
84	contactos	3	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 3, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:19:30.864561-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:19:30.864561-04:00"}	2026-11-18 11:19:30.864561-04
61	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:46:54.004251-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:46:53.714-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:46:54.004251-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:46:53.714-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:46:54.004251-04
62	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T07:29:23.581421-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T07:29:23.581421-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T09:48:15.356753-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T09:48:15.356753-04:00"}	2026-11-18 09:48:15.356753-04
63	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:46:54.004251-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:46:53.714-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:52:37.790143-04
64	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:52:37.790143-04
85	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 3, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:19:30.864561-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Interes en el diplomado", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:19:30.864561-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:19:30.864561-04
110	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-18T09:48:15.356753-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-18T09:48:15.356753-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-19T07:38:22.168953-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-19T07:38:22.168953-04:00"}	2026-11-19 07:38:22.168953-04
65	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:52:37.790143-04
66	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:52:37.790143-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:52:37.393-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:53:04.190039-04
67	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:53:04.190039-04
68	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 09:53:04.190039-04
69	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T09:53:04.190039-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T09:53:03.88-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:05:24.133069-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:05:23.747-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 10:05:24.133069-04
70	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:05:24.133069-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:05:23.747-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:05:24.133069-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:05:23.747-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 10:05:24.133069-04
71	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:05:24.133069-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:05:23.747-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:17:38.181187-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 10:17:38.181187-04
72	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:17:38.181187-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:17:38.181187-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 10:17:38.181187-04
73	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:17:38.181187-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:50:49.641635-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-20T10:50:00-04:00"}	2026-11-18 10:50:49.641635-04
74	tareas_seguimiento	1	2	INSERT	\N	{"tarea_id": 1, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T10:50:49.641635-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-20T10:50:00-04:00", "tipo_actividad_id": 42, "fecha_actualizacion": "2026-11-18T10:50:49.641635-04:00", "creado_por_usuario_id": 2}	2026-11-18 10:50:49.641635-04
75	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:50:49.641635-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-20T10:50:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:52:23.000825-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-20T10:50:00-04:00"}	2026-11-18 10:52:23.000825-04
76	tareas_seguimiento	2	2	INSERT	\N	{"tarea_id": 2, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T10:52:23.000825-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-25T14:00:00-04:00", "tipo_actividad_id": 42, "fecha_actualizacion": "2026-11-18T10:52:23.000825-04:00", "creado_por_usuario_id": 2}	2026-11-18 10:52:23.000825-04
77	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T10:52:23.000825-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-20T10:50:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T07:50:13.257253-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Precio y horarios", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:00:09.783191-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T09:36:19.277-04:00", "fecha_ultimo_contacto": "2026-11-18T10:17:37.77-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T13:00:00-04:00"}	2026-11-18 11:00:09.783191-04
78	tareas_seguimiento	3	2	INSERT	\N	{"tarea_id": 3, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T11:00:09.783191-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-18T13:00:00-04:00", "tipo_actividad_id": 42, "fecha_actualizacion": "2026-11-18T11:00:09.783191-04:00", "creado_por_usuario_id": 2}	2026-11-18 11:00:09.783191-04
86	oportunidades	3	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 3, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:19:30.864561-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Interes en el diplomado", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:19:30.864561-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:19:30.864561-04
87	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:26:45.462415-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:26:45.462415-04:00"}	2026-11-18 11:26:45.462415-04
88	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:26:45.462415-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:26:45.462415-04:00"}	2026-11-18 11:26:45.462415-04
89	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:26:45.462415-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Interesado", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:26:45.462415-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:26:45.462415-04
90	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:26:45.462415-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "Interesado", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:26:45.462415-04:00", "modalidad_interes_id": 49, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:26:45.462415-04
91	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-18 11:45:21.292362-04
92	contactos	1	2	INSERT	\N	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-18 11:45:21.292362-04
93	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:45:21.292362-04
94	oportunidades	1	2	INSERT	\N	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 11:45:21.292362-04
122	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:16:00.2466-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:16:00.2466-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:01:24.674669-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:01:24.674669-04:00"}	2026-11-20 18:01:24.674669-04
95	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": null, "fecha_ultimo_contacto": null, "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 15:32:44.555412-04
96	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 15:32:44.555412-04
97	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 19, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	2026-11-18 15:32:44.555412-04
98	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:32:44.555412-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": null}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:33:10.04357-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 15:33:10.04357-04
99	tareas_seguimiento	1	2	INSERT	\N	{"tarea_id": 1, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:33:10.04357-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-18T15:33:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T15:33:10.04357-04:00", "creado_por_usuario_id": 2}	2026-11-18 15:33:10.04357-04
100	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:33:10.04357-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:34:03.141448-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 15:34:03.141448-04
101	tareas_seguimiento	2	2	INSERT	\N	{"tarea_id": 2, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:03.141448-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-18T15:33:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T15:34:03.141448-04:00", "creado_por_usuario_id": 2}	2026-11-18 15:34:03.141448-04
102	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:34:03.141448-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:34:28.602508-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 15:34:28.602508-04
103	tareas_seguimiento	3	2	INSERT	\N	{"tarea_id": 3, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:28.602508-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-26T15:34:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T15:34:28.602508-04:00", "creado_por_usuario_id": 2}	2026-11-18 15:34:28.602508-04
104	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:34:28.602508-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:47:44.667217-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 15:47:44.667217-04
111	contactos	1	2	UPDATE	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-19T11:16:02.148739-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:02.148739-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-19 11:16:02.148739-04
105	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 20, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:34:28.602508-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:47:44.667217-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 15:47:44.667217-04
106	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T15:47:44.667217-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T20:17:28.793269-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 20:17:28.793269-04
107	tareas_seguimiento	2	2	UPDATE	{"tarea_id": 2, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:03.141448-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-18T15:33:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T15:34:03.141448-04:00", "creado_por_usuario_id": 2}	{"tarea_id": 2, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:03.141448-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 48, "fecha_completada": null, "fecha_programada": "2026-11-18T15:33:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T20:17:28.793269-04:00", "creado_por_usuario_id": 2}	2026-11-18 20:17:28.793269-04
108	oportunidades	1	2	UPDATE	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T20:17:28.793269-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	{"fuente_id": 7, "campana_id": null, "edicion_id": null, "utm_medium": null, "utm_source": null, "contacto_id": 1, "programa_id": 3, "utm_content": null, "esta_abierta": true, "fecha_cierre": null, "prioridad_id": 80, "utm_campaign": null, "fecha_creacion": "2026-11-18T11:45:21.292362-04:00", "motivo_detalle": null, "oportunidad_id": 1, "responsable_id": null, "consulta_inicial": "consulta inicial", "estado_cierre_id": 27, "estado_embudo_id": 21, "fecha_asignacion": null, "motivo_perdida_id": null, "fecha_actualizacion": "2026-11-18T20:17:40.076056-04:00", "modalidad_interes_id": 50, "creado_por_usuario_id": 2, "fecha_primer_contacto": "2026-11-18T15:32:44.153-04:00", "fecha_ultimo_contacto": "2026-11-18T15:32:44.153-04:00", "programa_alternativo_id": null, "referido_por_contacto_id": null, "fecha_proximo_seguimiento": "2026-11-18T15:33:00-04:00"}	2026-11-18 20:17:40.076056-04
109	tareas_seguimiento	3	2	UPDATE	{"tarea_id": 3, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:28.602508-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 46, "fecha_completada": null, "fecha_programada": "2026-11-26T15:34:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T15:34:28.602508-04:00", "creado_por_usuario_id": 2}	{"tarea_id": 3, "descripcion": "Llamar para confirmar", "fecha_creacion": "2026-11-18T15:34:28.602508-04:00", "interaccion_id": null, "oportunidad_id": 1, "responsable_id": 2, "estado_tarea_id": 47, "fecha_completada": "2026-11-18T20:17:40.076056-04:00", "fecha_programada": "2026-11-26T15:34:00-04:00", "tipo_actividad_id": 41, "fecha_actualizacion": "2026-11-18T20:17:40.076056-04:00", "creado_por_usuario_id": 2}	2026-11-18 20:17:40.076056-04
112	contactos	1	2	UPDATE	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-18T11:45:21.292362-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-19T11:16:02.148739-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:02.148739-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-19 11:16:02.148739-04
113	contactos	1	2	UPDATE	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-19T11:16:02.148739-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:02.148739-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:04.586931-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-19 11:16:04.586931-04
114	contactos	1	2	UPDATE	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": true, "celular_whatsapp": "7211214", "fecha_no_contactar": "2026-11-19T11:16:02.148739-04:00", "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:02.148739-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	{"notas": null, "ciudad": "Santa Cruz de la Sierra", "correo": "k.j.mendez@gmail.com", "empresa": null, "nombres": "Jimy", "apellidos": "Cespedes", "ciudad_id": null, "genero_id": null, "profesion": null, "contacto_id": 1, "no_contactar": false, "celular_whatsapp": "7211214", "fecha_no_contactar": null, "celular_normalizado": "7211214", "documento_identidad": null, "fecha_actualizacion": "2026-11-19T11:16:04.586931-04:00", "creado_por_usuario_id": 2, "fecha_primera_consulta": "2026-11-18T11:45:21.292362-04:00"}	2026-11-19 11:16:04.586931-04
115	postulaciones	1	2	INSERT	\N	{"edicion_id": 3, "observaciones": null, "fecha_revision": null, "oportunidad_id": 1, "postulacion_id": 1, "fecha_postulacion": "2026-11-19T16:43:36.005202-04:00", "fecha_autorizacion": null, "fecha_actualizacion": "2026-11-19T16:43:36.005202-04:00", "estado_postulacion_id": 52, "revisado_por_usuario_id": null, "autorizado_por_usuario_id": null}	2026-11-19 16:43:36.005202-04
116	postulaciones	1	2	INSERT	\N	{"edicion_id": 3, "observaciones": null, "fecha_revision": null, "oportunidad_id": 1, "postulacion_id": 1, "fecha_postulacion": "2026-11-19T16:43:36.005202-04:00", "fecha_autorizacion": null, "fecha_actualizacion": "2026-11-19T16:43:36.005202-04:00", "estado_postulacion_id": 52, "revisado_por_usuario_id": null, "autorizado_por_usuario_id": null}	2026-11-19 16:43:36.005202-04
117	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-19T07:38:22.168953-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-19T07:38:22.168953-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T10:11:03.858482-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T10:11:03.858482-04:00"}	2026-11-20 10:11:03.858482-04
118	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T10:11:03.858482-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T10:11:03.858482-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T11:51:05.921653-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T11:51:05.921653-04:00"}	2026-11-20 11:51:05.921653-04
119	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T11:51:05.921653-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T11:51:05.921653-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:02:26.790688-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:02:26.790688-04:00"}	2026-11-20 12:02:26.790688-04
120	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:02:26.790688-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:02:26.790688-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:11:09.793746-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:11:09.793746-04:00"}	2026-11-20 12:11:09.793746-04
121	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:11:09.793746-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:11:09.793746-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T12:16:00.2466-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T12:16:00.2466-04:00"}	2026-11-20 12:16:00.2466-04
123	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:01:24.674669-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:01:24.674669-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:03:06.066107-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:03:06.066107-04:00"}	2026-11-20 18:03:06.066107-04
124	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:03:06.066107-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:03:06.066107-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:03:31.615121-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:03:31.615121-04:00"}	2026-11-20 18:03:31.615121-04
125	usuarios	2	2	UPDATE	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:03:31.615121-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:03:31.615121-04:00"}	{"activo": true, "correo": "admin@crm.com", "rol_id": 90, "telefono": null, "usuario_id": 2, "ultimo_acceso": "2026-11-20T18:17:04.480398-04:00", "fecha_creacion": "2026-11-15T16:11:31.273079-04:00", "nombre_completo": "Admin CRM", "fecha_actualizacion": "2026-11-20T18:17:04.480398-04:00"}	2026-11-20 18:17:04.480398-04
\.


--
-- TOC entry 5594 (class 0 OID 19007)
-- Dependencies: 225
-- Data for Name: usuarios; Type: TABLE DATA; Schema: crm; Owner: postgres
--

COPY crm.usuarios (usuario_id, nombre_completo, correo, telefono, password_hash, rol_id, activo, ultimo_acceso, fecha_creacion, fecha_actualizacion) FROM stdin;
1	Administrador Postgrado	admin.postgrado@uagrm.edu.bo	\N	$2a$12$CAMBIAR_ESTE_HASH_ANTES_DE_PRODUCCION	90	t	\N	2026-11-15 11:19:41.917933-04	2026-11-15 11:19:41.917933-04
2	Admin CRM	admin@crm.com	\N	$2b$12$m7OIUSzFFEA6fLaC34Q7F.DIGjSFguhaBnD09jHthz4dtFyC0VgNC	90	t	2026-11-20 18:17:04.480398-04	2026-11-15 16:11:31.273079-04	2026-11-20 18:17:04.480398-04
\.


--
-- TOC entry 5629 (class 0 OID 19828)
-- Dependencies: 265
-- Data for Name: pgmigrations; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.pgmigrations (id, name, run_on) FROM stdin;
\.


--
-- TOC entry 5673 (class 0 OID 0)
-- Dependencies: 232
-- Name: campanas_campana_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.campanas_campana_id_seq', 3, true);


--
-- TOC entry 5674 (class 0 OID 0)
-- Dependencies: 222
-- Name: conceptos_concepto_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.conceptos_concepto_id_seq', 93, true);


--
-- TOC entry 5675 (class 0 OID 0)
-- Dependencies: 234
-- Name: contactos_contacto_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.contactos_contacto_id_seq', 1, true);


--
-- TOC entry 5676 (class 0 OID 0)
-- Dependencies: 250
-- Name: cuotas_cuota_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.cuotas_cuota_id_seq', 1, false);


--
-- TOC entry 5677 (class 0 OID 0)
-- Dependencies: 246
-- Name: documentos_postulacion_documento_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.documentos_postulacion_documento_id_seq', 1, false);


--
-- TOC entry 5678 (class 0 OID 0)
-- Dependencies: 252
-- Name: eventos_evento_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.eventos_evento_id_seq', 1, false);


--
-- TOC entry 5679 (class 0 OID 0)
-- Dependencies: 230
-- Name: fuentes_marketing_fuente_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.fuentes_marketing_fuente_id_seq', 9, true);


--
-- TOC entry 5680 (class 0 OID 0)
-- Dependencies: 240
-- Name: interacciones_interaccion_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.interacciones_interaccion_id_seq', 1, true);


--
-- TOC entry 5681 (class 0 OID 0)
-- Dependencies: 275
-- Name: lista_espera_edicion_espera_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.lista_espera_edicion_espera_id_seq', 1, false);


--
-- TOC entry 5682 (class 0 OID 0)
-- Dependencies: 248
-- Name: matriculas_matricula_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.matriculas_matricula_id_seq', 1, false);


--
-- TOC entry 5683 (class 0 OID 0)
-- Dependencies: 277
-- Name: movimientos_bancarios_movimiento_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.movimientos_bancarios_movimiento_id_seq', 1, false);


--
-- TOC entry 5684 (class 0 OID 0)
-- Dependencies: 268
-- Name: notificaciones_notificacion_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.notificaciones_notificacion_id_seq', 200, true);


--
-- TOC entry 5685 (class 0 OID 0)
-- Dependencies: 238
-- Name: oportunidad_historial_historial_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.oportunidad_historial_historial_id_seq', 3, true);


--
-- TOC entry 5686 (class 0 OID 0)
-- Dependencies: 236
-- Name: oportunidades_oportunidad_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.oportunidades_oportunidad_id_seq', 1, true);


--
-- TOC entry 5687 (class 0 OID 0)
-- Dependencies: 266
-- Name: pagos_cuota_pago_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.pagos_cuota_pago_id_seq', 1, false);


--
-- TOC entry 5688 (class 0 OID 0)
-- Dependencies: 244
-- Name: postulaciones_postulacion_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.postulaciones_postulacion_id_seq', 1, true);


--
-- TOC entry 5689 (class 0 OID 0)
-- Dependencies: 228
-- Name: programa_ediciones_edicion_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.programa_ediciones_edicion_id_seq', 3, true);


--
-- TOC entry 5690 (class 0 OID 0)
-- Dependencies: 226
-- Name: programas_academicos_programa_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.programas_academicos_programa_id_seq', 3, true);


--
-- TOC entry 5691 (class 0 OID 0)
-- Dependencies: 273
-- Name: requisitos_programa_requisito_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.requisitos_programa_requisito_id_seq', 1, false);


--
-- TOC entry 5692 (class 0 OID 0)
-- Dependencies: 255
-- Name: segmentos_guardados_segmento_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.segmentos_guardados_segmento_id_seq', 1, false);


--
-- TOC entry 5693 (class 0 OID 0)
-- Dependencies: 242
-- Name: tareas_seguimiento_tarea_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.tareas_seguimiento_tarea_id_seq', 3, true);


--
-- TOC entry 5694 (class 0 OID 0)
-- Dependencies: 257
-- Name: trazabilidad_auditoria_auditoria_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.trazabilidad_auditoria_auditoria_id_seq', 125, true);


--
-- TOC entry 5695 (class 0 OID 0)
-- Dependencies: 224
-- Name: usuarios_usuario_id_seq; Type: SEQUENCE SET; Schema: crm; Owner: postgres
--

SELECT pg_catalog.setval('crm.usuarios_usuario_id_seq', 2, true);


--
-- TOC entry 5696 (class 0 OID 0)
-- Dependencies: 264
-- Name: pgmigrations_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.pgmigrations_id_seq', 1, false);


--
-- TOC entry 5189 (class 2606 OID 19141)
-- Name: campanas campanas_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.campanas
    ADD CONSTRAINT campanas_pkey PRIMARY KEY (campana_id);


--
-- TOC entry 5159 (class 2606 OID 18969)
-- Name: catalogos catalogos_nombre_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.catalogos
    ADD CONSTRAINT catalogos_nombre_key UNIQUE (nombre);


--
-- TOC entry 5161 (class 2606 OID 18967)
-- Name: catalogos catalogos_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.catalogos
    ADD CONSTRAINT catalogos_pkey PRIMARY KEY (codigo);


--
-- TOC entry 5163 (class 2606 OID 18985)
-- Name: conceptos conceptos_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.conceptos
    ADD CONSTRAINT conceptos_pkey PRIMARY KEY (concepto_id);


--
-- TOC entry 5272 (class 2606 OID 19919)
-- Name: configuracion_sistema configuracion_sistema_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.configuracion_sistema
    ADD CONSTRAINT configuracion_sistema_pkey PRIMARY KEY (clave);


--
-- TOC entry 5194 (class 2606 OID 19177)
-- Name: contactos contactos_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.contactos
    ADD CONSTRAINT contactos_pkey PRIMARY KEY (contacto_id);


--
-- TOC entry 5244 (class 2606 OID 19621)
-- Name: cuotas cuotas_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.cuotas
    ADD CONSTRAINT cuotas_pkey PRIMARY KEY (cuota_id);


--
-- TOC entry 5233 (class 2606 OID 19517)
-- Name: documentos_postulacion documentos_postulacion_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion
    ADD CONSTRAINT documentos_postulacion_pkey PRIMARY KEY (documento_id);


--
-- TOC entry 5252 (class 2606 OID 19674)
-- Name: evento_participantes evento_participantes_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.evento_participantes
    ADD CONSTRAINT evento_participantes_pkey PRIMARY KEY (evento_id, contacto_id);


--
-- TOC entry 5249 (class 2606 OID 19649)
-- Name: eventos eventos_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.eventos
    ADD CONSTRAINT eventos_pkey PRIMARY KEY (evento_id);


--
-- TOC entry 5185 (class 2606 OID 19113)
-- Name: fuentes_marketing fuentes_marketing_nombre_fuente_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.fuentes_marketing
    ADD CONSTRAINT fuentes_marketing_nombre_fuente_key UNIQUE (nombre_fuente);


--
-- TOC entry 5187 (class 2606 OID 19111)
-- Name: fuentes_marketing fuentes_marketing_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.fuentes_marketing
    ADD CONSTRAINT fuentes_marketing_pkey PRIMARY KEY (fuente_id);


--
-- TOC entry 5220 (class 2606 OID 19385)
-- Name: interacciones interacciones_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones
    ADD CONSTRAINT interacciones_pkey PRIMARY KEY (interaccion_id);


--
-- TOC entry 5286 (class 2606 OID 20019)
-- Name: lista_espera_edicion lista_espera_edicion_edicion_id_posicion_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion
    ADD CONSTRAINT lista_espera_edicion_edicion_id_posicion_key UNIQUE (edicion_id, posicion);


--
-- TOC entry 5288 (class 2606 OID 20015)
-- Name: lista_espera_edicion lista_espera_edicion_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion
    ADD CONSTRAINT lista_espera_edicion_pkey PRIMARY KEY (espera_id);


--
-- TOC entry 5290 (class 2606 OID 20017)
-- Name: lista_espera_edicion lista_espera_edicion_postulacion_id_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion
    ADD CONSTRAINT lista_espera_edicion_postulacion_id_key UNIQUE (postulacion_id);


--
-- TOC entry 5240 (class 2606 OID 19565)
-- Name: matriculas matriculas_oportunidad_id_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_oportunidad_id_key UNIQUE (oportunidad_id);


--
-- TOC entry 5242 (class 2606 OID 19563)
-- Name: matriculas matriculas_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_pkey PRIMARY KEY (matricula_id);


--
-- TOC entry 5292 (class 2606 OID 20051)
-- Name: movimientos_bancarios movimientos_bancarios_conciliado_pago_id_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.movimientos_bancarios
    ADD CONSTRAINT movimientos_bancarios_conciliado_pago_id_key UNIQUE (conciliado_pago_id);


--
-- TOC entry 5294 (class 2606 OID 20049)
-- Name: movimientos_bancarios movimientos_bancarios_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.movimientos_bancarios
    ADD CONSTRAINT movimientos_bancarios_pkey PRIMARY KEY (movimiento_id);


--
-- TOC entry 5268 (class 2606 OID 19900)
-- Name: notificaciones notificaciones_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.notificaciones
    ADD CONSTRAINT notificaciones_pkey PRIMARY KEY (notificacion_id);


--
-- TOC entry 5270 (class 2606 OID 19902)
-- Name: notificaciones notificaciones_usuario_id_clave_deduplicacion_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.notificaciones
    ADD CONSTRAINT notificaciones_usuario_id_clave_deduplicacion_key UNIQUE (usuario_id, clave_deduplicacion);


--
-- TOC entry 5216 (class 2606 OID 19317)
-- Name: oportunidad_historial oportunidad_historial_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_pkey PRIMARY KEY (historial_id);


--
-- TOC entry 5211 (class 2606 OID 19221)
-- Name: oportunidades oportunidades_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_pkey PRIMARY KEY (oportunidad_id);


--
-- TOC entry 5265 (class 2606 OID 19853)
-- Name: pagos_cuota pagos_cuota_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.pagos_cuota
    ADD CONSTRAINT pagos_cuota_pkey PRIMARY KEY (pago_id);


--
-- TOC entry 5229 (class 2606 OID 19478)
-- Name: postulaciones postulaciones_oportunidad_id_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_oportunidad_id_key UNIQUE (oportunidad_id);


--
-- TOC entry 5231 (class 2606 OID 19476)
-- Name: postulaciones postulaciones_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_pkey PRIMARY KEY (postulacion_id);


--
-- TOC entry 5179 (class 2606 OID 19087)
-- Name: programa_ediciones programa_ediciones_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programa_ediciones
    ADD CONSTRAINT programa_ediciones_pkey PRIMARY KEY (edicion_id);


--
-- TOC entry 5173 (class 2606 OID 19052)
-- Name: programas_academicos programas_academicos_codigo_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos
    ADD CONSTRAINT programas_academicos_codigo_key UNIQUE (codigo);


--
-- TOC entry 5175 (class 2606 OID 19050)
-- Name: programas_academicos programas_academicos_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos
    ADD CONSTRAINT programas_academicos_pkey PRIMARY KEY (programa_id);


--
-- TOC entry 5282 (class 2606 OID 19985)
-- Name: requisitos_programa requisitos_programa_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.requisitos_programa
    ADD CONSTRAINT requisitos_programa_pkey PRIMARY KEY (requisito_id);


--
-- TOC entry 5284 (class 2606 OID 19987)
-- Name: requisitos_programa requisitos_programa_programa_id_tipo_documento_id_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.requisitos_programa
    ADD CONSTRAINT requisitos_programa_programa_id_tipo_documento_id_key UNIQUE (programa_id, tipo_documento_id);


--
-- TOC entry 5255 (class 2606 OID 19703)
-- Name: segmentos_guardados segmentos_guardados_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.segmentos_guardados
    ADD CONSTRAINT segmentos_guardados_pkey PRIMARY KEY (segmento_id);


--
-- TOC entry 5274 (class 2606 OID 19937)
-- Name: sesiones_usuario sesiones_usuario_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.sesiones_usuario
    ADD CONSTRAINT sesiones_usuario_pkey PRIMARY KEY (sesion_id);


--
-- TOC entry 5276 (class 2606 OID 19939)
-- Name: sesiones_usuario sesiones_usuario_refresh_token_hash_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.sesiones_usuario
    ADD CONSTRAINT sesiones_usuario_refresh_token_hash_key UNIQUE (refresh_token_hash);


--
-- TOC entry 5225 (class 2606 OID 19426)
-- Name: tareas_seguimiento tareas_seguimiento_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_pkey PRIMARY KEY (tarea_id);


--
-- TOC entry 5278 (class 2606 OID 19957)
-- Name: tokens_recuperacion_contrasena tokens_recuperacion_contrasena_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tokens_recuperacion_contrasena
    ADD CONSTRAINT tokens_recuperacion_contrasena_pkey PRIMARY KEY (token_id);


--
-- TOC entry 5280 (class 2606 OID 19959)
-- Name: tokens_recuperacion_contrasena tokens_recuperacion_contrasena_token_hash_key; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tokens_recuperacion_contrasena
    ADD CONSTRAINT tokens_recuperacion_contrasena_token_hash_key UNIQUE (token_hash);


--
-- TOC entry 5260 (class 2606 OID 19724)
-- Name: trazabilidad_auditoria trazabilidad_auditoria_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.trazabilidad_auditoria
    ADD CONSTRAINT trazabilidad_auditoria_pkey PRIMARY KEY (auditoria_id);


--
-- TOC entry 5191 (class 2606 OID 19143)
-- Name: campanas uk_campana; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.campanas
    ADD CONSTRAINT uk_campana UNIQUE (fuente_id, nombre);


--
-- TOC entry 5165 (class 2606 OID 18989)
-- Name: conceptos uk_conceptos_codigo_clave; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.conceptos
    ADD CONSTRAINT uk_conceptos_codigo_clave UNIQUE (codigo, clave);


--
-- TOC entry 5167 (class 2606 OID 18987)
-- Name: conceptos uk_conceptos_codigo_secuencia; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.conceptos
    ADD CONSTRAINT uk_conceptos_codigo_secuencia UNIQUE (codigo, secuencia);


--
-- TOC entry 5247 (class 2606 OID 19623)
-- Name: cuotas uk_cuota; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.cuotas
    ADD CONSTRAINT uk_cuota UNIQUE (matricula_id, nro_cuota);


--
-- TOC entry 5235 (class 2606 OID 19519)
-- Name: documentos_postulacion uk_documento_tipo; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion
    ADD CONSTRAINT uk_documento_tipo UNIQUE (postulacion_id, tipo_documento_id);


--
-- TOC entry 5181 (class 2606 OID 19091)
-- Name: programa_ediciones uk_edicion_con_programa; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programa_ediciones
    ADD CONSTRAINT uk_edicion_con_programa UNIQUE (edicion_id, programa_id);


--
-- TOC entry 5183 (class 2606 OID 19089)
-- Name: programa_ediciones uk_edicion_programa_codigo; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programa_ediciones
    ADD CONSTRAINT uk_edicion_programa_codigo UNIQUE (programa_id, codigo_edicion);


--
-- TOC entry 5177 (class 2606 OID 19054)
-- Name: programas_academicos uk_programa_nombre; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos
    ADD CONSTRAINT uk_programa_nombre UNIQUE (nombre_programa);


--
-- TOC entry 5170 (class 2606 OID 19025)
-- Name: usuarios usuarios_pkey; Type: CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.usuarios
    ADD CONSTRAINT usuarios_pkey PRIMARY KEY (usuario_id);


--
-- TOC entry 5262 (class 2606 OID 19836)
-- Name: pgmigrations pgmigrations_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.pgmigrations
    ADD CONSTRAINT pgmigrations_pkey PRIMARY KEY (id);


--
-- TOC entry 5256 (class 1259 OID 19731)
-- Name: idx_auditoria_fecha; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_auditoria_fecha ON crm.trazabilidad_auditoria USING btree (fecha_evento);


--
-- TOC entry 5257 (class 1259 OID 19730)
-- Name: idx_auditoria_registro; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_auditoria_registro ON crm.trazabilidad_auditoria USING btree (tabla_afectada, registro_id);


--
-- TOC entry 5258 (class 1259 OID 19732)
-- Name: idx_auditoria_usuario; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_auditoria_usuario ON crm.trazabilidad_auditoria USING btree (usuario_id);


--
-- TOC entry 5195 (class 1259 OID 19197)
-- Name: idx_contactos_ciudad; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_contactos_ciudad ON crm.contactos USING btree (ciudad_id);


--
-- TOC entry 5196 (class 1259 OID 19195)
-- Name: idx_contactos_documento; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_contactos_documento ON crm.contactos USING btree (documento_identidad) WHERE (documento_identidad IS NOT NULL);


--
-- TOC entry 5197 (class 1259 OID 19196)
-- Name: idx_contactos_nombre_trgm; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_contactos_nombre_trgm ON crm.contactos USING gin (lower((((nombres)::text || ' '::text) || (apellidos)::text)) public.gin_trgm_ops);


--
-- TOC entry 5245 (class 1259 OID 19634)
-- Name: idx_cuotas_vencimiento; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_cuotas_vencimiento ON crm.cuotas USING btree (estado_cuota_id, fecha_vencimiento);


--
-- TOC entry 5253 (class 1259 OID 19685)
-- Name: idx_evento_part_contacto; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_evento_part_contacto ON crm.evento_participantes USING btree (contacto_id);


--
-- TOC entry 5250 (class 1259 OID 19665)
-- Name: idx_eventos_fecha; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_eventos_fecha ON crm.eventos USING btree (fecha_evento);


--
-- TOC entry 5213 (class 1259 OID 19364)
-- Name: idx_historial_etapa; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_historial_etapa ON crm.oportunidad_historial USING btree (estado_embudo_nuevo_id);


--
-- TOC entry 5214 (class 1259 OID 19363)
-- Name: idx_historial_oportunidad; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_historial_oportunidad ON crm.oportunidad_historial USING btree (oportunidad_id, fecha_evento);


--
-- TOC entry 5217 (class 1259 OID 19406)
-- Name: idx_interacciones_oportunidad; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_interacciones_oportunidad ON crm.interacciones USING btree (oportunidad_id, fecha_interaccion DESC);


--
-- TOC entry 5218 (class 1259 OID 19407)
-- Name: idx_interacciones_usuario; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_interacciones_usuario ON crm.interacciones USING btree (usuario_id, fecha_interaccion);


--
-- TOC entry 5236 (class 1259 OID 19597)
-- Name: idx_matriculas_contacto; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_matriculas_contacto ON crm.matriculas USING btree (contacto_id);


--
-- TOC entry 5237 (class 1259 OID 19596)
-- Name: idx_matriculas_edicion; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_matriculas_edicion ON crm.matriculas USING btree (edicion_id);


--
-- TOC entry 5238 (class 1259 OID 19598)
-- Name: idx_matriculas_fecha; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_matriculas_fecha ON crm.matriculas USING btree (fecha_matricula);


--
-- TOC entry 5266 (class 1259 OID 19908)
-- Name: idx_notificaciones_usuario_pendientes; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_notificaciones_usuario_pendientes ON crm.notificaciones USING btree (usuario_id, creada_en DESC) WHERE (leida_en IS NULL);


--
-- TOC entry 5200 (class 1259 OID 19296)
-- Name: idx_oportunidades_cierre; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_cierre ON crm.oportunidades USING btree (estado_cierre_id);


--
-- TOC entry 5201 (class 1259 OID 19293)
-- Name: idx_oportunidades_contacto; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_contacto ON crm.oportunidades USING btree (contacto_id);


--
-- TOC entry 5202 (class 1259 OID 19299)
-- Name: idx_oportunidades_creacion; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_creacion ON crm.oportunidades USING btree (fecha_creacion);


--
-- TOC entry 5203 (class 1259 OID 19295)
-- Name: idx_oportunidades_estado; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_estado ON crm.oportunidades USING btree (estado_embudo_id) WHERE esta_abierta;


--
-- TOC entry 5204 (class 1259 OID 19298)
-- Name: idx_oportunidades_fuente; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_fuente ON crm.oportunidades USING btree (fuente_id, campana_id);


--
-- TOC entry 5205 (class 1259 OID 19294)
-- Name: idx_oportunidades_programa; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_programa ON crm.oportunidades USING btree (programa_id, fecha_creacion);


--
-- TOC entry 5206 (class 1259 OID 19302)
-- Name: idx_oportunidades_proximo; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_proximo ON crm.oportunidades USING btree (fecha_proximo_seguimiento) WHERE esta_abierta;


--
-- TOC entry 5207 (class 1259 OID 19297)
-- Name: idx_oportunidades_responsable; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_responsable ON crm.oportunidades USING btree (responsable_id, esta_abierta);


--
-- TOC entry 5208 (class 1259 OID 19300)
-- Name: idx_oportunidades_sin_asignar; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_sin_asignar ON crm.oportunidades USING btree (fecha_creacion) WHERE (esta_abierta AND (responsable_id IS NULL));


--
-- TOC entry 5209 (class 1259 OID 19301)
-- Name: idx_oportunidades_sin_contacto; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_oportunidades_sin_contacto ON crm.oportunidades USING btree (fecha_creacion) WHERE (esta_abierta AND (fecha_primer_contacto IS NULL));


--
-- TOC entry 5263 (class 1259 OID 19864)
-- Name: idx_pagos_cuota_fecha; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_pagos_cuota_fecha ON crm.pagos_cuota USING btree (cuota_id, fecha_pago DESC);


--
-- TOC entry 5226 (class 1259 OID 19500)
-- Name: idx_postulaciones_edicion; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_postulaciones_edicion ON crm.postulaciones USING btree (edicion_id);


--
-- TOC entry 5227 (class 1259 OID 19499)
-- Name: idx_postulaciones_estado; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_postulaciones_estado ON crm.postulaciones USING btree (estado_postulacion_id);


--
-- TOC entry 5171 (class 1259 OID 19065)
-- Name: idx_programas_tipo; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_programas_tipo ON crm.programas_academicos USING btree (tipo_programa_id);


--
-- TOC entry 5221 (class 1259 OID 19458)
-- Name: idx_tareas_agenda; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_tareas_agenda ON crm.tareas_seguimiento USING btree (responsable_id, estado_tarea_id, fecha_programada);


--
-- TOC entry 5222 (class 1259 OID 19459)
-- Name: idx_tareas_estado_fecha; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_tareas_estado_fecha ON crm.tareas_seguimiento USING btree (estado_tarea_id, fecha_programada);


--
-- TOC entry 5223 (class 1259 OID 19457)
-- Name: idx_tareas_oportunidad; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE INDEX idx_tareas_oportunidad ON crm.tareas_seguimiento USING btree (oportunidad_id);


--
-- TOC entry 5192 (class 1259 OID 19154)
-- Name: uk_campanas_utm; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE UNIQUE INDEX uk_campanas_utm ON crm.campanas USING btree (lower((utm_campaign)::text)) WHERE (utm_campaign IS NOT NULL);


--
-- TOC entry 5198 (class 1259 OID 19193)
-- Name: uk_contactos_celular; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE UNIQUE INDEX uk_contactos_celular ON crm.contactos USING btree (celular_normalizado);


--
-- TOC entry 5199 (class 1259 OID 19194)
-- Name: uk_contactos_correo; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE UNIQUE INDEX uk_contactos_correo ON crm.contactos USING btree (lower((correo)::text)) WHERE (correo IS NOT NULL);


--
-- TOC entry 5212 (class 1259 OID 19292)
-- Name: uk_oportunidad_abierta; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE UNIQUE INDEX uk_oportunidad_abierta ON crm.oportunidades USING btree (contacto_id, programa_id) WHERE esta_abierta;


--
-- TOC entry 5168 (class 1259 OID 19031)
-- Name: uk_usuarios_correo; Type: INDEX; Schema: crm; Owner: postgres
--

CREATE UNIQUE INDEX uk_usuarios_correo ON crm.usuarios USING btree (lower((correo)::text));


--
-- TOC entry 5427 (class 2620 OID 19767)
-- Name: cuotas trg_01_defaults; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_01_defaults BEFORE INSERT ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.trg_default_concepto('estado_cuota_id:12:PENDIENTE');


--
-- TOC entry 5421 (class 2620 OID 19764)
-- Name: matriculas trg_01_defaults; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_01_defaults BEFORE INSERT ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.trg_default_concepto('estado_matricula_id:17:ACTIVA');


--
-- TOC entry 5396 (class 2620 OID 19747)
-- Name: oportunidades trg_01_defaults; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_01_defaults BEFORE INSERT ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.trg_default_concepto('estado_embudo_id:4:NUEVO', 'estado_cierre_id:5:ACTIVO', 'prioridad_id:15:MEDIA');


--
-- TOC entry 5413 (class 2620 OID 19760)
-- Name: postulaciones trg_01_defaults; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_01_defaults BEFORE INSERT ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.trg_default_concepto('estado_postulacion_id:10:EN_REVISION');


--
-- TOC entry 5407 (class 2620 OID 19756)
-- Name: tareas_seguimiento trg_01_defaults; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_01_defaults BEFORE INSERT ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.trg_default_concepto('estado_tarea_id:8:PENDIENTE');


--
-- TOC entry 5392 (class 2620 OID 19746)
-- Name: contactos trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.contactos FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('ciudad_id:1', 'genero_id:2');


--
-- TOC entry 5428 (class 2620 OID 19768)
-- Name: cuotas trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('estado_cuota_id:12');


--
-- TOC entry 5419 (class 2620 OID 19763)
-- Name: documentos_postulacion trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.documentos_postulacion FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_documento_id:11');


--
-- TOC entry 5433 (class 2620 OID 19770)
-- Name: eventos trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.eventos FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_evento_id:13');


--
-- TOC entry 5386 (class 2620 OID 19745)
-- Name: fuentes_marketing trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.fuentes_marketing FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_fuente_id:14');


--
-- TOC entry 5404 (class 2620 OID 19754)
-- Name: interacciones trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT ON crm.interacciones FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_actividad_id:7', 'resultado_id:16');


--
-- TOC entry 5422 (class 2620 OID 19765)
-- Name: matriculas trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('estado_matricula_id:17');


--
-- TOC entry 5397 (class 2620 OID 19748)
-- Name: oportunidades trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('modalidad_interes_id:9', 'prioridad_id:15', 'estado_embudo_id:4', 'estado_cierre_id:5', 'motivo_perdida_id:6');


--
-- TOC entry 5414 (class 2620 OID 19761)
-- Name: postulaciones trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('estado_postulacion_id:10');


--
-- TOC entry 5381 (class 2620 OID 19744)
-- Name: programas_academicos trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.programas_academicos FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_programa_id:3', 'modalidad_id:9');


--
-- TOC entry 5408 (class 2620 OID 19757)
-- Name: tareas_seguimiento trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('tipo_actividad_id:7', 'estado_tarea_id:8');


--
-- TOC entry 5377 (class 2620 OID 19743)
-- Name: usuarios trg_02_validar; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON crm.usuarios FOR EACH ROW EXECUTE FUNCTION crm.trg_validar_catalogos('rol_id:99');


--
-- TOC entry 5429 (class 2620 OID 19769)
-- Name: cuotas trg_03_reglas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_03_reglas BEFORE INSERT OR UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.trg_cuotas_reglas();


--
-- TOC entry 5398 (class 2620 OID 19749)
-- Name: oportunidades trg_03_reglas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_03_reglas BEFORE INSERT OR UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.trg_oportunidades_reglas();


--
-- TOC entry 5415 (class 2620 OID 19762)
-- Name: postulaciones trg_03_reglas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_03_reglas BEFORE INSERT OR UPDATE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.trg_postulaciones_reglas();


--
-- TOC entry 5409 (class 2620 OID 19758)
-- Name: tareas_seguimiento trg_03_reglas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_03_reglas BEFORE INSERT OR UPDATE ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.trg_tareas_reglas();


--
-- TOC entry 5389 (class 2620 OID 19805)
-- Name: campanas trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.campanas FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5393 (class 2620 OID 19806)
-- Name: contactos trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.contactos FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5430 (class 2620 OID 19811)
-- Name: cuotas trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5387 (class 2620 OID 19804)
-- Name: fuentes_marketing trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.fuentes_marketing FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5423 (class 2620 OID 19810)
-- Name: matriculas trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5399 (class 2620 OID 19807)
-- Name: oportunidades trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5416 (class 2620 OID 19809)
-- Name: postulaciones trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5384 (class 2620 OID 19803)
-- Name: programa_ediciones trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.programa_ediciones FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5382 (class 2620 OID 19802)
-- Name: programas_academicos trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.programas_academicos FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5410 (class 2620 OID 19808)
-- Name: tareas_seguimiento trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5378 (class 2620 OID 19801)
-- Name: usuarios trg_04_updated; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_04_updated BEFORE UPDATE ON crm.usuarios FOR EACH ROW EXECUTE FUNCTION crm.trg_set_updated_at();


--
-- TOC entry 5400 (class 2620 OID 19750)
-- Name: oportunidades trg_05_historial; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_05_historial AFTER INSERT OR UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.trg_oportunidades_historial();


--
-- TOC entry 5405 (class 2620 OID 19755)
-- Name: interacciones trg_05_sync; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_05_sync AFTER INSERT ON crm.interacciones FOR EACH ROW EXECUTE FUNCTION crm.trg_interacciones_sync_oportunidad();


--
-- TOC entry 5424 (class 2620 OID 19766)
-- Name: matriculas trg_05_sync; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_05_sync AFTER INSERT ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.trg_matriculas_sync_oportunidad();


--
-- TOC entry 5411 (class 2620 OID 19759)
-- Name: tareas_seguimiento trg_05_sync; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_05_sync AFTER INSERT OR DELETE OR UPDATE ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.trg_tareas_sync_oportunidad();


--
-- TOC entry 5390 (class 2620 OID 19817)
-- Name: campanas trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.campanas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('campana_id');


--
-- TOC entry 5375 (class 2620 OID 19812)
-- Name: conceptos trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.conceptos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('concepto_id');


--
-- TOC entry 5394 (class 2620 OID 19818)
-- Name: contactos trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.contactos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('contacto_id');


--
-- TOC entry 5431 (class 2620 OID 19824)
-- Name: cuotas trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('cuota_id');


--
-- TOC entry 5420 (class 2620 OID 19822)
-- Name: documentos_postulacion trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.documentos_postulacion FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('documento_id');


--
-- TOC entry 5434 (class 2620 OID 19825)
-- Name: eventos trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.eventos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('evento_id');


--
-- TOC entry 5388 (class 2620 OID 19816)
-- Name: fuentes_marketing trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.fuentes_marketing FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('fuente_id');


--
-- TOC entry 5425 (class 2620 OID 19823)
-- Name: matriculas trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('matricula_id');


--
-- TOC entry 5401 (class 2620 OID 19819)
-- Name: oportunidades trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('oportunidad_id');


--
-- TOC entry 5417 (class 2620 OID 19821)
-- Name: postulaciones trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('postulacion_id');


--
-- TOC entry 5385 (class 2620 OID 19815)
-- Name: programa_ediciones trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.programa_ediciones FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('edicion_id');


--
-- TOC entry 5383 (class 2620 OID 19814)
-- Name: programas_academicos trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.programas_academicos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('programa_id');


--
-- TOC entry 5412 (class 2620 OID 19820)
-- Name: tareas_seguimiento trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.tareas_seguimiento FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('tarea_id');


--
-- TOC entry 5379 (class 2620 OID 19813)
-- Name: usuarios trg_99_auditoria; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_99_auditoria AFTER INSERT OR DELETE OR UPDATE ON crm.usuarios FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar('usuario_id');


--
-- TOC entry 5391 (class 2620 OID 19878)
-- Name: campanas trg_auditar_campanas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_campanas AFTER INSERT OR DELETE OR UPDATE ON crm.campanas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5395 (class 2620 OID 19875)
-- Name: contactos trg_auditar_contactos; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_contactos AFTER INSERT OR DELETE OR UPDATE ON crm.contactos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5432 (class 2620 OID 19881)
-- Name: cuotas trg_auditar_cuotas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_cuotas AFTER INSERT OR DELETE OR UPDATE ON crm.cuotas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5435 (class 2620 OID 19883)
-- Name: eventos trg_auditar_eventos; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_eventos AFTER INSERT OR DELETE OR UPDATE ON crm.eventos FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5426 (class 2620 OID 19880)
-- Name: matriculas trg_auditar_matriculas; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_matriculas AFTER INSERT OR DELETE OR UPDATE ON crm.matriculas FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5402 (class 2620 OID 19876)
-- Name: oportunidades trg_auditar_oportunidades; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_oportunidades AFTER INSERT OR DELETE OR UPDATE ON crm.oportunidades FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5437 (class 2620 OID 19882)
-- Name: pagos_cuota trg_auditar_pagos_cuota; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_pagos_cuota AFTER INSERT OR DELETE OR UPDATE ON crm.pagos_cuota FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5418 (class 2620 OID 19879)
-- Name: postulaciones trg_auditar_postulaciones; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_postulaciones AFTER INSERT OR DELETE OR UPDATE ON crm.postulaciones FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5380 (class 2620 OID 19877)
-- Name: usuarios trg_auditar_usuarios; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_auditar_usuarios AFTER INSERT OR DELETE OR UPDATE ON crm.usuarios FOR EACH ROW EXECUTE FUNCTION crm.fn_auditar_cambios();


--
-- TOC entry 5376 (class 2620 OID 19742)
-- Name: conceptos trg_conceptos_proteger; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_conceptos_proteger BEFORE DELETE OR UPDATE ON crm.conceptos FOR EACH ROW EXECUTE FUNCTION crm.trg_conceptos_proteger();


--
-- TOC entry 5406 (class 2620 OID 19752)
-- Name: interacciones trg_inmutable; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_inmutable BEFORE DELETE OR UPDATE ON crm.interacciones FOR EACH ROW EXECUTE FUNCTION crm.trg_inmutable();


--
-- TOC entry 5403 (class 2620 OID 19751)
-- Name: oportunidad_historial trg_inmutable; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_inmutable BEFORE DELETE OR UPDATE ON crm.oportunidad_historial FOR EACH ROW EXECUTE FUNCTION crm.trg_inmutable();


--
-- TOC entry 5436 (class 2620 OID 19753)
-- Name: trazabilidad_auditoria trg_inmutable; Type: TRIGGER; Schema: crm; Owner: postgres
--

CREATE TRIGGER trg_inmutable BEFORE DELETE OR UPDATE ON crm.trazabilidad_auditoria FOR EACH ROW EXECUTE FUNCTION crm.trg_inmutable();


--
-- TOC entry 5301 (class 2606 OID 19144)
-- Name: campanas campanas_fuente_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.campanas
    ADD CONSTRAINT campanas_fuente_id_fkey FOREIGN KEY (fuente_id) REFERENCES crm.fuentes_marketing(fuente_id);


--
-- TOC entry 5302 (class 2606 OID 19149)
-- Name: campanas campanas_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.campanas
    ADD CONSTRAINT campanas_programa_id_fkey FOREIGN KEY (programa_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5295 (class 2606 OID 18990)
-- Name: conceptos conceptos_codigo_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.conceptos
    ADD CONSTRAINT conceptos_codigo_fkey FOREIGN KEY (codigo) REFERENCES crm.catalogos(codigo);


--
-- TOC entry 5366 (class 2606 OID 19920)
-- Name: configuracion_sistema configuracion_sistema_actualizado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.configuracion_sistema
    ADD CONSTRAINT configuracion_sistema_actualizado_por_usuario_id_fkey FOREIGN KEY (actualizado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5303 (class 2606 OID 19183)
-- Name: contactos contactos_ciudad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.contactos
    ADD CONSTRAINT contactos_ciudad_id_fkey FOREIGN KEY (ciudad_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5304 (class 2606 OID 19188)
-- Name: contactos contactos_creado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.contactos
    ADD CONSTRAINT contactos_creado_por_usuario_id_fkey FOREIGN KEY (creado_por_usuario_id) REFERENCES crm.usuarios(usuario_id) ON DELETE SET NULL;


--
-- TOC entry 5305 (class 2606 OID 19178)
-- Name: contactos contactos_genero_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.contactos
    ADD CONSTRAINT contactos_genero_id_fkey FOREIGN KEY (genero_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5353 (class 2606 OID 19629)
-- Name: cuotas cuotas_estado_cuota_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.cuotas
    ADD CONSTRAINT cuotas_estado_cuota_id_fkey FOREIGN KEY (estado_cuota_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5354 (class 2606 OID 19624)
-- Name: cuotas cuotas_matricula_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.cuotas
    ADD CONSTRAINT cuotas_matricula_id_fkey FOREIGN KEY (matricula_id) REFERENCES crm.matriculas(matricula_id) ON DELETE CASCADE;


--
-- TOC entry 5344 (class 2606 OID 19520)
-- Name: documentos_postulacion documentos_postulacion_postulacion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion
    ADD CONSTRAINT documentos_postulacion_postulacion_id_fkey FOREIGN KEY (postulacion_id) REFERENCES crm.postulaciones(postulacion_id) ON DELETE CASCADE;


--
-- TOC entry 5345 (class 2606 OID 19525)
-- Name: documentos_postulacion documentos_postulacion_tipo_documento_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion
    ADD CONSTRAINT documentos_postulacion_tipo_documento_id_fkey FOREIGN KEY (tipo_documento_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5346 (class 2606 OID 19530)
-- Name: documentos_postulacion documentos_postulacion_verificado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.documentos_postulacion
    ADD CONSTRAINT documentos_postulacion_verificado_por_usuario_id_fkey FOREIGN KEY (verificado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5358 (class 2606 OID 19680)
-- Name: evento_participantes evento_participantes_contacto_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.evento_participantes
    ADD CONSTRAINT evento_participantes_contacto_id_fkey FOREIGN KEY (contacto_id) REFERENCES crm.contactos(contacto_id);


--
-- TOC entry 5359 (class 2606 OID 19675)
-- Name: evento_participantes evento_participantes_evento_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.evento_participantes
    ADD CONSTRAINT evento_participantes_evento_id_fkey FOREIGN KEY (evento_id) REFERENCES crm.eventos(evento_id) ON DELETE CASCADE;


--
-- TOC entry 5355 (class 2606 OID 19660)
-- Name: eventos eventos_campana_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.eventos
    ADD CONSTRAINT eventos_campana_id_fkey FOREIGN KEY (campana_id) REFERENCES crm.campanas(campana_id);


--
-- TOC entry 5356 (class 2606 OID 19655)
-- Name: eventos eventos_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.eventos
    ADD CONSTRAINT eventos_programa_id_fkey FOREIGN KEY (programa_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5357 (class 2606 OID 19650)
-- Name: eventos eventos_tipo_evento_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.eventos
    ADD CONSTRAINT eventos_tipo_evento_id_fkey FOREIGN KEY (tipo_evento_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5306 (class 2606 OID 19287)
-- Name: oportunidades fk_oportunidad_edicion; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT fk_oportunidad_edicion FOREIGN KEY (edicion_id, programa_id) REFERENCES crm.programa_ediciones(edicion_id, programa_id);


--
-- TOC entry 5300 (class 2606 OID 19114)
-- Name: fuentes_marketing fuentes_marketing_tipo_fuente_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.fuentes_marketing
    ADD CONSTRAINT fuentes_marketing_tipo_fuente_id_fkey FOREIGN KEY (tipo_fuente_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5329 (class 2606 OID 19386)
-- Name: interacciones interacciones_oportunidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones
    ADD CONSTRAINT interacciones_oportunidad_id_fkey FOREIGN KEY (oportunidad_id) REFERENCES crm.oportunidades(oportunidad_id) ON DELETE RESTRICT;


--
-- TOC entry 5330 (class 2606 OID 19401)
-- Name: interacciones interacciones_resultado_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones
    ADD CONSTRAINT interacciones_resultado_id_fkey FOREIGN KEY (resultado_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5331 (class 2606 OID 19396)
-- Name: interacciones interacciones_tipo_actividad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones
    ADD CONSTRAINT interacciones_tipo_actividad_id_fkey FOREIGN KEY (tipo_actividad_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5332 (class 2606 OID 19391)
-- Name: interacciones interacciones_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.interacciones
    ADD CONSTRAINT interacciones_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5371 (class 2606 OID 20020)
-- Name: lista_espera_edicion lista_espera_edicion_edicion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion
    ADD CONSTRAINT lista_espera_edicion_edicion_id_fkey FOREIGN KEY (edicion_id) REFERENCES crm.programa_ediciones(edicion_id);


--
-- TOC entry 5372 (class 2606 OID 20025)
-- Name: lista_espera_edicion lista_espera_edicion_postulacion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.lista_espera_edicion
    ADD CONSTRAINT lista_espera_edicion_postulacion_id_fkey FOREIGN KEY (postulacion_id) REFERENCES crm.postulaciones(postulacion_id);


--
-- TOC entry 5347 (class 2606 OID 19571)
-- Name: matriculas matriculas_contacto_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_contacto_id_fkey FOREIGN KEY (contacto_id) REFERENCES crm.contactos(contacto_id);


--
-- TOC entry 5348 (class 2606 OID 19576)
-- Name: matriculas matriculas_edicion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_edicion_id_fkey FOREIGN KEY (edicion_id) REFERENCES crm.programa_ediciones(edicion_id);


--
-- TOC entry 5349 (class 2606 OID 19586)
-- Name: matriculas matriculas_estado_matricula_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_estado_matricula_id_fkey FOREIGN KEY (estado_matricula_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5350 (class 2606 OID 19566)
-- Name: matriculas matriculas_oportunidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_oportunidad_id_fkey FOREIGN KEY (oportunidad_id) REFERENCES crm.oportunidades(oportunidad_id);


--
-- TOC entry 5351 (class 2606 OID 19581)
-- Name: matriculas matriculas_postulacion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_postulacion_id_fkey FOREIGN KEY (postulacion_id) REFERENCES crm.postulaciones(postulacion_id);


--
-- TOC entry 5352 (class 2606 OID 19591)
-- Name: matriculas matriculas_registrado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.matriculas
    ADD CONSTRAINT matriculas_registrado_por_usuario_id_fkey FOREIGN KEY (registrado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5373 (class 2606 OID 20052)
-- Name: movimientos_bancarios movimientos_bancarios_conciliado_pago_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.movimientos_bancarios
    ADD CONSTRAINT movimientos_bancarios_conciliado_pago_id_fkey FOREIGN KEY (conciliado_pago_id) REFERENCES crm.pagos_cuota(pago_id);


--
-- TOC entry 5374 (class 2606 OID 20057)
-- Name: movimientos_bancarios movimientos_bancarios_creado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.movimientos_bancarios
    ADD CONSTRAINT movimientos_bancarios_creado_por_usuario_id_fkey FOREIGN KEY (creado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5365 (class 2606 OID 19903)
-- Name: notificaciones notificaciones_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.notificaciones
    ADD CONSTRAINT notificaciones_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5320 (class 2606 OID 19333)
-- Name: oportunidad_historial oportunidad_historial_estado_cierre_anterior_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_estado_cierre_anterior_id_fkey FOREIGN KEY (estado_cierre_anterior_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5321 (class 2606 OID 19338)
-- Name: oportunidad_historial oportunidad_historial_estado_cierre_nuevo_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_estado_cierre_nuevo_id_fkey FOREIGN KEY (estado_cierre_nuevo_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5322 (class 2606 OID 19323)
-- Name: oportunidad_historial oportunidad_historial_estado_embudo_anterior_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_estado_embudo_anterior_id_fkey FOREIGN KEY (estado_embudo_anterior_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5323 (class 2606 OID 19328)
-- Name: oportunidad_historial oportunidad_historial_estado_embudo_nuevo_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_estado_embudo_nuevo_id_fkey FOREIGN KEY (estado_embudo_nuevo_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5324 (class 2606 OID 19353)
-- Name: oportunidad_historial oportunidad_historial_motivo_perdida_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_motivo_perdida_id_fkey FOREIGN KEY (motivo_perdida_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5325 (class 2606 OID 19318)
-- Name: oportunidad_historial oportunidad_historial_oportunidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_oportunidad_id_fkey FOREIGN KEY (oportunidad_id) REFERENCES crm.oportunidades(oportunidad_id) ON DELETE RESTRICT;


--
-- TOC entry 5326 (class 2606 OID 19343)
-- Name: oportunidad_historial oportunidad_historial_responsable_anterior_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_responsable_anterior_id_fkey FOREIGN KEY (responsable_anterior_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5327 (class 2606 OID 19348)
-- Name: oportunidad_historial oportunidad_historial_responsable_nuevo_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_responsable_nuevo_id_fkey FOREIGN KEY (responsable_nuevo_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5328 (class 2606 OID 19358)
-- Name: oportunidad_historial oportunidad_historial_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidad_historial
    ADD CONSTRAINT oportunidad_historial_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5307 (class 2606 OID 19247)
-- Name: oportunidades oportunidades_campana_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_campana_id_fkey FOREIGN KEY (campana_id) REFERENCES crm.campanas(campana_id);


--
-- TOC entry 5308 (class 2606 OID 19222)
-- Name: oportunidades oportunidades_contacto_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_contacto_id_fkey FOREIGN KEY (contacto_id) REFERENCES crm.contactos(contacto_id) ON DELETE RESTRICT;


--
-- TOC entry 5309 (class 2606 OID 19282)
-- Name: oportunidades oportunidades_creado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_creado_por_usuario_id_fkey FOREIGN KEY (creado_por_usuario_id) REFERENCES crm.usuarios(usuario_id) ON DELETE SET NULL;


--
-- TOC entry 5310 (class 2606 OID 19272)
-- Name: oportunidades oportunidades_estado_cierre_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_estado_cierre_id_fkey FOREIGN KEY (estado_cierre_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5311 (class 2606 OID 19267)
-- Name: oportunidades oportunidades_estado_embudo_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_estado_embudo_id_fkey FOREIGN KEY (estado_embudo_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5312 (class 2606 OID 19242)
-- Name: oportunidades oportunidades_fuente_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_fuente_id_fkey FOREIGN KEY (fuente_id) REFERENCES crm.fuentes_marketing(fuente_id);


--
-- TOC entry 5313 (class 2606 OID 19237)
-- Name: oportunidades oportunidades_modalidad_interes_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_modalidad_interes_id_fkey FOREIGN KEY (modalidad_interes_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5314 (class 2606 OID 19277)
-- Name: oportunidades oportunidades_motivo_perdida_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_motivo_perdida_id_fkey FOREIGN KEY (motivo_perdida_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5315 (class 2606 OID 19262)
-- Name: oportunidades oportunidades_prioridad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_prioridad_id_fkey FOREIGN KEY (prioridad_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5316 (class 2606 OID 19232)
-- Name: oportunidades oportunidades_programa_alternativo_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_programa_alternativo_id_fkey FOREIGN KEY (programa_alternativo_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5317 (class 2606 OID 19227)
-- Name: oportunidades oportunidades_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_programa_id_fkey FOREIGN KEY (programa_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5318 (class 2606 OID 19252)
-- Name: oportunidades oportunidades_referido_por_contacto_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_referido_por_contacto_id_fkey FOREIGN KEY (referido_por_contacto_id) REFERENCES crm.contactos(contacto_id);


--
-- TOC entry 5319 (class 2606 OID 19257)
-- Name: oportunidades oportunidades_responsable_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.oportunidades
    ADD CONSTRAINT oportunidades_responsable_id_fkey FOREIGN KEY (responsable_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5362 (class 2606 OID 20030)
-- Name: pagos_cuota pagos_cuota_anulado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.pagos_cuota
    ADD CONSTRAINT pagos_cuota_anulado_por_usuario_id_fkey FOREIGN KEY (anulado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5363 (class 2606 OID 19854)
-- Name: pagos_cuota pagos_cuota_cuota_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.pagos_cuota
    ADD CONSTRAINT pagos_cuota_cuota_id_fkey FOREIGN KEY (cuota_id) REFERENCES crm.cuotas(cuota_id);


--
-- TOC entry 5364 (class 2606 OID 19859)
-- Name: pagos_cuota pagos_cuota_registrado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.pagos_cuota
    ADD CONSTRAINT pagos_cuota_registrado_por_usuario_id_fkey FOREIGN KEY (registrado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5339 (class 2606 OID 19967)
-- Name: postulaciones postulaciones_autorizado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_autorizado_por_usuario_id_fkey FOREIGN KEY (autorizado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5340 (class 2606 OID 19484)
-- Name: postulaciones postulaciones_edicion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_edicion_id_fkey FOREIGN KEY (edicion_id) REFERENCES crm.programa_ediciones(edicion_id);


--
-- TOC entry 5341 (class 2606 OID 19489)
-- Name: postulaciones postulaciones_estado_postulacion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_estado_postulacion_id_fkey FOREIGN KEY (estado_postulacion_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5342 (class 2606 OID 19479)
-- Name: postulaciones postulaciones_oportunidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_oportunidad_id_fkey FOREIGN KEY (oportunidad_id) REFERENCES crm.oportunidades(oportunidad_id);


--
-- TOC entry 5343 (class 2606 OID 19494)
-- Name: postulaciones postulaciones_revisado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.postulaciones
    ADD CONSTRAINT postulaciones_revisado_por_usuario_id_fkey FOREIGN KEY (revisado_por_usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5299 (class 2606 OID 19092)
-- Name: programa_ediciones programa_ediciones_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programa_ediciones
    ADD CONSTRAINT programa_ediciones_programa_id_fkey FOREIGN KEY (programa_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5297 (class 2606 OID 19060)
-- Name: programas_academicos programas_academicos_modalidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos
    ADD CONSTRAINT programas_academicos_modalidad_id_fkey FOREIGN KEY (modalidad_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5298 (class 2606 OID 19055)
-- Name: programas_academicos programas_academicos_tipo_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.programas_academicos
    ADD CONSTRAINT programas_academicos_tipo_programa_id_fkey FOREIGN KEY (tipo_programa_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5369 (class 2606 OID 19988)
-- Name: requisitos_programa requisitos_programa_programa_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.requisitos_programa
    ADD CONSTRAINT requisitos_programa_programa_id_fkey FOREIGN KEY (programa_id) REFERENCES crm.programas_academicos(programa_id);


--
-- TOC entry 5370 (class 2606 OID 19993)
-- Name: requisitos_programa requisitos_programa_tipo_documento_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.requisitos_programa
    ADD CONSTRAINT requisitos_programa_tipo_documento_id_fkey FOREIGN KEY (tipo_documento_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5360 (class 2606 OID 19704)
-- Name: segmentos_guardados segmentos_guardados_creado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.segmentos_guardados
    ADD CONSTRAINT segmentos_guardados_creado_por_usuario_id_fkey FOREIGN KEY (creado_por_usuario_id) REFERENCES crm.usuarios(usuario_id) ON DELETE SET NULL;


--
-- TOC entry 5367 (class 2606 OID 19940)
-- Name: sesiones_usuario sesiones_usuario_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.sesiones_usuario
    ADD CONSTRAINT sesiones_usuario_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5333 (class 2606 OID 19452)
-- Name: tareas_seguimiento tareas_seguimiento_creado_por_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_creado_por_usuario_id_fkey FOREIGN KEY (creado_por_usuario_id) REFERENCES crm.usuarios(usuario_id) ON DELETE SET NULL;


--
-- TOC entry 5334 (class 2606 OID 19442)
-- Name: tareas_seguimiento tareas_seguimiento_estado_tarea_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_estado_tarea_id_fkey FOREIGN KEY (estado_tarea_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5335 (class 2606 OID 19447)
-- Name: tareas_seguimiento tareas_seguimiento_interaccion_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_interaccion_id_fkey FOREIGN KEY (interaccion_id) REFERENCES crm.interacciones(interaccion_id);


--
-- TOC entry 5336 (class 2606 OID 19427)
-- Name: tareas_seguimiento tareas_seguimiento_oportunidad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_oportunidad_id_fkey FOREIGN KEY (oportunidad_id) REFERENCES crm.oportunidades(oportunidad_id) ON DELETE RESTRICT;


--
-- TOC entry 5337 (class 2606 OID 19432)
-- Name: tareas_seguimiento tareas_seguimiento_responsable_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_responsable_id_fkey FOREIGN KEY (responsable_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5338 (class 2606 OID 19437)
-- Name: tareas_seguimiento tareas_seguimiento_tipo_actividad_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tareas_seguimiento
    ADD CONSTRAINT tareas_seguimiento_tipo_actividad_id_fkey FOREIGN KEY (tipo_actividad_id) REFERENCES crm.conceptos(concepto_id);


--
-- TOC entry 5368 (class 2606 OID 19960)
-- Name: tokens_recuperacion_contrasena tokens_recuperacion_contrasena_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.tokens_recuperacion_contrasena
    ADD CONSTRAINT tokens_recuperacion_contrasena_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5361 (class 2606 OID 19725)
-- Name: trazabilidad_auditoria trazabilidad_auditoria_usuario_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.trazabilidad_auditoria
    ADD CONSTRAINT trazabilidad_auditoria_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES crm.usuarios(usuario_id);


--
-- TOC entry 5296 (class 2606 OID 19026)
-- Name: usuarios usuarios_rol_id_fkey; Type: FK CONSTRAINT; Schema: crm; Owner: postgres
--

ALTER TABLE ONLY crm.usuarios
    ADD CONSTRAINT usuarios_rol_id_fkey FOREIGN KEY (rol_id) REFERENCES crm.conceptos(concepto_id);


-- Completed on 2026-12-11 07:13:05

--
-- PostgreSQL database dump complete
--

\unrestrict VYwCcTZcpGyezqyzeNKkdv9V3x0ww2bxqjfg0CJO0KITWwRhOD1ZiwReXE9CdAS

