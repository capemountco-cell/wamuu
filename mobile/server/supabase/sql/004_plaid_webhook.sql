-- Remembers which Plaid items already point their webhook at wamu-api.
alter table wamu_items add column if not exists webhook_set boolean not null default false;
