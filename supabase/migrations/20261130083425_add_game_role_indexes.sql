create index games_fox_player_idx
  on public.games (fox_player_id)
  where fox_player_id is not null;

create index games_hen_player_idx
  on public.games (hen_player_id)
  where hen_player_id is not null;