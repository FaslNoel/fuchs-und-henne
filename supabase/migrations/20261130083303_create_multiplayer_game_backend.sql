create schema if not exists app_private;
revoke all on schema app_private from public, anon, authenticated;

create function app_private.is_valid_position(p_row integer, p_col integer)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_row between 0 and 6
    and p_col between 0 and 6
    and (p_col between 2 and 4 or p_row between 2 and 4);
$$;

create function app_private.step_allowed(
  p_from_row integer,
  p_from_col integer,
  p_to_row integer,
  p_to_col integer
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select not (
    (p_from_row = 1 and p_from_col = 2 and p_to_row = 2 and p_to_col = 1)
    or (p_from_row = 2 and p_from_col = 1 and p_to_row = 1 and p_to_col = 2)
    or (p_from_row = 1 and p_from_col = 4 and p_to_row = 2 and p_to_col = 5)
    or (p_from_row = 2 and p_from_col = 5 and p_to_row = 1 and p_to_col = 4)
    or (p_from_row = 5 and p_from_col = 2 and p_to_row = 4 and p_to_col = 1)
    or (p_from_row = 4 and p_from_col = 1 and p_to_row = 5 and p_to_col = 2)
    or (p_from_row = 5 and p_from_col = 4 and p_to_row = 4 and p_to_col = 5)
    or (p_from_row = 4 and p_from_col = 5 and p_to_row = 5 and p_to_col = 4)
  );
$$;

create function app_private.initial_board()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '[
    [null, null, "hen", "hen", "hen", null, null],
    [null, null, "hen", "hen", "hen", null, null],
    ["hen", "hen", "hen", "hen", "hen", "hen", "hen"],
    [null, null, null, null, null, null, null],
    [null, null, "fox", null, "fox", null, null],
    [null, null, null, null, null, null, null],
    [null, null, null, null, null, null, null]
  ]'::jsonb;
$$;

create function app_private.count_hens(p_board jsonb)
returns integer
language sql
immutable
set search_path = ''
as $$
  select count(*)::integer
  from pg_catalog.generate_series(0, 6) as r(row_index)
  cross join pg_catalog.generate_series(0, 6) as c(col_index)
  where p_board -> r.row_index ->> c.col_index = 'hen';
$$;

create function app_private.has_fox_jump(
  p_board jsonb,
  p_row integer,
  p_col integer
)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_direction record;
  v_middle_row integer;
  v_middle_col integer;
  v_target_row integer;
  v_target_col integer;
begin
  for v_direction in
    select * from (values
      (-1, 0), (1, 0), (0, -1), (0, 1),
      (-1, -1), (-1, 1), (1, -1), (1, 1)
    ) as directions(row_delta, col_delta)
  loop
    v_middle_row := p_row + v_direction.row_delta;
    v_middle_col := p_col + v_direction.col_delta;
    v_target_row := v_middle_row + v_direction.row_delta;
    v_target_col := v_middle_col + v_direction.col_delta;

    if app_private.is_valid_position(v_middle_row, v_middle_col)
      and app_private.is_valid_position(v_target_row, v_target_col)
      and app_private.step_allowed(p_row, p_col, v_middle_row, v_middle_col)
      and app_private.step_allowed(v_middle_row, v_middle_col, v_target_row, v_target_col)
      and p_board -> v_middle_row ->> v_middle_col = 'hen'
      and p_board -> v_target_row ->> v_target_col is null
    then
      return true;
    end if;
  end loop;

  return false;
end;
$$;

