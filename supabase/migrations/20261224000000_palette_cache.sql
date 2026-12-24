-- Paletas de artwork (acento + trio) sincronizadas entre dispositivos.
-- `artwork_key` se guarda sin caracteres de control:
--   accent:<canonical> | trio:<canonical> | raw:<key>
-- Los colores ARGB se guardan como bigint (0..4294967295).

create table if not exists public.palette_cache (
  user_id uuid not null references public.profiles (id) on delete cascade,
  artwork_key text not null,
  c1 bigint not null,
  c2 bigint,
  c3 bigint,
  used_at timestamptz not null default now(),
  primary key (user_id, artwork_key)
);

alter table public.palette_cache enable row level security;

drop policy if exists "palette_cache_select_own" on public.palette_cache;
create policy "palette_cache_select_own"
  on public.palette_cache for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "palette_cache_insert_own" on public.palette_cache;
create policy "palette_cache_insert_own"
  on public.palette_cache for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "palette_cache_update_own" on public.palette_cache;
create policy "palette_cache_update_own"
  on public.palette_cache for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "palette_cache_delete_own" on public.palette_cache;
create policy "palette_cache_delete_own"
  on public.palette_cache for delete
  to authenticated
  using (auth.uid() = user_id);

create or replace function public.sync_user_palettes(p_palettes jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;

  delete from public.palette_cache where user_id = v_uid;

  insert into public.palette_cache (
    user_id, artwork_key, c1, c2, c3, used_at
  )
  select
    v_uid,
    coalesce(p ->> 'artwork_key', ''),
    coalesce((p ->> 'c1')::bigint, 0),
    nullif(p ->> 'c2', '')::bigint,
    nullif(p ->> 'c3', '')::bigint,
    coalesce((p ->> 'used_at')::timestamptz, now())
  from jsonb_array_elements(coalesce(p_palettes, '[]'::jsonb)) as p
  where coalesce(p ->> 'artwork_key', '') <> ''
  on conflict (user_id, artwork_key) do update
  set
    c1 = excluded.c1,
    c2 = excluded.c2,
    c3 = excluded.c3,
    used_at = excluded.used_at;
end;
$$;

revoke all on function public.sync_user_palettes(jsonb) from public;
grant execute on function public.sync_user_palettes(jsonb) to authenticated;
