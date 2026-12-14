-- Apple push: each person's phone push token and which pushes they want
-- ({"myActivity": true, "partnerActivity": true, "messages": true}).
alter table public.wamu_members add column if not exists apns_token text;
alter table public.wamu_members add column if not exists push_prefs jsonb;
