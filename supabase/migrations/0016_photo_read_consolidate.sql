-- One public policy for anon, one combined policy for authenticated users.

drop policy if exists "shop_photos_public_read" on public.shop_photos;
drop policy if exists "shop_photos_owner_read" on public.shop_photos;
drop policy if exists "shop_photos_admin_read" on public.shop_photos;
drop policy if exists "shop_photos_authenticated_read" on public.shop_photos;

create policy "shop_photos_public_read"
    on public.shop_photos for select
    to anon
    using (not is_hidden);

create policy "shop_photos_authenticated_read"
    on public.shop_photos for select
    to authenticated
    using (
        not is_hidden
        or user_id = (select auth.uid())
        or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.is_admin
        )
    );
