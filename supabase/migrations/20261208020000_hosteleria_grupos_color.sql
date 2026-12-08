-- Color de franja visual del grupo de habitaciones.
-- Se elige al crear el grupo y se usa en la franja inferior del grid.
--
-- No ejecutar sin autorización con el rol `postgres`.

ALTER TABLE public.hosteleria_grupos
    ADD COLUMN IF NOT EXISTS color text NOT NULL DEFAULT '#4CAF50';
