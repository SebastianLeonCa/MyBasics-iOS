-- Pruebas de suscripciones. NO ejecutar en Supabase: usa supabase/tests/run.sh (Postgres temporal).
\set ON_ERROR_STOP on
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';

create function pg_temp.ok(p boolean, msg text) returns void language plpgsql as $$
begin if p is not true then raise exception 'FALLA: %', msg; end if; raise notice 'ok: %', msg; end $$;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'America/Lima')::date $$;

-- Fechas
select pg_temp.ok(public.next_charge_date('2027-01-31', 31) = '2027-02-28', '31 ene -> 28 feb');
select pg_temp.ok(public.next_charge_date('2027-02-28', 31) = '2027-03-31', '28 feb -> vuelve al 31');
select pg_temp.ok(public.next_charge_date('2028-01-30', 30) = '2028-02-29', 'bisiesto');
select pg_temp.ok(public.next_charge_date('2026-12-15', 15) = '2027-01-15', 'cambio de año');

-- Importación
create temp table before as select id, amount_cents, kind, note, spent_at from public.expenses;
select public.sync_subscriptions('America/Lima') as cobros \gset
select pg_temp.ok((select count(*) from public.subscriptions) = 3, 'agrupa por descripcion: Netflix, iCloud, vieja');
select pg_temp.ok((select count(*) from public.subscriptions where cancelled_at is null) = 2, 'solo las recientes quedan activas');
select pg_temp.ok((select bool_and(kind = 'variable') from public.subscriptions), 'nuevos cobros variables');
select pg_temp.ok(not exists (select 1 from before b left join public.expenses e using (id)
    where e.id is null or (e.amount_cents, e.kind, e.spent_at) is distinct from (b.amount_cents, b.kind, b.spent_at)
       or e.note is distinct from b.note), 'gastos anteriores intactos');
select pg_temp.ok((select charge_day from public.subscriptions where lower(name) = 'netflix')
    = extract(day from pg_temp.today() - 3), 'dia de cobro en la zona horaria del usuario');
select pg_temp.ok((select amount_cents from public.subscriptions where lower(name) = 'netflix') = 1600, 'usa el ultimo monto');
select pg_temp.ok((select count(*) from public.expenses where note = 'Vieja') = 1, 'la cancelada no cobra');
select pg_temp.ok((select subscription_id is null from public.expenses where note = 'Almuerzo'), 'otras categorias no se tocan');
select pg_temp.ok((select count(*) from public.expenses) = (select count(*) from before) + :cobros, 'solo agrega los cobros informados');
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0, 'segunda llamada no duplica');

-- Crear desde un gasto y ponerse al dia
select public.save_expense(jsonb_build_object('id', '10000000-0000-0000-0000-000000000001',
    'category_id', (select id from public.categories where name = 'Ocio'), 'amount_cents', 999, 'kind', 'variable',
    'note', 'Spotify', 'spent_at', (pg_temp.today() - interval '3 months')::timestamp at time zone 'America/Lima',
    'starts_subscription', true, 'timezone', 'America/Lima'));
select pg_temp.ok((select count(*) from public.subscriptions where name = 'Spotify') = 1, 'marcar crea la suscripcion');
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 3, 'registra los 3 meses atrasados');
select pg_temp.ok((select max(spent_at) <= now() from public.expenses where note = 'Spotify'), 'ningun cobro en el futuro');
select pg_temp.ok((select next_charge_on > pg_temp.today() from public.subscriptions where name = 'Spotify'), 'proximo cobro futuro');

-- La app anterior edita el gasto (sin campos nuevos): conserva el enlace
select public.save_expense(jsonb_build_object('id', '10000000-0000-0000-0000-000000000001',
    'category_id', (select id from public.categories where name = 'Ocio'), 'amount_cents', 1000, 'note', 'Spotify'));
select pg_temp.ok((select subscription_id is not null from public.expenses
    where id = '10000000-0000-0000-0000-000000000001'), 'app anterior conserva el enlace');