create function app_private.has_fox_moves(p_board jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_row integer;
  v_col integer;
  v_direction record;
  v_next_row integer;
  v_next_col integer;
begin
  for v_row in 0..6 loop
    for v_col in 0..6 loop
      if p_board -> v_row ->> v_col = 'fox' then
        for v_direction in
          select * from (values
            (-1, 0), (1, 0), (0, -1), (0, 1),
            (-1, -1), (-1, 1), (1, -1), (1, 1)
          ) as directions(row_delta, col_delta)
        loop
          v_next_row := v_row + v_direction.row_delta;
          v_next_col := v_col + v_direction.col_delta;
          if app_private.is_valid_position(v_next_row, v_next_col)
            and app_private.step_allowed(v_row, v_col, v_next_row, v_next_col)
            and p_board -> v_next_row ->> v_next_col is null
          then
            return true;
          end if;
        end loop;

        if app_private.has_fox_jump(p_board, v_row, v_col) then
          return true;
        end if;
      end if;
    end loop;
  end loop;

  return false;
end;
$$;

create function app_private.has_hen_moves(p_board jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_row integer;
  v_col integer;
  v_direction record;
  v_next_row integer;
  v_next_col integer;
begin
  for v_row in 0..6 loop
    for v_col in 0..6 loop
      if p_board -> v_row ->> v_col = 'hen' then
        for v_direction in
          select * from (values
            (1, 0), (1, -1), (1, 1), (0, -1), (0, 1)
          ) as directions(row_delta, col_delta)
        loop
          v_next_row := v_row + v_direction.row_delta;
          v_next_col := v_col + v_direction.col_delta;
          if app_private.is_valid_position(v_next_row, v_next_col)
            and app_private.step_allowed(v_row, v_col, v_next_row, v_next_col)
            and p_board -> v_next_row ->> v_next_col is null
          then
            return true;
          end if;
        end loop;
      end if;
    end loop;
  end loop;

  return false;
end;
$$;

revoke all on all functions in schema app_private from public, anon, authenticated;

create table public.games (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  invite_code text not null unique,
  is_public boolean not null default false,
  status text not null default 'waiting'
    check (status in ('waiting', 'ready', 'playing', 'completed', 'cancelled')),
  player_one_id uuid not null references auth.users(id) on delete cascade,
  player_two_id uuid references auth.users(id) on delete set null,
  fox_player_id uuid references auth.users(id) on delete set null,
  hen_player_id uuid references auth.users(id) on delete set null,
  board jsonb not null default app_private.initial_board(),
  turn text not null default 'hen' check (turn in ('fox', 'hen')),
  winner text check (winner in ('fox', 'hen')),
  captured integer not null default 0 check (captured >= 0),
  move_count integer not null default 0 check (move_count >= 0),
  must_jump_from jsonb,
  version bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (player_two_id is null or player_two_id <> player_one_id),
  check (fox_player_id is null or fox_player_id in (player_one_id, player_two_id)),
  check (hen_player_id is null or hen_player_id in (player_one_id, player_two_id)),
  check (fox_player_id is null or hen_player_id is null or fox_player_id <> hen_player_id),
  check (winner is null or status = 'completed')
);

create index games_public_waiting_idx
  on public.games (created_at)
  where is_public and status = 'waiting' and player_two_id is null;

create index games_player_one_idx on public.games (player_one_id);
create index games_player_two_idx on public.games (player_two_id) where player_two_id is not null;

alter table public.games enable row level security;

revoke all on public.games from anon, authenticated;
grant select on public.games to authenticated;

create policy "Players and public lobby can read games"
on public.games
for select
to authenticated
using (
  player_one_id = (select auth.uid())
  or player_two_id = (select auth.uid())
  or (is_public and status = 'waiting')
);

create function public.create_game(p_is_public boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_code text;
  v_game public.games%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  loop
    v_code := pg_catalog.upper(pg_catalog.substr(pg_catalog.replace(pg_catalog.gen_random_uuid()::text, '-', ''), 1, 8));
    begin
      insert into public.games (invite_code, is_public, player_one_id)
      values (v_code, p_is_public, v_user_id)
      returning * into v_game;
      return pg_catalog.to_jsonb(v_game);
    exception when unique_violation then
      continue;
    end;
  end loop;
end;
$$;

create function public.join_game(
  p_game_id uuid default null,
  p_invite_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_game public.games%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if (p_game_id is null) = (p_invite_code is null) then
    raise exception 'Provide exactly one game id or invite code';
  end if;

  select * into v_game
  from public.games as g
  where (
    (p_game_id is not null and g.id = p_game_id and g.is_public)
    or
    (p_invite_code is not null and g.invite_code = pg_catalog.upper(pg_catalog.btrim(p_invite_code)))
  )
  for update;

  if not found then
    raise exception 'Game not found';
  end if;
  if v_game.status <> 'waiting' or v_game.player_two_id is not null then
    raise exception 'Game is no longer available';
  end if;
  if v_game.player_one_id = v_user_id then
    raise exception 'You cannot join your own game';
  end if;

  update public.games
  set player_two_id = v_user_id,
      version = version + 1,
      updated_at = pg_catalog.now()
  where id = v_game.id
  returning * into v_game;

  return pg_catalog.to_jsonb(v_game);
end;
$$;

create function public.choose_game_side(p_game_id uuid, p_side text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_game public.games%rowtype;
  v_fox_player_id uuid;
  v_hen_player_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if p_side is null or p_side not in ('fox', 'hen') then
    raise exception 'Choose fox or hen';
  end if;

  select * into v_game from public.games where id = p_game_id for update;
  if not found or v_game.status not in ('waiting', 'ready') then
    raise exception 'Game is not accepting side selections';
  end if;
  if v_user_id is distinct from v_game.player_one_id
    and v_user_id is distinct from v_game.player_two_id
  then
    raise exception 'You are not a player in this game';
  end if;

  v_fox_player_id := v_game.fox_player_id;
  v_hen_player_id := v_game.hen_player_id;

  if p_side = 'fox' then
    if v_fox_player_id is not null and v_fox_player_id <> v_user_id then
      if v_hen_player_id = v_user_id then
        v_hen_player_id := v_fox_player_id;
      else
        raise exception 'The fox side is already taken';
      end if;
    end if;
    v_fox_player_id := v_user_id;
    if v_hen_player_id = v_user_id then
      v_hen_player_id := null;
    end if;
  else
    if v_hen_player_id is not null and v_hen_player_id <> v_user_id then
      if v_fox_player_id = v_user_id then
        v_fox_player_id := v_hen_player_id;
      else
        raise exception 'The hen side is already taken';
      end if;
    end if;
    v_hen_player_id := v_user_id;
    if v_fox_player_id = v_user_id then
      v_fox_player_id := null;
    end if;
  end if;

  update public.games
  set fox_player_id = v_fox_player_id,
      hen_player_id = v_hen_player_id,
      status = case
        when player_two_id is not null
          and v_fox_player_id is not null
          and v_hen_player_id is not null then 'ready'
        else 'waiting'
      end,
      version = version + 1,
      updated_at = pg_catalog.now()
  where id = p_game_id
  returning * into v_game;

  return pg_catalog.to_jsonb(v_game);
end;
$$;

create function public.start_game(p_game_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_game public.games%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_game from public.games where id = p_game_id for update;
  if not found or v_game.status <> 'ready' then
    raise exception 'Game is not ready to start';
  end if;
  if v_game.player_one_id <> v_user_id then
    raise exception 'Only the room creator can start the game';
  end if;
  if v_game.player_two_id is null
    or v_game.fox_player_id is null
    or v_game.hen_player_id is null
  then
    raise exception 'Both players must choose a side before starting';
  end if;

  update public.games
  set status = 'playing',
      version = version + 1,
      updated_at = pg_catalog.now()
  where id = p_game_id
  returning * into v_game;

  return pg_catalog.to_jsonb(v_game);
end;
$$;

create function public.leave_game_lobby(p_game_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_game public.games%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_game from public.games where id = p_game_id for update;
  if not found or v_game.status not in ('waiting', 'ready') then
    raise exception 'This game can no longer be left from the lobby';
  end if;
  if v_game.player_one_id = v_user_id then
    update public.games
    set status = 'cancelled',
        version = version + 1,
        updated_at = pg_catalog.now()
    where id = p_game_id
    returning * into v_game;
  elsif v_game.player_two_id = v_user_id then
    update public.games
    set player_two_id = null,
        fox_player_id = case when fox_player_id = v_user_id then null else fox_player_id end,
        hen_player_id = case when hen_player_id = v_user_id then null else hen_player_id end,
        status = 'waiting',
        version = version + 1,
        updated_at = pg_catalog.now()
    where id = p_game_id
    returning * into v_game;
  else
    raise exception 'You are not a player in this game';
  end if;

  return pg_catalog.to_jsonb(v_game);
end;
$$;

create function public.submit_game_move(
  p_game_id uuid,
  p_from_row integer,
  p_from_col integer,
  p_to_row integer,
  p_to_col integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_game public.games%rowtype;
  v_board jsonb;
  v_piece text;
  v_target text;
  v_turn text;
  v_next_turn text;
  v_winner text;
  v_status text;
  v_captured integer;
  v_must_jump_from jsonb;
  v_row_delta integer;
  v_col_delta integer;
  v_middle_row integer;
  v_middle_col integer;
  v_hens integer;
  v_is_capture boolean := false;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_game from public.games where id = p_game_id for update;
  if not found or v_game.status <> 'playing' then
    raise exception 'Game is not in progress';
  end if;
  if (v_game.turn = 'fox' and v_game.fox_player_id is distinct from v_user_id)
    or (v_game.turn = 'hen' and v_game.hen_player_id is distinct from v_user_id)
  then
    raise exception 'It is not your turn';
  end if;
  if not app_private.is_valid_position(p_from_row, p_from_col)
    or not app_private.is_valid_position(p_to_row, p_to_col)
    or (p_from_row = p_to_row and p_from_col = p_to_col)
  then
    raise exception 'Invalid board position';
  end if;

  v_board := v_game.board;
  v_piece := v_board -> p_from_row ->> p_from_col;
  v_target := v_board -> p_to_row ->> p_to_col;
  v_row_delta := p_to_row - p_from_row;
  v_col_delta := p_to_col - p_from_col;

  if v_target is not null then
    raise exception 'Destination is occupied';
  end if;

  if v_game.turn = 'fox' then
    if v_piece is distinct from 'fox' then
      raise exception 'Select a fox';
    end if;
    if v_game.must_jump_from is not null
      and (
        (v_game.must_jump_from ->> 'row')::integer <> p_from_row
        or (v_game.must_jump_from ->> 'col')::integer <> p_from_col
      )
    then
      raise exception 'Continue the capture with the same fox';
    end if;

    if pg_catalog.abs(v_row_delta) <= 1 and pg_catalog.abs(v_col_delta) <= 1 then
      if not app_private.step_allowed(p_from_row, p_from_col, p_to_row, p_to_col) then
        raise exception 'That fox move is blocked';
      end if;
      v_board := pg_catalog.jsonb_set(v_board, array[p_from_row::text, p_from_col::text], 'null'::jsonb);
      v_board := pg_catalog.jsonb_set(v_board, array[p_to_row::text, p_to_col::text], '"fox"'::jsonb);
    elsif pg_catalog.abs(v_row_delta) = 2 and pg_catalog.abs(v_col_delta) = 2
      or pg_catalog.abs(v_row_delta) = 2 and v_col_delta = 0
      or pg_catalog.abs(v_col_delta) = 2 and v_row_delta = 0
    then
      v_middle_row := (p_from_row + p_to_row) / 2;
      v_middle_col := (p_from_col + p_to_col) / 2;
      if not app_private.is_valid_position(v_middle_row, v_middle_col)
        or not app_private.step_allowed(p_from_row, p_from_col, v_middle_row, v_middle_col)
        or not app_private.step_allowed(v_middle_row, v_middle_col, p_to_row, p_to_col)
        or v_board -> v_middle_row ->> v_middle_col is distinct from 'hen'
      then
        raise exception 'Invalid capture';
      end if;

      v_board := pg_catalog.jsonb_set(v_board, array[p_from_row::text, p_from_col::text], 'null'::jsonb);
      v_board := pg_catalog.jsonb_set(v_board, array[v_middle_row::text, v_middle_col::text], 'null'::jsonb);
      v_board := pg_catalog.jsonb_set(v_board, array[p_to_row::text, p_to_col::text], '"fox"'::jsonb);
      v_game.captured := v_game.captured + 1;
      v_is_capture := true;
    else
      raise exception 'Invalid fox move';
    end if;
  else
    if v_piece is distinct from 'hen' then
      raise exception 'Select a hen';
    end if;
    if v_game.must_jump_from is not null then
      raise exception 'Finish the fox capture first';
    end if;
    if not (
      (v_row_delta = 1 and pg_catalog.abs(v_col_delta) <= 1)
      or (v_row_delta = 0 and pg_catalog.abs(v_col_delta) = 1)
    ) then
      raise exception 'Invalid hen move';
    end if;
    if not app_private.step_allowed(p_from_row, p_from_col, p_to_row, p_to_col) then
      raise exception 'That hen move is blocked';
    end if;
    v_board := pg_catalog.jsonb_set(v_board, array[p_from_row::text, p_from_col::text], 'null'::jsonb);
    v_board := pg_catalog.jsonb_set(v_board, array[p_to_row::text, p_to_col::text], '"hen"'::jsonb);
  end if;

  if v_game.must_jump_from is not null and not v_is_capture then
    raise exception 'Continue the capture with a jump';
  end if;

  if v_game.turn = 'fox'
    and v_is_capture
    and v_board -> p_to_row ->> p_to_col = 'fox'
    and app_private.has_fox_jump(v_board, p_to_row, p_to_col)
    and app_private.count_hens(v_board) >= 4
  then
    v_next_turn := 'fox';
    v_must_jump_from := pg_catalog.jsonb_build_object('row', p_to_row, 'col', p_to_col);
  else
    v_next_turn := case when v_game.turn = 'fox' then 'hen' else 'fox' end;
    v_must_jump_from := null;
  end if;

  v_hens := app_private.count_hens(v_board);
  v_winner := null;
  if v_hens < 4 then
    v_winner := 'fox';
  elsif v_must_jump_from is null and v_next_turn = 'fox' and not app_private.has_fox_moves(v_board) then
    v_winner := 'hen';
  elsif v_must_jump_from is null and v_next_turn = 'hen' and not app_private.has_hen_moves(v_board) then
    v_winner := 'fox';
  end if;
  v_status := case when v_winner is null then 'playing' else 'completed' end;

  update public.games
  set board = v_board,
      turn = v_next_turn,
      winner = v_winner,
      status = v_status,
      captured = v_game.captured,
      move_count = move_count + 1,
      must_jump_from = v_must_jump_from,
      version = version + 1,
      updated_at = pg_catalog.now()
  where id = p_game_id
  returning * into v_game;

  return pg_catalog.to_jsonb(v_game);
end;
$$;

revoke all on function public.create_game(boolean) from public, anon, authenticated;
revoke all on function public.join_game(uuid, text) from public, anon, authenticated;
revoke all on function public.choose_game_side(uuid, text) from public, anon, authenticated;
revoke all on function public.start_game(uuid) from public, anon, authenticated;
revoke all on function public.leave_game_lobby(uuid) from public, anon, authenticated;
revoke all on function public.submit_game_move(uuid, integer, integer, integer, integer) from public, anon, authenticated;

grant execute on function public.create_game(boolean) to authenticated;
grant execute on function public.join_game(uuid, text) to authenticated;
grant execute on function public.choose_game_side(uuid, text) to authenticated;
grant execute on function public.start_game(uuid) to authenticated;
grant execute on function public.leave_game_lobby(uuid) to authenticated;
grant execute on function public.submit_game_move(uuid, integer, integer, integer, integer) to authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_catalog.pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'games'
  ) then
    execute 'alter publication supabase_realtime add table public.games';
  end if;
end;
$$;