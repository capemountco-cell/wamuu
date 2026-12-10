-- Notifications sent by the server, so alerts arrive while the app is closed.
-- wamu_push_targets: where to reach each person's phone. kind 'apns' holds an APNs device token,
-- kind 'ntfy' a private ntfy topic. prefs mirrors the phone's notification switches and low-balance line.
create table if not exists public.wamu_push_targets (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.wamu_members(id) on delete cascade,
  kind text not null check (kind in ('apns', 'ntfy')),
  address text not null,
  apns_env text check (apns_env in ('development', 'production')),
  prefs jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (kind, address)
);
create index if not exists wamu_push_targets_member on public.wamu_push_targets (member_id);
alter table public.wamu_push_targets enable row level security;

-- One row per notification already sent, so Plaid's webhook and the app's own sync never both notify.
-- Rows older than 30 days are cleared by the function.
create table if not exists public.wamu_push_sent (
  member_id uuid not null references public.wamu_members(id) on delete cascade,
  key text not null,
  created_at timestamptz not null default now(),
  primary key (member_id, key)
);
create index if not exists wamu_push_sent_created on public.wamu_push_sent (created_at);
alter table public.wamu_push_sent enable row level security;
