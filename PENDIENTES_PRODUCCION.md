# Pendientes de producción (Hostelería)

Checklist para migrar la BD real de Postgres. La app local (SQLite) ya funciona
sin estos pasos; en producción el backend usa `control_app`, así que hay que
ejecutar el DDL con el rol `postgres` y luego dar permisos a `control_app`.

Ejecutar en este orden.

## 1. Costo por tipo de habitación

```sql
ALTER TABLE public.tipos_habitacion
  ADD COLUMN IF NOT EXISTS costo numeric(12,2) NOT NULL DEFAULT 0;
```

La tabla ya tiene `GRANT ALL ... TO control_app`, así que la columna nueva
queda usable por la app sin un grant adicional.

## 2. Libro de cuentas: pagos y asientos

Es un ledger ligero, inspirado en el repo beta. Cada fila de
`hosteleria_cuentas` es un asiento: `deuda` = debe (cargo) y `favor` = haber
(crédito o devolución). El saldo del cliente es
`SUM(debe pendiente) - SUM(haber pendiente)`.

Un pago es la operación que vincula varios asientos con una misma `referencia`
y un `pago_id`. Así el historial cuenta cuánto efectivo entró, qué deudas cubrió
y qué sobrante quedó a favor del cliente. `monto_original` nunca se modifica:
solo baja `monto_pendiente`.

Se usa `serial`/`integer` para que los IDs sean del mismo tipo que
`hosteleria_huespedes.id` y `hosteleria_reservas.id`. Los pagos se crean
primero porque los asientos los referencian.

```sql
CREATE TABLE IF NOT EXISTS public.hosteleria_pagos (
    id serial PRIMARY KEY,
    huesped_id integer NOT NULL REFERENCES public.hosteleria_huespedes(id),
    reserva_id integer REFERENCES public.hosteleria_reservas(id),
    metodo text NOT NULL,
    monto numeric(12,2) NOT NULL DEFAULT 0,
    monto_efectivo numeric(12,2),
    monto_favor numeric(12,2),
    referencia text,
    creado_en timestamptz DEFAULT now(),
    notas text
);

CREATE TABLE IF NOT EXISTS public.hosteleria_cuentas (
    id serial PRIMARY KEY,
    huesped_id integer NOT NULL REFERENCES public.hosteleria_huespedes(id),
    reserva_id integer REFERENCES public.hosteleria_reservas(id),
    tipo text NOT NULL DEFAULT 'deuda',
    descripcion text NOT NULL,
    monto numeric(12,2) NOT NULL DEFAULT 0,
    monto_original numeric(12,2),
    monto_pendiente numeric(12,2),
    pago_id integer REFERENCES public.hosteleria_pagos(id),
    referencia text,
    estado text NOT NULL DEFAULT 'pendiente',
    creado_en timestamptz DEFAULT now(),
    pagado_en timestamptz
);

-- Si las tablas ya existían en producción:
ALTER TABLE public.hosteleria_pagos
    ADD COLUMN IF NOT EXISTS referencia text,
    ADD COLUMN IF NOT EXISTS monto_efectivo numeric(12,2),
    ADD COLUMN IF NOT EXISTS monto_favor numeric(12,2);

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

CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_huesped
  ON public.hosteleria_cuentas(huesped_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_reserva
  ON public.hosteleria_cuentas(reserva_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_cuentas_estado
  ON public.hosteleria_cuentas(estado);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_huesped
  ON public.hosteleria_pagos(huesped_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_pago
  ON public.hosteleria_pago_aplicaciones(pago_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pago_aplicaciones_cuenta
  ON public.hosteleria_pago_aplicaciones(cuenta_id);
```

Si la crea el rol `postgres`, `control_app` no podrá leer/escribir hasta que se
le den permisos (igual que con el resto de tablas del backup):

```sql
ALTER TABLE public.hosteleria_cuentas OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_cuentas_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_cuentas TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_cuentas_id_seq TO control_app;

ALTER TABLE public.hosteleria_pagos OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_pagos_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_pagos TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_pagos_id_seq TO control_app;

ALTER TABLE public.hosteleria_pago_aplicaciones OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_pago_aplicaciones_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_pago_aplicaciones TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_pago_aplicaciones_id_seq TO control_app;
```

También quedó resumido en
`supabase/migrations/20261130000000_hosteleria_pagos.sql`. **No ejecutar sin
autorización** con el rol `postgres`.

## 3. Métodos de pago

Solo Efectivo está habilitado por ahora. La tabla guarda los requisitos para
poder agregar otros métodos más adelante sin cambiar el esquema.

```sql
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

-- El Punto de Venta solo registra el monto cobrado: no pide referencia ni
-- últimos 4 dígitos de la tarjeta.
UPDATE public.hosteleria_metodos_pago
   SET requisitos = '["monto_recibido"]'
 WHERE codigo = 'punto_venta_bs'
   AND requisitos <> '["monto_recibido"]';
```

