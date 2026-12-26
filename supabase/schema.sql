-- =============================================================================
-- MyBasics · esquema de base de datos (Supabase / Postgres)
--
-- Cómo usarlo: Supabase › SQL Editor › New query › pega TODO este archivo › Run.
-- Es idempotente: puedes volver a ejecutarlo sin perder datos.
--
-- Dinero: siempre entero en centavos (amount_cents). Nunca float/numeric.
-- Seguridad: RLS activado en todas las tablas; cada usuario solo ve sus filas.
-- =============================================================================


-- -----------------------------------------------------------------------------
-- Tablas
-- -----------------------------------------------------------------------------

create table if not exists public.categories (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
    name        text not null check (char_length(trim(name)) between 1 and 40),
    color_hex   text not null default '#8E8E93' check (color_hex ~ '^#[0-9A-Fa-f]{6}$'),
    icon        text not null default 'tag' check (char_length(icon) between 1 and 60),
    is_default  boolean not null default false,
    created_at  timestamptz not null default now(),
    constraint categories_user_name_key unique (user_id, name)
);

create table if not exists public.expenses (
    id           uuid primary key default gen_random_uuid(),
    user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
    -- NO ACTION (no RESTRICT): se verifica al final de la sentencia, así borrar un usuario
    -- elimina en cascada sus categorías y gastos sin chocar entre sí.
    category_id  uuid not null references public.categories (id) on delete no action,
    amount_cents integer not null check (amount_cents > 0),
    -- Sin moneda por gasto: la app usa una sola moneda fija (USD).
    kind         text not null default 'variable' check (kind in ('fixed', 'variable')),
    note         text check (note is null or char_length(note) <= 200),
    spent_at     timestamptz not null default now(),
    created_at   timestamptz not null default now()
);

-- "debts" en la base de datos; en la app se muestran como "Compartidos".
create table if not exists public.debts (
    id                uuid primary key default gen_random_uuid(),
    expense_id        uuid not null references public.expenses (id) on delete cascade,
    user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
    counterparty_name text not null check (char_length(trim(counterparty_name)) between 1 and 80),
    amount_cents      integer not null check (amount_cents > 0),
    direction         text not null check (direction in ('they_owe_me', 'i_owe_them')),
    is_settled        boolean not null default false,
    settled_at        timestamptz,
    created_at        timestamptz not null default now()
);


-- Suscripciones mensuales. Se crean al marcar un gasto como suscripción (save_expense) y
-- sync_subscriptions registra cada cobro cuando llega su día.
-- "Eliminar" = cancelled_at. Las canceladas se pueden quitar de la lista; sus gastos se conservan.
create table if not exists public.subscriptions (
    id             uuid primary key default gen_random_uuid(),
    user_id        uuid not null default auth.uid() references auth.users (id) on delete cascade,
    category_id    uuid not null references public.categories (id) on delete no action,
    name           text check (name is null or char_length(name) <= 200),
    amount_cents   integer not null check (amount_cents > 0),
    kind           text not null default 'variable' check (kind in ('fixed', 'variable')),
    -- Día original (1-31). En meses más cortos se cobra el último día, y luego vuelve al original.
    charge_day     smallint not null check (charge_day between 1 and 31),
    next_charge_on date not null,
    cancelled_at   timestamptz,
    created_at     timestamptz not null default now()
);

-- Lo que te deben (o debes) en cada cobro: [{counterparty_name, amount_cents, direction}].
alter table public.subscriptions add column if not exists shares jsonb not null default '[]'::jsonb
    check (jsonb_typeof(shares) = 'array');

-- Marca de qué usuarios ya convirtieron sus gastos antiguos en suscripciones (una sola vez).
create table if not exists public.subscription_imports (
    user_id     uuid primary key default auth.uid() references auth.users (id) on delete cascade,
    imported_at timestamptz not null default now()
);

alter table public.expenses add column if not exists subscription_id uuid
    references public.subscriptions (id) on delete set null;


-- Migración: la moneda es fija en la app (USD, "$"). Antes cada gasto guardaba la suya y
-- hubo una versión con tabla profiles; se eliminan ambas para que no haya otra fuente de verdad.
-- Los montos no cambian.
alter table public.expenses drop column if exists currency;
drop table if exists public.profiles;

-- Migración (Fase 4): proyectos creados con la versión anterior tenían ON DELETE RESTRICT.
alter table public.expenses drop constraint if exists expenses_category_id_fkey;
alter table public.expenses add constraint expenses_category_id_fkey
    foreign key (category_id) references public.categories (id) on delete no action;


