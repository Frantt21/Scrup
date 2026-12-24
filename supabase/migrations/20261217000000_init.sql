-- Esquema inicial de Scrup en Supabase.
-- Ejecutar una sola vez en el SQL Editor del proyecto.
--
-- Seguridad:
-- - `profiles` es pública pero NO contiene email ni datos de auth.
-- - Las playlists y el recap son visibles públicamente (perfil público),
--   pero solo el dueño puede escribir.
-- - La app nunca usa la SECRET_KEY (service_role) ni el JWT secret.

create extension if not exists pgcrypto;

-- ── Perfiles públicos (sin email) + preferencias ─────────────────────────
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null check (username ~ '^[a-z0-9_]{3,20}$'),
  nickname text not null check (char_length(trim(nickname)) between 1 and 60),
  avatar_url text,
  preferences jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_key unique (username)
);

alter table public.profiles enable row level security;

drop policy if exists "profiles_select_public" on public.profiles;
create policy "profiles_select_public"
  on public.profiles for select
  to anon, authenticated
  using (true);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- ── Crea el perfil automáticamente al registrarse ────────────────────────
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_username text;
  v_nickname text;
begin
  v_username := lower(trim(coalesce(new.raw_user_meta_data ->> 'username', '')));
  v_nickname := trim(coalesce(new.raw_user_meta_data ->> 'nickname', ''));

  if v_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'invalid_username' using errcode = '23514';
  end if;
  if char_length(v_nickname) < 1 or char_length(v_nickname) > 60 then
    raise exception 'invalid_nickname' using errcode = '23514';
  end if;

  insert into public.profiles (id, username, nickname)
  values (new.id, v_username, v_nickname);

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ── Login con usuario: resuelve el email solo en el servidor ─────────────
-- Permite iniciar sesión escribiendo usuario o correo sin exponer el email
-- en la tabla pública `profiles`.
create or replace function public.login_email_for_username(p_username text)
returns text
language sql
stable
security definer
set search_path = public, auth
as $$
  select u.email
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.username = lower(trim(p_username))
  limit 1;
$$;

revoke all on function public.login_email_for_username(text) from public;
grant execute on function public.login_email_for_username(text) to anon, authenticated;

-- ── Playlists del usuario (creadas + favoritos) ──────────────────────────
create table if not exists public.playlists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  name text not null,
  description text,
  cover_url text,
  is_favorites boolean not null default false,
  tracks jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists playlists_user_id_idx on public.playlists (user_id);
create unique index if not exists playlists_single_favorites_idx
  on public.playlists (user_id) where is_favorites;

alter table public.playlists enable row level security;

drop policy if exists "playlists_select_public" on public.playlists;
create policy "playlists_select_public"
  on public.playlists for select
  to anon, authenticated
  using (true);

drop policy if exists "playlists_insert_own" on public.playlists;
create policy "playlists_insert_own"
  on public.playlists for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "playlists_update_own" on public.playlists;
create policy "playlists_update_own"
  on public.playlists for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "playlists_delete_own" on public.playlists;
create policy "playlists_delete_own"
  on public.playlists for delete
  to authenticated
  using (auth.uid() = user_id);

-- Reemplazo atómico de las playlists del usuario (la app hace push de su
-- estado local; funciona offline y sincroniza cuando hay red).
create or replace function public.sync_user_playlists(p_playlists jsonb)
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

  delete from public.playlists where user_id = v_uid;

  insert into public.playlists (
    user_id, name, description, cover_url, is_favorites, tracks, created_at, updated_at
  )
  select
    v_uid,
    coalesce(p ->> 'name', ''),
    nullif(p ->> 'description', ''),
    nullif(p ->> 'cover_url', ''),
    coalesce((p ->> 'is_favorites')::boolean, false),
    coalesce(p -> 'tracks', '[]'::jsonb),
    coalesce((p ->> 'created_at')::timestamptz, now()),
    now()
  from jsonb_array_elements(coalesce(p_playlists, '[]'::jsonb)) as p
  where coalesce(p ->> 'name', '') <> '';
end;
$$;

revoke all on function public.sync_user_playlists(jsonb) from public;
grant execute on function public.sync_user_playlists(jsonb) to authenticated;

-- ── Recap de escucha (agregado por periodo) ──────────────────────────────
create table if not exists public.user_recaps (
  user_id uuid not null references public.profiles (id) on delete cascade,
  period text not null check (period in ('all', 'month', 'week')),
  total_seconds bigint not null default 0,
  top_tracks jsonb not null default '[]'::jsonb,
  top_artists jsonb not null default '[]'::jsonb,
  top_playlists jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, period)
);

alter table public.user_recaps enable row level security;

drop policy if exists "user_recaps_select_own" on public.user_recaps;
create policy "user_recaps_select_own"
  on public.user_recaps for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "user_recaps_insert_own" on public.user_recaps;
create policy "user_recaps_insert_own"
  on public.user_recaps for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "user_recaps_update_own" on public.user_recaps;
create policy "user_recaps_update_own"
  on public.user_recaps for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "user_recaps_delete_own" on public.user_recaps;
create policy "user_recaps_delete_own"
  on public.user_recaps for delete
  to authenticated
  using (auth.uid() = user_id);
