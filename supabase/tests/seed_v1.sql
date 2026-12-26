-- Datos como los que dejó la v1.0 (se insertan ANTES de la migración).
insert into auth.users values ('00000000-0000-0000-0000-00000000000a'), ('00000000-0000-0000-0000-00000000000b');
insert into public.expenses (user_id, category_id, amount_cents, kind, note, spent_at)
select c.user_id, c.id, d.cents, d.kind, d.note,
       -- 23:30 en Lima ya es el día siguiente en UTC: detecta errores de zona horaria.
       (((now() at time zone 'America/Lima')::date - d.days_ago) + time '23:30') at time zone 'America/Lima'
from (values
    ('Suscripciones', 1500, 'fixed', 'Netflix', 33),
    ('Suscripciones', 1600, 'fixed', 'netflix ', 3),
    ('Suscripciones', 299, 'fixed', 'iCloud', 34),
    ('Suscripciones', 1399, 'fixed', 'Vieja', 80),
    ('Comida', 1250, 'variable', 'Almuerzo', 1)
) as d (cat, cents, kind, note, days_ago)
join public.categories c on c.name = d.cat and c.user_id = '00000000-0000-0000-0000-00000000000a';
insert into public.debts (expense_id, user_id, counterparty_name, amount_cents, direction, is_settled)
select id, user_id, 'Juan', 800, 'they_owe_me', true from public.expenses where note = 'netflix ';
