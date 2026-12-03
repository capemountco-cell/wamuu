-- Profile color and photo for each person, and splitting for shared transactions.
alter table public.wamu_members add column if not exists color text;
alter table public.wamu_members add column if not exists avatar text;
alter table public.wamu_transactions add column if not exists split_percent smallint check (split_percent between 1 and 100);
alter table public.wamu_transactions add column if not exists settled boolean not null default false;