-- Borrar un cobro suelto no lo recrea
delete from public.expenses where id = '10000000-0000-0000-0000-000000000001';
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0, 'borrar un cobro no lo recrea');

-- Cancelar y reactivar
select id as sid from public.subscriptions where name = 'Spotify' \gset
select public.set_subscription_active(:'sid', false, 'America/Lima');
update public.subscriptions set next_charge_on = (next_charge_on - interval '2 months')::date where id = :'sid';
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0, 'cancelada no cobra');
select pg_temp.ok((select count(*) from public.expenses where subscription_id = :'sid') = 3, 'cancelar conserva el historial');
select public.set_subscription_active(:'sid', true, 'America/Lima');
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0, 'reactivar no cobra lo atrasado');

-- Compartidos
select pg_temp.ok((select shares = '[{"counterparty_name":"Juan","amount_cents":800,"direction":"they_owe_me"}]'
    from public.subscriptions where lower(name) = 'netflix'), 'importar conserva con quien se comparte');
select public.save_expense(jsonb_build_object('id', '10000000-0000-0000-0000-000000000002',
    'category_id', (select id from public.categories where name = 'Ocio'), 'amount_cents', 900, 'note', 'Familiar',
    'spent_at', (pg_temp.today() - interval '1 month')::timestamp at time zone 'America/Lima',
    'starts_subscription', true, 'timezone', 'America/Lima'),
    '[{"counterparty_name":"Ana","amount_cents":300,"direction":"they_owe_me","is_settled":true},
      {"counterparty_name":"Luis","amount_cents":600,"direction":"they_owe_me"}]');
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 1, 'cobro compartido registrado');
select pg_temp.ok((select count(*) = 2 and sum(d.amount_cents) = 900 and not bool_or(d.is_settled)
    from public.debts d join public.expenses e on e.id = d.expense_id
    where e.note = 'Familiar' and e.id <> '10000000-0000-0000-0000-000000000002'), 'deudas repetidas y pendientes (100% permitido)');
do $$ begin
    perform public.save_expense(jsonb_build_object('category_id', (select id from public.categories where name = 'Ocio'),
        'amount_cents', 100), '[{"counterparty_name":"A","amount_cents":60,"direction":"they_owe_me"},
        {"counterparty_name":"B","amount_cents":60,"direction":"they_owe_me"}]');
    raise exception 'FALLA: acepto deudas mayores al total';
exception when check_violation then raise notice 'ok: rechaza deudas mayores al total'; end $$;

-- Limpiar canceladas
select count(*) as antes from public.expenses \gset
delete from public.subscriptions where name = 'Familiar';
select pg_temp.ok(exists (select 1 from public.subscriptions where name = 'Familiar'), 'una activa no se puede borrar');
select id as fid from public.subscriptions where name = 'Familiar' \gset
select public.set_subscription_active(:'fid', false, 'America/Lima');
delete from public.subscriptions where name = 'Familiar';
select pg_temp.ok(not exists (select 1 from public.subscriptions where name = 'Familiar'), 'una cancelada si');
select pg_temp.ok((select count(*) from public.expenses) = :antes, 'limpiar conserva los gastos');
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0
    and not exists (select 1 from public.subscriptions where name = 'Familiar'), 'lo limpiado no vuelve');

-- Otro usuario
select set_config('test.sid', :'sid', false);
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select pg_temp.ok((select count(*) from public.subscriptions) = 0, 'RLS: no ve suscripciones ajenas');
do $$ begin
    insert into public.expenses (category_id, amount_cents, subscription_id)
    select id, 100, current_setting('test.sid')::uuid from public.categories limit 1;
    raise exception 'FALLA: enlazo una suscripcion ajena';
exception when insufficient_privilege then raise notice 'ok: RLS: no enlaza suscripciones ajenas'; end $$;
select pg_temp.ok(public.sync_subscriptions('America/Lima') = 0, 'usuario sin datos');

-- Eliminar la cuenta
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.delete_my_account();
reset role;
select pg_temp.ok(not exists (select 1 from public.subscriptions)
    and not exists (select 1 from public.expenses), 'eliminar cuenta borra todo');
