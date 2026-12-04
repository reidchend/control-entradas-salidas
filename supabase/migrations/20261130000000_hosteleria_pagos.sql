-- Libro ligero de hostelería: pagos (operaciones) y asientos (debe / haber).
-- `hosteleria_cuentas` se crea manualmente (ver PENDIENTES_PRODUCCION.md);
-- aquí se crea primero `hosteleria_pagos` porque los asientos lo referencian.

CREATE TABLE IF NOT EXISTS public.hosteleria_pagos (
    id serial PRIMARY KEY,
    huesped_id integer NOT NULL REFERENCES public.hosteleria_huespedes(id),
    reserva_id integer REFERENCES public.hosteleria_reservas(id),
    metodo text NOT NULL,
    -- Total aplicado = efectivo recibido + saldo a favor usado.
    monto numeric(12,2) NOT NULL DEFAULT 0,
    monto_efectivo numeric(12,2),
    monto_favor numeric(12,2),
    referencia text,
    creado_en timestamptz DEFAULT now(),
    notas text
);

ALTER TABLE public.hosteleria_pagos
    ADD COLUMN IF NOT EXISTS referencia text,
    ADD COLUMN IF NOT EXISTS monto_efectivo numeric(12,2),
    ADD COLUMN IF NOT EXISTS monto_favor numeric(12,2);

-- Las filas viejas no tenían desglose: se asume todo en efectivo.
UPDATE public.hosteleria_pagos
   SET referencia = COALESCE(referencia, 'PAGO-' || id || ' · ' || COALESCE(metodo, 'Efectivo')),
       monto_efectivo = COALESCE(monto_efectivo, monto),
       monto_favor = COALESCE(monto_favor, 0)
 WHERE referencia IS NULL OR monto_efectivo IS NULL OR monto_favor IS NULL;

ALTER TABLE public.hosteleria_cuentas
    ADD COLUMN IF NOT EXISTS monto_original numeric(12,2),
    ADD COLUMN IF NOT EXISTS monto_pendiente numeric(12,2),
    ADD COLUMN IF NOT EXISTS pago_id integer REFERENCES public.hosteleria_pagos(id),
    ADD COLUMN IF NOT EXISTS referencia text;

UPDATE public.hosteleria_cuentas
   SET monto_original = COALESCE(monto_original, monto),
       monto_pendiente = COALESCE(
           monto_pendiente,
           CASE WHEN estado = 'pendiente' THEN monto ELSE 0 END
       )
 WHERE monto_original IS NULL OR monto_pendiente IS NULL;

CREATE TABLE IF NOT EXISTS public.hosteleria_pago_aplicaciones (
    id serial PRIMARY KEY,
    pago_id integer NOT NULL REFERENCES public.hosteleria_pagos(id),
    cuenta_id integer NOT NULL REFERENCES public.hosteleria_cuentas(id),
    monto numeric(12,2) NOT NULL DEFAULT 0,
    creado_en timestamptz DEFAULT now(),
    UNIQUE (pago_id, cuenta_id)
);

CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_estado
    ON public.hosteleria_cuentas(estado);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_huesped
    ON public.hosteleria_pagos(huesped_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_pago
    ON public.hosteleria_pago_aplicaciones(pago_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_cuenta
    ON public.hosteleria_pago_aplicaciones(cuenta_id);

ALTER TABLE public.hosteleria_pagos OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_pagos_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_pagos TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_pagos_id_seq TO control_app;

ALTER TABLE public.hosteleria_pago_aplicaciones OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_pago_aplicaciones_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_pago_aplicaciones TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_pago_aplicaciones_id_seq TO control_app;
