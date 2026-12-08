-- Líder del grupo: titular de una de sus habitaciones que responde por el
-- grupo (empresa o evento). Se puede reasignar desde el detalle del grupo.
--
-- No ejecutar sin autorización con el rol `postgres`.

ALTER TABLE public.hosteleria_grupos
    ADD COLUMN IF NOT EXISTS lider_huesped_id integer
    REFERENCES public.hosteleria_huespedes(id);

CREATE INDEX IF NOT EXISTS idx_hosteleria_grupos_lider
    ON public.hosteleria_grupos(lider_huesped_id);
