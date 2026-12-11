-- El Punto de Venta registra solo el monto cobrado: deja de pedir número de
-- referencia y últimos 4 dígitos de la tarjeta.
UPDATE public.hosteleria_metodos_pago
   SET requisitos = '["monto_recibido"]'
 WHERE codigo = 'punto_venta_bs'
   AND requisitos <> '["monto_recibido"]';
