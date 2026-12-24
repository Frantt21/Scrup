-- Sesiones de escucha del recap: chunks inmutables para sincronizar entre
-- dispositivos y calcular totales/tops en cada cliente.
-- La identidad global es (user_id, id): `id` es el sync_id generado al
-- escuchar, por lo que un chunk no se duplica aunque se suba varias veces.

create table if not exists public.listen_sessions (
  id text not null,
  user_id uuid not null references public.profiles (id) on delete cascade,
  track_id text not null,
  title text not null default '',
  artist text not null default '',
  duration_seconds integer,
  album text,
  thumbnail_url text,
  playlist_key text,
  playlist_name text,
  playlist_cover_url text,
  seconds integer not null check (seconds > 0),
  listened_at timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (user_id, id)
);

create index if not exists listen_sessions_user_listened_idx
  on public.listen_sessions (user_id, listened_at desc);

alter table public.listen_sessions enable row level security;

drop policy if exists "listen_sessions_select_own" on public.listen_sessions;
create policy "listen_sessions_select_own"
  on public.listen_sessions for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "listen_sessions_insert_own" on public.listen_sessions;
create policy "listen_sessions_insert_own"
  on public.listen_sessions for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "listen_sessions_update_own" on public.listen_sessions;
create policy "listen_sessions_update_own"
  on public.listen_sessions for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "listen_sessions_delete_own" on public.listen_sessions;
create policy "listen_sessions_delete_own"
  on public.listen_sessions for delete
  to authenticated
  using (auth.uid() = user_id);

-- Migración de datos: los chunks que se habían guardado provisionalmente en
-- profiles.preferences->'recap_sessions' pasan a la tabla dedicada.
insert into public.listen_sessions (
  user_id, id, track_id, title, artist, duration_seconds, album,
  thumbnail_url, playlist_key, playlist_name, playlist_cover_url,
  seconds, listened_at
)
select
  p.id,
  s.item ->> 'id',
  coalesce(s.item ->> 'track_id', ''),
  coalesce(s.item ->> 'title', ''),
  coalesce(s.item ->> 'artist', ''),
  (s.item ->> 'duration_seconds')::integer,
  nullif(s.item ->> 'album', ''),
  nullif(s.item ->> 'thumbnail_url', ''),
  nullif(s.item ->> 'playlist_key', ''),
  nullif(s.item ->> 'playlist_name', ''),
  nullif(s.item ->> 'playlist_cover_url', ''),
  (s.item ->> 'seconds')::integer,
  (s.item ->> 'listened_at')::timestamptz
from public.profiles p
cross join lateral jsonb_array_elements(
  case
    when jsonb_typeof(p.preferences -> 'recap_sessions') = 'array'
      then p.preferences -> 'recap_sessions'
    else '[]'::jsonb
  end
) as s(item)
where coalesce(s.item ->> 'id', '') <> ''
  and coalesce(s.item ->> 'track_id', '') <> ''
  and coalesce((s.item ->> 'seconds')::integer, 0) > 0
  and (s.item ->> 'listened_at') is not null
on conflict (user_id, id) do nothing;
