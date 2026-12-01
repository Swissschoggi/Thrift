alter table public.community_shops
    add column if not exists opening_hours text,
    add column if not exists schedule_notes text,
    add column if not exists public_notes text;

drop policy if exists "community_shops_insert" on public.community_shops;
drop policy if exists "community_shops_update" on public.community_shops;

create policy "community_shops_insert"
    on public.community_shops for insert
    with check (true);

create policy "community_shops_update"
    on public.community_shops for update
    using (true)
    with check (true);

revoke delete on public.community_shops from anon, authenticated;
grant select, insert, update on public.community_shops to anon, authenticated;

create table if not exists public.shop_issue_reports (
    id uuid primary key default gen_random_uuid(),
    shop_id text not null,
    shop_name text,
    device_id text not null,
    reason text not null,
    note text,
    created_at timestamptz not null default now()
);

create index if not exists shop_issue_reports_shop_id_idx
    on public.shop_issue_reports (shop_id);

alter table public.shop_issue_reports enable row level security;

drop policy if exists "shop_issue_reports_read" on public.shop_issue_reports;
drop policy if exists "shop_issue_reports_insert" on public.shop_issue_reports;

create policy "shop_issue_reports_read"
    on public.shop_issue_reports for select
    using (true);

create policy "shop_issue_reports_insert"
    on public.shop_issue_reports for insert
    with check (true);

revoke delete on public.shop_issue_reports from anon, authenticated;
grant usage on schema public to anon, authenticated;
grant select, insert on public.shop_issue_reports to anon, authenticated;
