-- Preferencias de configuración y rutas locales de portada son por dispositivo:
-- se limpian de la nube y no se vuelven a aceptar por la RPC de playlists.

update public.profiles
set preferences = preferences - array[
  'locale',
  'shuffle_enabled',
  'repeat_mode',
  'radio_enabled',
  'crossfade_seconds',
  'skip_silence',
  'lyrics_sweep',
  'player_animation',
  'volume',
  'cache_max_size_mb',
  'sidebar_grid_mode',
  'flat_playlist_header',
  'queue_open'
]
where preferences ?| array[
  'locale',
  'shuffle_enabled',
  'repeat_mode',
  'radio_enabled',
  'crossfade_seconds',
  'skip_silence',
  'lyrics_sweep',
  'player_animation',
  'volume',
  'cache_max_size_mb',
  'sidebar_grid_mode',
  'flat_playlist_header',
  'queue_open'
];

update public.playlists
set cover_url = null
where cover_url is not null;

update public.listen_sessions
set playlist_cover_url = null
where playlist_cover_url is not null;

update public.user_recaps
set top_playlists = coalesce(
  (
    select jsonb_agg(elem - 'cover_url' order by ord)
    from jsonb_array_elements(top_playlists) with ordinality as t(elem, ord)
  ),
  '[]'::jsonb
)
where jsonb_typeof(top_playlists) = 'array';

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
    user_id, name, description, is_favorites, tracks, created_at, updated_at
  )
  select
    v_uid,
    coalesce(p ->> 'name', ''),
    nullif(p ->> 'description', ''),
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
