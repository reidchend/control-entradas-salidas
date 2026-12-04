-- Métodos de pago del check-in de Hostelería.
-- Por ahora solo Efectivo; los requisitos se guardan para futuros métodos.

CREATE TABLE IF NOT EXISTS public.hosteleria_metodos_pago (
    id serial PRIMARY KEY,
    codigo text NOT NULL UNIQUE,
    nombre text NOT NULL,
    requisitos text NOT NULL DEFAULT '[]',
    activo boolean NOT NULL DEFAULT true,
    creado_en timestamptz DEFAULT now()
);

INSERT INTO public.hosteleria_metodos_pago (codigo, nombre, requisitos, activo)
VALUES ('efectivo', 'Efectivo', '["monto_recibido"]', true)
ON CONFLICT (codigo) DO NOTHING;

ALTER TABLE public.hosteleria_metodos_pago OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_metodos_pago_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_metodos_pago TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_metodos_pago_id_seq TO control_app;
