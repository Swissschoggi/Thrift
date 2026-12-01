-- Public photo reads must not depend on the authenticated-only profiles table.
-- Split the read policy so anon only evaluates the non-hidden predicate.

drop policy if exists "shop_photos_read" on public.shop_photos;
drop policy if exists "shop_photos_public_read" on public.shop_photos;
drop policy if exists "shop_photos_owner_read" on public.shop_photos;
drop policy if exists "shop_photos_admin_read" on public.shop_photos;

create policy "shop_photos_public_read"
    on public.shop_photos for select
    to anon, authenticated
    using (not is_hidden);

create policy "shop_photos_owner_read"
    on public.shop_photos for select
    to authenticated
    using (user_id = (select auth.uid()));

create policy "shop_photos_admin_read"
    on public.shop_photos for select
    to authenticated
    using (
        exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.is_admin
        )
    );
