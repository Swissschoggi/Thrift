-- Security/perf tuning for the account policies.

alter function public.set_updated_at() set search_path = public;

-- Supabase's auto-RLS event trigger function is not meant to be callable over
-- the Data API.
do $$
begin
    if to_regprocedure('public.rls_auto_enable()') is not null then
        execute 'revoke execute on function public.rls_auto_enable() from public, anon, authenticated';
    end if;
end $$;

-- Recreate the policies with (select auth.uid()) so auth.uid() is evaluated
-- once per statement instead of once per row.

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
    on public.profiles for insert
    to authenticated
    with check (id = (select auth.uid()));

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
    on public.profiles for update
    to authenticated
    using (id = (select auth.uid()))
    with check (id = (select auth.uid()));

drop policy if exists "community_shops_insert_authenticated" on public.community_shops;
create policy "community_shops_insert_authenticated"
    on public.community_shops for insert
    to authenticated
    with check (created_by = (select auth.uid()));

drop policy if exists "community_shops_update_authenticated" on public.community_shops;
create policy "community_shops_update_authenticated"
    on public.community_shops for update
    to authenticated
    using (true)
    with check (
        created_by is null
        or created_by = (select auth.uid())
        or created_by = (
            select cs.created_by
            from public.community_shops cs
            where cs.id = community_shops.id
        )
    );

drop policy if exists "shop_reports_insert_authenticated" on public.shop_reports;
create policy "shop_reports_insert_authenticated"
    on public.shop_reports for insert
    to authenticated
    with check (user_id = (select auth.uid()));

drop policy if exists "shop_reports_update_own" on public.shop_reports;
create policy "shop_reports_update_own"
    on public.shop_reports for update
    to authenticated
    using (user_id = (select auth.uid()))
    with check (user_id = (select auth.uid()));

drop policy if exists "shop_issue_reports_read_own" on public.shop_issue_reports;
create policy "shop_issue_reports_read_own"
    on public.shop_issue_reports for select
    to authenticated
    using (user_id = (select auth.uid()));

drop policy if exists "shop_issue_reports_insert_authenticated" on public.shop_issue_reports;
create policy "shop_issue_reports_insert_authenticated"
    on public.shop_issue_reports for insert
    to authenticated
    with check (user_id = (select auth.uid()));
