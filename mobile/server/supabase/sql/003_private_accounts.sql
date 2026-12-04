-- Private by default. A person's account reaches their partner only when the owner shares that
-- account (wamu_accounts.is_joint) and both people have turned on the joint view.
alter table public.wamu_members add column if not exists sharing_enabled boolean not null default false;
