-- WAMU backend schema. Every table is locked with row level security and no policies,
-- so only the wamu-api edge function (service role) can read or write it.
create extension if not exists pgcrypto;

create table if not exists public.wamu_households (
  id uuid primary key default gen_random_uuid(),
  invite_code text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.wamu_members (
  id uuid primary key default gen_random_uuid(),
  household_id uuid references public.wamu_households(id) on delete set null,
  name text not null,
  token_hash text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.wamu_items (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.wamu_households(id) on delete cascade,
  member_id uuid not null references public.wamu_members(id) on delete cascade,
  plaid_item_id text not null unique,
  access_token text not null,
  institution text,
  sync_cursor text,
  created_at timestamptz not null default now()
);

create table if not exists public.wamu_accounts (
  id text primary key,
  item_id uuid not null references public.wamu_items(id) on delete cascade,
  household_id uuid not null references public.wamu_households(id) on delete cascade,
  member_id uuid not null references public.wamu_members(id) on delete cascade,
  name text not null,
  mask text,
  institution text,
  type text not null,
  subtype text,
  current_balance numeric,
  available_balance numeric,
  is_joint boolean not null default false,
  updated_at timestamptz not null default now()
);

create table if not exists public.wamu_transactions (
  id text primary key,
  account_id text not null references public.wamu_accounts(id) on delete cascade,
  household_id uuid not null references public.wamu_households(id) on delete cascade,
  amount numeric not null,
  date date not null,
  name text not null,
  merchant_name text,
  category_primary text,
  category_detailed text,
  pending boolean not null default false,
  reviewed boolean not null default false,
  removed boolean not null default false,
  updated_at timestamptz not null default now()
);
create index if not exists wamu_transactions_household_updated on public.wamu_transactions (household_id, updated_at);

create table if not exists public.wamu_messages (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.wamu_households(id) on delete cascade,
  transaction_id text not null,
  member_id uuid not null references public.wamu_members(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists wamu_messages_household_created on public.wamu_messages (household_id, created_at);

alter table public.wamu_households enable row level security;
alter table public.wamu_members enable row level security;
alter table public.wamu_items enable row level security;
alter table public.wamu_accounts enable row level security;
alter table public.wamu_transactions enable row level security;
alter table public.wamu_messages enable row level security;