-- -----------------------------------------------------------------------------
-- Índices
-- -----------------------------------------------------------------------------

create index if not exists expenses_user_spent_at_idx on public.expenses (user_id, spent_at desc);
create index if not exists expenses_category_idx      on public.expenses (category_id);
create index if not exists categories_user_idx        on public.categories (user_id);
create index if not exists debts_expense_idx          on public.debts (expense_id);
create index if not exists debts_user_pending_idx     on public.debts (user_id) where not is_settled;
create index if not exists subscriptions_user_idx     on public.subscriptions (user_id);
create index if not exists expenses_subscription_idx  on public.expenses (subscription_id);


-- -----------------------------------------------------------------------------
-- Row Level Security: "own rows"
-- -----------------------------------------------------------------------------

alter table public.categories enable row level security;
alter table public.expenses   enable row level security;
alter table public.debts      enable row level security;
alter table public.subscriptions        enable row level security;
alter table public.subscription_imports enable row level security;

-- subscriptions (solo se pueden borrar las ya canceladas; sus gastos quedan, sin el enlace)
drop policy if exists "own rows: delete cancelled" on public.subscriptions;
drop policy if exists "own rows: select" on public.subscriptions;
drop policy if exists "own rows: insert" on public.subscriptions;
drop policy if exists "own rows: update" on public.subscriptions;
create policy "own rows: select" on public.subscriptions for select to authenticated
    using ((select auth.uid()) = user_id);
create policy "own rows: insert" on public.subscriptions for insert to authenticated
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.categories c where c.id = category_id and c.user_id = (select auth.uid()))
    );
create policy "own rows: update" on public.subscriptions for update to authenticated
    using ((select auth.uid()) = user_id)
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.categories c where c.id = category_id and c.user_id = (select auth.uid()))
    );

create policy "own rows: delete cancelled" on public.subscriptions for delete to authenticated
    using ((select auth.uid()) = user_id and cancelled_at is not null);

-- subscription_imports
drop policy if exists "own rows: select" on public.subscription_imports;
drop policy if exists "own rows: insert" on public.subscription_imports;
create policy "own rows: select" on public.subscription_imports for select to authenticated
    using ((select auth.uid()) = user_id);
create policy "own rows: insert" on public.subscription_imports for insert to authenticated
    with check ((select auth.uid()) = user_id);

-- categories
drop policy if exists "own rows: select" on public.categories;
drop policy if exists "own rows: insert" on public.categories;
drop policy if exists "own rows: update" on public.categories;
drop policy if exists "own rows: delete" on public.categories;
create policy "own rows: select" on public.categories for select to authenticated
    using ((select auth.uid()) = user_id);
create policy "own rows: insert" on public.categories for insert to authenticated
    with check ((select auth.uid()) = user_id);
create policy "own rows: update" on public.categories for update to authenticated
    using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "own rows: delete" on public.categories for delete to authenticated
    using ((select auth.uid()) = user_id);

-- expenses (además: la categoría y la suscripción usadas también deben ser del usuario)
drop policy if exists "own rows: select" on public.expenses;
drop policy if exists "own rows: insert" on public.expenses;
drop policy if exists "own rows: update" on public.expenses;
drop policy if exists "own rows: delete" on public.expenses;
create policy "own rows: select" on public.expenses for select to authenticated
    using ((select auth.uid()) = user_id);
create policy "own rows: insert" on public.expenses for insert to authenticated
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.categories c where c.id = category_id and c.user_id = (select auth.uid()))
        and (subscription_id is null or exists (
            select 1 from public.subscriptions s where s.id = subscription_id and s.user_id = (select auth.uid())))
    );
create policy "own rows: update" on public.expenses for update to authenticated
    using ((select auth.uid()) = user_id)
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.categories c where c.id = category_id and c.user_id = (select auth.uid()))
        and (subscription_id is null or exists (
            select 1 from public.subscriptions s where s.id = subscription_id and s.user_id = (select auth.uid())))
    );
create policy "own rows: delete" on public.expenses for delete to authenticated
    using ((select auth.uid()) = user_id);

-- debts (además: el gasto asociado también debe ser del usuario)
drop policy if exists "own rows: select" on public.debts;
drop policy if exists "own rows: insert" on public.debts;
drop policy if exists "own rows: update" on public.debts;
drop policy if exists "own rows: delete" on public.debts;
create policy "own rows: select" on public.debts for select to authenticated
    using ((select auth.uid()) = user_id);
