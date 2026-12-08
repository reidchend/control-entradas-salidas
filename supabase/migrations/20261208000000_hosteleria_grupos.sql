-- Grupos de habitaciones: empresas o eventos que ocupan varias estancias y
-- pueden cobrarse juntas o por separado.
--
-- No ejecutar sin autorización con el rol `postgres`. Después de crearla hay
-- que asignarla a `control_app` (ver el final del archivo).

CREATE TABLE IF NOT EXISTS public.hosteleria_grupos (
    id serial PRIMARY KEY,
    nombre text NOT NULL,
    notas text,
    activo integer NOT NULL DEFAULT 1,
    color text NOT NULL DEFAULT '#4CAF50',
    lider_huesped_id integer,
    creado_en timestamptz DEFAULT now(),
    updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.hosteleria_reservas
    ADD COLUMN IF NOT EXISTS grupo_id integer
    REFERENCES public.hosteleria_grupos(id);

CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_grupo
    ON public.hosteleria_reservas(grupo_id);

ALTER TABLE public.hosteleria_grupos OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_grupos_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_grupos TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_grupos_id_seq TO control_app;
