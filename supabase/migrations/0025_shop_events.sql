-- Temporary pop-ups and events. Rows stay in the table but expire from reads
-- once their end date passes, so they disappear from the app automatically.

create table if not exists public.shop_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null default auth.uid()
        references auth.users (id) on delete cascade,
    title text not null,
    details text,
    kind text not null default 'pop_up',
    latitude double precision not null,
    longitude double precision not null,
    location_name text not null,
    address text,
    start_date timestamptz not null,
    end_date timestamptz not null,
    shop_id text,
    shop_name text,
    created_at timestamptz not null default now(),
    check (end_date >= start_date),
    check (kind in ('pop_up', 'flea_market', 'sale', 'charity', 'community', 'other'))
);

create index if not exists shop_events_end_date_idx
    on public.shop_events (end_date);
create index if not exists shop_events_start_date_idx
    on public.shop_events (start_date);
create index if not exists shop_events_shop_id_idx
    on public.shop_events (shop_id);

alter table public.shop_events enable row level security;

drop policy if exists "shop_events_read" on public.shop_events;
drop policy if exists "shop_events_insert_own" on public.shop_events;
drop policy if exists "shop_events_update_own" on public.shop_events;
drop policy if exists "shop_events_delete_own" on public.shop_events;

-- Anyone, including signed-out visitors, can see events that have not ended.
-- Once end_date passes the row is no longer returned, so it disappears.
create policy "shop_events_read"
    on public.shop_events for select
    using (end_date >= now());

create policy "shop_events_insert_own"
    on public.shop_events for insert
    to authenticated
    with check (user_id = (select auth.uid()));

create policy "shop_events_update_own"
    on public.shop_events for update
    to authenticated
    using (user_id = (select auth.uid()))
    with check (user_id = (select auth.uid()));

create policy "shop_events_delete_own"
    on public.shop_events for delete
    to authenticated
    using (user_id = (select auth.uid()));

revoke all on public.shop_events from anon, authenticated;
grant select on public.shop_events to anon;
grant select, insert, update, delete on public.shop_events to authenticated;

-- Optional housekeeping: schedule this from pg_cron to physically clear old
-- rows. Reads already hide them, so this only keeps the table tidy.
create or replace function public.prune_shop_events()
returns void
language sql
security definer
set search_path = public
as $$
    delete from public.shop_events
    where end_date < now() - interval '60 days';
$$;

revoke execute on function public.prune_shop_events() from public, anon, authenticated;