Permisos (la tabla la crea `postgres`, no `control_app`):

```sql
ALTER TABLE public.hosteleria_metodos_pago OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_metodos_pago_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_metodos_pago TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_metodos_pago_id_seq TO control_app;
```

## 4. Costos iniciales (datos)

El DDL deja `costo = 0`, y con costo 0 el check-in **no genera deuda**. Cargar
los valores de ejemplo (los mismos que en SQLite):

```sql
UPDATE public.tipos_habitacion
   SET costo = CASE nombre
       WHEN 'Individual'   THEN 20
       WHEN 'Matrimonial'  THEN 25
       WHEN 'Suite'        THEN 35
       WHEN 'Doble'        THEN 30
       WHEN 'Triple'       THEN 40
       WHEN 'Quintuple'    THEN 50
       ELSE costo
   END,
   updated_at = now()
 WHERE nombre IN ('Individual','Matrimonial','Suite','Doble','Triple','Quintuple');
```

Después se pueden cambiar desde `Configuración → Tarifas` en Hostelería.

## 5. Grupos de habitaciones

Permite hospedar a varios empleados de una empresa y cobrar todas las
habitaciones juntas o cada una por separado.

```sql
CREATE TABLE IF NOT EXISTS public.hosteleria_grupos (
    id serial PRIMARY KEY,
    nombre text NOT NULL,
    notas text,
    activo integer NOT NULL DEFAULT 1,
    color text NOT NULL DEFAULT '#4CAF50',
    creado_en timestamptz DEFAULT now(),
    updated_at timestamptz DEFAULT now()
);

ALTER TABLE public.hosteleria_reservas
    ADD COLUMN IF NOT EXISTS grupo_id integer
    REFERENCES public.hosteleria_grupos(id);

CREATE INDEX IF NOT EXISTS idx_hosteleria_reservas_grupo
    ON public.hosteleria_reservas(grupo_id);

-- Líder del grupo: titular que responde por la empresa/evento.
ALTER TABLE public.hosteleria_grupos
    ADD COLUMN IF NOT EXISTS lider_huesped_id integer
    REFERENCES public.hosteleria_huespedes(id);

-- Color de franja visual del grupo (se elige al crear el grupo).
ALTER TABLE public.hosteleria_grupos
    ADD COLUMN IF NOT EXISTS color text NOT NULL DEFAULT '#4CAF50';

CREATE INDEX IF NOT EXISTS idx_hosteleria_grupos_lider
    ON public.hosteleria_grupos(lider_huesped_id);
```

Permisos (la tabla la crea `postgres`):

```sql
ALTER TABLE public.hosteleria_grupos OWNER TO control_app;
ALTER SEQUENCE public.hosteleria_grupos_id_seq OWNER TO control_app;
GRANT ALL ON TABLE public.hosteleria_grupos TO control_app;
GRANT ALL ON SEQUENCE public.hosteleria_grupos_id_seq TO control_app;
```

Resumido en `supabase/migrations/20261208000000_hosteleria_grupos.sql`,
`supabase/migrations/20261208010000_hosteleria_grupos_lider.sql` y
`supabase/migrations/20261208020000_hosteleria_grupos_color.sql`.
**No ejecutar sin autorización** con el rol `postgres`.

## 6. Turnos compartidos y cierres de caja

La hostelería usa el mismo modelo que el POS: **un solo turno abierto a la
vez**, abierto por un recepcionista (aperturista) al que se unen los demás
participantes con su PIN. Al cerrar se guarda el corte de caja y los cobros
quedan etiquetados con el turno y el operador.

