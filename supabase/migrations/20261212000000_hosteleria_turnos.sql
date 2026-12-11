-- =====================================================================
-- Migración: turnos compartidos y cierres de caja de Hostelería
-- =====================================================================
-- Replica el modelo del POS para el módulo de hostelería:
--   * hosteleria_sesiones: el turno. `usuario_id` = aperturista y
--     `cerrada_en IS NULL` = turno abierto.
--   * hosteleria_turno_participantes: quiénes entraron (con heartbeat).
--   * hosteleria_cierres: corte de caja guardado al cerrar.
--   * hosteleria_pagos.sesion_id/usuario_id: cobros agrupados por turno y
--     operador que los registró.
-- Un índice único parcial garantiza UN SOLO turno abierto a la vez.
--
-- IMPORTANTE: ejecutar con el rol propietario (postgres), no con control_app.
-- La app funciona en modo legado (sin turno/caja) hasta que esta migración
-- esté aplicada: no etiqueta pagos ni abre turnos si las tablas no existen.
-- =====================================================================

BEGIN;

-- 1. Turnos ------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.hosteleria_sesiones (
    id                       SERIAL PRIMARY KEY,
    usuario_id               INTEGER NOT NULL REFERENCES public.usuarios(id),
    abierta_en               TEXT NOT NULL,
    cerrada_en               TEXT,
    caja_inicial             NUMERIC(12,2) NOT NULL DEFAULT 0,
    caja_final               NUMERIC(12,2),
    origen_apertura          TEXT DEFAULT 'pc',
    cerrada_por_usuario_id   INTEGER REFERENCES public.usuarios(id),
    sync_uuid                TEXT,
    created_at               TIMESTAMPTZ DEFAULT now(),
    updated_at               TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_hosteleria_sesiones_abierta
    ON public.hosteleria_sesiones (cerrada_en);
CREATE INDEX IF NOT EXISTS idx_hosteleria_sesiones_usuario
    ON public.hosteleria_sesiones (usuario_id, abierta_en DESC);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'uq_hosteleria_sesiones_turno_unico_abierto'
  ) THEN
    CREATE UNIQUE INDEX uq_hosteleria_sesiones_turno_unico_abierto
        ON public.hosteleria_sesiones ((1))
        WHERE cerrada_en IS NULL;
  END IF;
END $$;

DROP TRIGGER IF EXISTS trg_hosteleria_sesiones_updated_at
    ON public.hosteleria_sesiones;
CREATE TRIGGER trg_hosteleria_sesiones_updated_at
    BEFORE INSERT OR UPDATE ON public.hosteleria_sesiones
    FOR EACH ROW EXECUTE FUNCTION set_pos_updated_at();

-- 2. Participantes -----------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.hosteleria_turno_participantes (
    id                  SERIAL PRIMARY KEY,
    sesion_id           INTEGER NOT NULL
        REFERENCES public.hosteleria_sesiones(id) ON DELETE CASCADE,
    usuario_id          INTEGER NOT NULL REFERENCES public.usuarios(id),
    unido_en            TEXT NOT NULL,
    ultima_actividad_en TEXT,
    salio_en            TEXT,
    created_at          TEXT NOT NULL,
    updated_at          TEXT,
    UNIQUE (sesion_id, usuario_id)
);

CREATE INDEX IF NOT EXISTS idx_hosteleria_turno_participantes_sesion
    ON public.hosteleria_turno_participantes (sesion_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_turno_participantes_usuario
    ON public.hosteleria_turno_participantes (usuario_id);

DROP TRIGGER IF EXISTS trg_hosteleria_turno_part_updated_at
    ON public.hosteleria_turno_participantes;
CREATE TRIGGER trg_hosteleria_turno_part_updated_at
    BEFORE INSERT OR UPDATE ON public.hosteleria_turno_participantes
    FOR EACH ROW EXECUTE FUNCTION set_pos_updated_at();

-- 3. Cobros etiquetados con turno y operador ---------------------------------
ALTER TABLE public.hosteleria_pagos
    ADD COLUMN IF NOT EXISTS sesion_id INTEGER
        REFERENCES public.hosteleria_sesiones(id),
    ADD COLUMN IF NOT EXISTS usuario_id INTEGER REFERENCES public.usuarios(id);

CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_sesion
    ON public.hosteleria_pagos (sesion_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_usuario
    ON public.hosteleria_pagos (usuario_id);

-- 4. Cierres -----------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.hosteleria_cierres (
    id                        SERIAL PRIMARY KEY,
    sesion_id                 INTEGER NOT NULL UNIQUE
        REFERENCES public.hosteleria_sesiones(id) ON DELETE CASCADE,
    usuario_id                INTEGER NOT NULL REFERENCES public.usuarios(id),
    cerrado_por_usuario_id    INTEGER REFERENCES public.usuarios(id),
    abierta_en                TEXT,
    cerrada_en                TEXT,
    caja_inicial              NUMERIC(12,2) NOT NULL DEFAULT 0,
    total_cobrado             NUMERIC(12,2) NOT NULL DEFAULT 0,
    caja_final                NUMERIC(12,2) NOT NULL DEFAULT 0,
    reporte_simple_json       TEXT,
    reporte_detallado_json    TEXT,
    sync_uuid                 TEXT,
    created_at                TIMESTAMPTZ DEFAULT now(),
    updated_at                TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_hosteleria_cierres_sesion
    ON public.hosteleria_cierres (sesion_id);

DROP TRIGGER IF EXISTS trg_hosteleria_cierres_updated_at
    ON public.hosteleria_cierres;
CREATE TRIGGER trg_hosteleria_cierres_updated_at
    BEFORE INSERT OR UPDATE ON public.hosteleria_cierres
    FOR EACH ROW EXECUTE FUNCTION set_pos_updated_at();

-- 5. Backfill de participantes del turno abierto (si existiera) --------------
INSERT INTO public.hosteleria_turno_participantes
    (sesion_id, usuario_id, unido_en, ultima_actividad_en, created_at)
SELECT s.id, s.usuario_id, s.abierta_en, s.abierta_en, s.abierta_en
  FROM public.hosteleria_sesiones s
 WHERE s.cerrada_en IS NULL
ON CONFLICT (sesion_id, usuario_id) DO NOTHING;

-- 6. Permisos de la app ------------------------------------------------------
ALTER TABLE public.hosteleria_sesiones OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_sesiones_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_sesiones TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_sesiones_id_seq TO control_app;

ALTER TABLE public.hosteleria_turno_participantes OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_turno_participantes_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_turno_participantes TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_turno_participantes_id_seq TO control_app;

ALTER TABLE public.hosteleria_cierres OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_cierres_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_cierres TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_cierres_id_seq TO control_app;

COMMIT;
