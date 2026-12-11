-- Etiqueta de habitaciones en comandas del POS (texto legible para tickets/encabezado)
-- No es una relación estricta: solo guarda texto como 'Particular' o '101, 103'
-- para mostrar en el encabezado de la comanda activa y en el ticket.
ALTER TABLE pos_comandas
    ADD COLUMN IF NOT EXISTS habitaciones TEXT;

-- Ejemplos de valores:
--   NULL        -> sin etiqueta (comanda antigua)
--   'Particular'-> cliente de afuera
--   '101, 103'  -> clientes de las habitaciones 101 y 103 en la misma mesa

-- Nota: la columna habitacion_id (INTEGER) ya existe y se usa para la integración
-- POS ↔ Hostelería (búsqueda de reserva ocupada, consumo_habitacion, etc.).
-- Esta columna TEXT es solo para presentación visual.