create policy "own rows: insert" on public.debts for insert to authenticated
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.expenses e where e.id = expense_id and e.user_id = (select auth.uid()))
    );
create policy "own rows: update" on public.debts for update to authenticated
    using ((select auth.uid()) = user_id)
    with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.expenses e where e.id = expense_id and e.user_id = (select auth.uid()))
    );
create policy "own rows: delete" on public.debts for delete to authenticated
    using ((select auth.uid()) = user_id);


-- -----------------------------------------------------------------------------
-- next_charge_date: el mismo día del mes siguiente a p_from (o el último, si ese mes es más corto).
-- -----------------------------------------------------------------------------

create or replace function public.next_charge_date(p_from date, p_day integer)
returns date
language sql
immutable
set search_path = ''
as $$
    select m.first_day + least(p_day, extract(day from m.first_day + interval '1 month - 1 day')::integer) - 1
    from (select (date_trunc('month', p_from::timestamp) + interval '1 month')::date as first_day) m;
$$;

revoke execute on function public.next_charge_date(date, integer) from public, anon;
grant execute on function public.next_charge_date(date, integer) to authenticated;


-- -----------------------------------------------------------------------------
-- expense_shares: compartidos de un gasto, en el formato de subscriptions.shares.
-- -----------------------------------------------------------------------------

create or replace function public.expense_shares(p_expense_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object(
        'counterparty_name', d.counterparty_name, 'amount_cents', d.amount_cents, 'direction', d.direction
    ) order by d.created_at, d.id), '[]'::jsonb)
    from public.debts d where d.expense_id = p_expense_id;
$$;

revoke execute on function public.expense_shares(uuid) from public, anon;
grant execute on function public.expense_shares(uuid) to authenticated;


-- -----------------------------------------------------------------------------
-- save_expense: crea o actualiza un gasto y sus montos compartidos en UNA transacción.
-- Se llama desde la app con supabase.rpc("save_expense", ...).
-- SECURITY INVOKER: corre con los permisos del usuario, así que las políticas RLS aplican.
-- Los montos compartidos que no vengan en p_debts se eliminan.
-- Con p_expense.starts_subscription = true (y p_expense.timezone) el gasto pasa a ser el primer
-- cobro de una suscripción mensual. Las versiones anteriores de la app no lo envían y siguen igual.
-- -----------------------------------------------------------------------------