```sql
CREATE TABLE IF NOT EXISTS public.hosteleria_sesiones (
    id serial PRIMARY KEY,
    usuario_id integer NOT NULL REFERENCES public.usuarios(id),
    abierta_en text NOT NULL,
    cerrada_en text,
    caja_inicial numeric(12,2) NOT NULL DEFAULT 0,
    caja_final numeric(12,2),
    origen_apertura text DEFAULT 'pc',
    cerrada_por_usuario_id integer REFERENCES public.usuarios(id),
    sync_uuid text,
    created_at timestamptz DEFAULT now(),
    updated_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.hosteleria_turno_participantes (
    id serial PRIMARY KEY,
    sesion_id integer NOT NULL
        REFERENCES public.hosteleria_sesiones(id) ON DELETE CASCADE,
    usuario_id integer NOT NULL REFERENCES public.usuarios(id),
    unido_en text NOT NULL,
    ultima_actividad_en text,
    salio_en text,
    created_at text NOT NULL,
    updated_at text,
    UNIQUE (sesion_id, usuario_id)
);

CREATE TABLE IF NOT EXISTS public.hosteleria_cierres (
    id serial PRIMARY KEY,
    sesion_id integer NOT NULL UNIQUE
        REFERENCES public.hosteleria_sesiones(id) ON DELETE CASCADE,
    usuario_id integer NOT NULL REFERENCES public.usuarios(id),
    cerrado_por_usuario_id integer REFERENCES public.usuarios(id),
    abierta_en text,
    cerrada_en text,
    caja_inicial numeric(12,2) NOT NULL DEFAULT 0,
    total_cobrado numeric(12,2) NOT NULL DEFAULT 0,
    caja_final numeric(12,2) NOT NULL DEFAULT 0,
    reporte_simple_json text,
    reporte_detallado_json text,
    sync_uuid text,
    created_at timestamptz DEFAULT now(),
    updated_at timestamptz
);

ALTER TABLE public.hosteleria_pagos
    ADD COLUMN IF NOT EXISTS sesion_id integer
        REFERENCES public.hosteleria_sesiones(id),
    ADD COLUMN IF NOT EXISTS usuario_id integer REFERENCES public.usuarios(id);

-- Un solo turno abierto a la vez.
CREATE UNIQUE INDEX IF NOT EXISTS uq_hosteleria_sesiones_turno_unico_abierto
    ON public.hosteleria_sesiones ((1))
    WHERE cerrada_en IS NULL;

CREATE INDEX IF NOT EXISTS idx_hosteleria_sesiones_abierta
    ON public.hosteleria_sesiones(cerrada_en);
CREATE INDEX IF NOT EXISTS idx_hosteleria_turno_participantes_sesion
    ON public.hosteleria_turno_participantes(sesion_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_cierres_sesion
    ON public.hosteleria_cierres(sesion_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_sesion
    ON public.hosteleria_pagos(sesion_id);
CREATE INDEX IF NOT EXISTS idx_hosteleria_pagos_usuario
    ON public.hosteleria_pagos(usuario_id);
```

Permisos (las tablas las crea `postgres`):

```sql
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
```

Resumido en `supabase/migrations/20261212000000_hosteleria_turnos.sql`.
**No ejecutar sin autorización** con el rol `postgres`.

Mientras esta migración no esté aplicada, la app funciona en **modo legado**:
el login valida el PIN y opera sin turno/caja, y los cobros no se etiquetan
con `sesion_id`/`usuario_id`. El envío del reporte de cierre por WhatsApp
queda desactivado por ahora; el texto se genera y se puede copiar.

## 7. Etiqueta de habitaciones en comandas POS (integración POS ↔ Hostelería)

La columna `habitacion_id` (INTEGER) ya existe en `pos_comandas` y `pos_ventas`
y la usa la integración POS → Hostelería para buscar la reserva `ocupada` y
cargar la deuda al huésped. Esta migración agrega la columna `habitaciones`
(TEXT) opcional para guardar una etiqueta legible que se muestra en el
encabezado de la comanda y en el ticket (`'Particular'`, `'101, 103'`, etc.).

```sql
-- Etiqueta de habitaciones en comandas del POS (texto legible para tickets/encabezado)
ALTER TABLE pos_comandas
    ADD COLUMN IF NOT EXISTS habitaciones TEXT;
```

Archivo: `supabase/migrations/20261114000000_pos_comandas_habitaciones.sql`.
**No ejecutar sin autorización** con el rol `postgres`.

> Si la migración no se aplica, el POS la omite y avisa por `onAviso`; la
> integración POS→Hostelería sigue funcionando porque usa `habitacion_id`.

## 8. Verificación rápida

```sql
SELECT id, nombre, capacidad, costo FROM public.tipos_habitacion ORDER BY id;
SELECT count(*) FROM public.hosteleria_cuentas;
SELECT count(*) FROM public.hosteleria_sesiones WHERE cerrada_en IS NULL;
SELECT tablename, tableowner FROM pg_tables WHERE tablename IN (
  'hosteleria_cuentas', 'hosteleria_metodos_pago',
  'hosteleria_sesiones', 'hosteleria_turno_participantes', 'hosteleria_cierres'
);
SELECT codigo, nombre, requisitos FROM public.hosteleria_metodos_pago;
-- Verificar columna habitaciones en pos_comandas (integración POS→Hostelería)
SELECT column_name, data_type FROM information_schema.columns
WHERE table_name = 'pos_comandas' AND column_name = 'habitaciones';
```

Esperado: 6 filas con costos 20/25/35/30/40/50, la tabla de cuentas vacía,
**como máximo un turno abierto**, una fila `efectivo` con `["monto_recibido"]`,
`tableowner = control_app` en todas las tablas nuevas, y la columna
`pos_comandas.habitaciones` con tipo `text`.