create or replace function public.save_expense(p_expense jsonb, p_debts jsonb default '[]'::jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_id uuid := coalesce((p_expense ->> 'id')::uuid, gen_random_uuid());
    v_expense public.expenses;
    v_subscription_id uuid;
    v_charged_on date;
begin
    if jsonb_typeof(p_debts) is distinct from 'array' then
        raise exception 'p_debts debe ser un arreglo JSON' using errcode = '22023';
    end if;

    insert into public.expenses (id, category_id, amount_cents, kind, note, spent_at)
    values (
        v_id,
        (p_expense ->> 'category_id')::uuid,
        (p_expense ->> 'amount_cents')::integer,
        coalesce(p_expense ->> 'kind', 'variable'),
        nullif(trim(p_expense ->> 'note'), ''),
        coalesce((p_expense ->> 'spent_at')::timestamptz, now())
    )
    on conflict (id) do update set
        category_id  = excluded.category_id,
        amount_cents = excluded.amount_cents,
        kind         = excluded.kind,
        note         = excluded.note,
        spent_at     = excluded.spent_at;

    -- Si el id existía pero es de otro usuario, RLS bloquea el UPDATE en silencio: lo detectamos.
    if not exists (select 1 from public.expenses where id = v_id) then
        raise exception 'Gasto no encontrado' using errcode = 'P0002';
    end if;

    delete from public.debts d
    where d.expense_id = v_id
      and d.id not in (
          select (x ->> 'id')::uuid from jsonb_array_elements(p_debts) x where x ->> 'id' is not null
      );

    insert into public.debts (id, expense_id, counterparty_name, amount_cents, direction, is_settled, settled_at)
    select
        coalesce((x ->> 'id')::uuid, gen_random_uuid()),
        v_id,
        trim(x ->> 'counterparty_name'),
        (x ->> 'amount_cents')::integer,
        x ->> 'direction',
        coalesce((x ->> 'is_settled')::boolean, false),
        (x ->> 'settled_at')::timestamptz
    from jsonb_array_elements(p_debts) x
    on conflict (id) do update set
        counterparty_name = excluded.counterparty_name,
        amount_cents      = excluded.amount_cents,
        direction         = excluded.direction,
        is_settled        = excluded.is_settled,
        settled_at        = excluded.settled_at;

    if (select sum(d.amount_cents) from public.debts d where d.expense_id = v_id and d.direction = 'they_owe_me')
       > (select e.amount_cents from public.expenses e where e.id = v_id) then
        raise exception 'Lo que te deben supera el total del gasto' using errcode = '23514';
    end if;

    if coalesce((p_expense ->> 'starts_subscription')::boolean, false) then
        select * into v_expense from public.expenses where id = v_id;
        -- Si ya pertenece a una suscripción no se crea otra (p. ej. al reintentar).
        if v_expense.subscription_id is null then
            v_charged_on := (v_expense.spent_at at time zone coalesce(p_expense ->> 'timezone', 'UTC'))::date;
            insert into public.subscriptions (category_id, name, amount_cents, kind, charge_day, next_charge_on, shares)
            values (
                v_expense.category_id, v_expense.note, v_expense.amount_cents, v_expense.kind,
                extract(day from v_charged_on)::integer,
                public.next_charge_date(v_charged_on, extract(day from v_charged_on)::integer),
                public.expense_shares(v_id)
            )
            returning id into v_subscription_id;
            update public.expenses set subscription_id = v_subscription_id where id = v_id;
        end if;
    end if;

    return v_id;
end;
$$;

revoke execute on function public.save_expense(jsonb, jsonb) from public, anon;
grant execute on function public.save_expense(jsonb, jsonb) to authenticated;


-- -----------------------------------------------------------------------------
-- sync_subscriptions: la app la llama al abrirse. Devuelve cuántos cobros registró.
--  1. La primera vez de cada usuario, convierte sus gastos de la categoría Suscripciones en
--     suscripciones (agrupados por descripción). Los gastos conservan monto, fecha y tipo; solo
--     se enlazan. Con cobro en los últimos 35 días = activa; si no, queda cancelada.
--  2. Registra los cobros vencidos (con sus compartidos, pendientes de pago), cada uno con su fecha, aunque hayan pasado varios meses.
-- p_timezone (p. ej. 'America/Lima') define qué día es "hoy" para el usuario.
-- -----------------------------------------------------------------------------

create or replace function public.sync_subscriptions(p_timezone text)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_uid   uuid := auth.uid();
    v_today date := (now() at time zone p_timezone)::date;
    v_group record;
    v_sub   public.subscriptions;
    v_id    uuid;
    v_count integer := 0;
begin
    if v_uid is null then
        raise exception 'No autenticado' using errcode = '42501';
    end if;
    -- Dos dispositivos a la vez: el segundo espera y ya no encuentra nada vencido.
    perform pg_advisory_xact_lock(hashtextextended('sync_subscriptions:' || v_uid::text, 0));

    if not exists (select 1 from public.subscription_imports where user_id = v_uid) then
        for v_group in
            select distinct on (x.key)
                   x.id, x.key, x.category_id, x.note, x.amount_cents, x.spent_at,
                   (x.spent_at at time zone p_timezone)::date as charged_on
            from (
                select e.*, lower(trim(coalesce(e.note, ''))) as key
                from public.expenses e
                join public.categories c on c.id = e.category_id
                where e.user_id = v_uid and e.subscription_id is null
                  and c.is_default and c.name = 'Suscripciones'
            ) x
            order by x.key, x.spent_at desc
        loop
            insert into public.subscriptions
                (category_id, name, amount_cents, kind, charge_day, next_charge_on, cancelled_at, shares)
            values (
                v_group.category_id, nullif(trim(v_group.note), ''), v_group.amount_cents, 'variable',
                extract(day from v_group.charged_on)::integer,
                public.next_charge_date(v_group.charged_on, extract(day from v_group.charged_on)::integer),
                case when v_group.spent_at < now() - interval '35 days' then now() end,
                public.expense_shares(v_group.id)
            )
            returning id into v_id;

            update public.expenses e set subscription_id = v_id
            where e.user_id = v_uid and e.subscription_id is null
              and e.category_id = v_group.category_id
              and lower(trim(coalesce(e.note, ''))) = v_group.key;
        end loop;
        insert into public.subscription_imports (user_id) values (v_uid);
    end if;

    for v_sub in
        select * from public.subscriptions
        where user_id = v_uid and cancelled_at is null and next_charge_on <= v_today
        for update
    loop
        while v_sub.next_charge_on <= v_today loop
            insert into public.expenses (category_id, amount_cents, kind, note, spent_at, subscription_id)
            values (
                v_sub.category_id, v_sub.amount_cents, v_sub.kind, v_sub.name,
                -- Medianoche local: un cobro de hoy nunca queda en el futuro.
                v_sub.next_charge_on::timestamp at time zone p_timezone,
                v_sub.id
            )
            returning id into v_id;
            insert into public.debts (expense_id, counterparty_name, amount_cents, direction)
            select v_id, x ->> 'counterparty_name',
                   -- "Le debo" es siempre el cobro completo.
                   case x ->> 'direction' when 'i_owe_them' then v_sub.amount_cents
                        else (x ->> 'amount_cents')::integer end,
                   x ->> 'direction'
            from jsonb_array_elements(v_sub.shares) x;
            v_sub.next_charge_on := public.next_charge_date(v_sub.next_charge_on, v_sub.charge_day);
            v_count := v_count + 1;
        end loop;
        update public.subscriptions set next_charge_on = v_sub.next_charge_on where id = v_sub.id;
    end loop;

    return v_count;
end;
$$;

revoke execute on function public.sync_subscriptions(text) from public, anon;
grant execute on function public.sync_subscriptions(text) to authenticated;


-- -----------------------------------------------------------------------------
-- set_subscription_active: cancela (los cobros anteriores se conservan) o reactiva.
-- Al reactivar, el próximo cobro es el siguiente día de cobro futuro: no se cobra lo atrasado.
-- -----------------------------------------------------------------------------

create or replace function public.set_subscription_active(p_id uuid, p_active boolean, p_timezone text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_today date := (now() at time zone p_timezone)::date;
    v_sub   public.subscriptions;
begin
    select * into v_sub from public.subscriptions where id = p_id for update;
    if not found then
        raise exception 'Suscripción no encontrada' using errcode = 'P0002';
    end if;
    if not p_active then
        update public.subscriptions set cancelled_at = coalesce(cancelled_at, now()) where id = p_id;
    elsif v_sub.cancelled_at is not null then
        while v_sub.next_charge_on <= v_today loop
            v_sub.next_charge_on := public.next_charge_date(v_sub.next_charge_on, v_sub.charge_day);
        end loop;
        update public.subscriptions
        set cancelled_at = null, next_charge_on = v_sub.next_charge_on where id = p_id;
    end if;
end;
$$;

revoke execute on function public.set_subscription_active(uuid, boolean, text) from public, anon;
grant execute on function public.set_subscription_active(uuid, boolean, text) to authenticated;


-- -----------------------------------------------------------------------------
-- delete_my_account: el usuario elimina su propia cuenta (requisito de App Store).
-- Borra la fila de auth.users; categorías, gastos y compartidos se van en cascada.
-- SECURITY DEFINER porque un usuario normal no puede tocar auth.users; solo borra auth.uid().
-- -----------------------------------------------------------------------------

create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_uid uuid := auth.uid();
begin
    if v_uid is null then
        raise exception 'No autenticado' using errcode = '42501';
    end if;
    delete from auth.users where id = v_uid;
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;


-- -----------------------------------------------------------------------------
-- Categorías por defecto: se siembran al crear un usuario (trigger en auth.users).
-- Los nombres se guardan en español; la app los traduce al mostrarlos.
-- -----------------------------------------------------------------------------

create or replace function public.seed_default_categories(p_user_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.categories (user_id, name, color_hex, icon, is_default, created_at)
    select p_user_id, d.name, d.color_hex, d.icon, true, now() + d.pos * interval '1 millisecond'
    from (values
        (1, 'Comida',        '#FF6B35', 'fork.knife'),
        (2, 'Supermercado',  '#2EC4B6', 'cart'),
        (3, 'Transporte',    '#3A86FF', 'car'),
        (4, 'Hogar',         '#8338EC', 'house'),
        (5, 'Suscripciones', '#5E60CE', 'repeat'),
        (6, 'Salud',         '#FF006E', 'cross.case'),
        (7, 'Ocio',          '#FFBE0B', 'gamecontroller'),
        (8, 'Otros',         '#8E8E93', 'ellipsis.circle')
    ) as d (pos, name, color_hex, icon)
    on conflict (user_id, name) do nothing;
$$;

-- Solo la usa el trigger; nadie la puede llamar desde la API.
revoke execute on function public.seed_default_categories(uuid) from public, anon, authenticated;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform public.seed_default_categories(new.id);
    return new;
end;
$$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- Usuarios que ya existían antes de correr este script también reciben sus categorías.
select public.seed_default_categories(id) from auth.users;
