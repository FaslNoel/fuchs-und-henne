import type { Board, Position, Turn } from './foxGame';
import { getSupabaseClient } from './supabase';

export type LobbyStatus = 'waiting' | 'ready' | 'playing' | 'completed' | 'cancelled';

export interface OnlineGame {
  id: string;
  invite_code: string;
  is_public: boolean;
  status: LobbyStatus;
  player_one_id: string;
  player_two_id: string | null;
  fox_player_id: string | null;
  hen_player_id: string | null;
  board: Board;
  turn: Turn;
  winner: Turn | null;
  captured: number;
  move_count: number;
  must_jump_from: Position | null;
  version: number;
  created_at: string;
  updated_at: string;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function readBoard(value: unknown): Board {
  if (!Array.isArray(value) || value.length !== 7) {
    throw new Error('Der Server hat ein ungültiges Spielfeld zurückgegeben.');
  }

  return value.map((row) => {
    if (!Array.isArray(row) || row.length !== 7) {
      throw new Error('Der Server hat ein ungültiges Spielfeld zurückgegeben.');
    }

    return row.map((piece) => {
      if (piece === null || piece === 'fox' || piece === 'hen') return piece;
      throw new Error('Der Server hat eine ungültige Spielfigur zurückgegeben.');
    });
  });
}

function readNullableString(value: unknown): string | null {
  if (value === null) return null;
  if (typeof value === 'string') return value;
  throw new Error('Der Server hat ungültige Spieldaten zurückgegeben.');
}

function readPosition(value: unknown): Position | null {
  if (value === null) return null;
  if (!isRecord(value) || typeof value.row !== 'number' || typeof value.col !== 'number') {
    throw new Error('Der Server hat eine ungültige Sprungposition zurückgegeben.');
  }
  return { row: value.row, col: value.col };
}

export function parseOnlineGame(value: unknown): OnlineGame {
  if (!isRecord(value)) {
    throw new Error('Der Server hat ungültige Spieldaten zurückgegeben.');
  }

  const status = value.status;
  const turn = value.turn;
  const winner = value.winner;
  if (
    typeof value.id !== 'string'
    || typeof value.invite_code !== 'string'
    || typeof value.is_public !== 'boolean'
    || !['waiting', 'ready', 'playing', 'completed', 'cancelled'].includes(String(status))
    || typeof value.player_one_id !== 'string'
    || (turn !== 'fox' && turn !== 'hen')
    || (winner !== null && winner !== 'fox' && winner !== 'hen')
    || typeof value.captured !== 'number'
    || typeof value.move_count !== 'number'
    || typeof value.version !== 'number'
    || typeof value.created_at !== 'string'
    || typeof value.updated_at !== 'string'
  ) {
    throw new Error('Der Server hat unvollständige Spieldaten zurückgegeben.');
  }

  return {
    id: value.id,
    invite_code: value.invite_code,
    is_public: value.is_public,
    status: status as LobbyStatus,
    player_one_id: value.player_one_id,
    player_two_id: readNullableString(value.player_two_id),
    fox_player_id: readNullableString(value.fox_player_id),
    hen_player_id: readNullableString(value.hen_player_id),
    board: readBoard(value.board),
    turn,
    winner,
    captured: value.captured,
    move_count: value.move_count,
    must_jump_from: readPosition(value.must_jump_from),
    version: value.version,
    created_at: value.created_at,
    updated_at: value.updated_at,
  };
}

function throwOnError(error: { message: string } | null): void {
  if (error) throw new Error(error.message);
}

export async function fetchPublicGames(): Promise<OnlineGame[]> {
  const { data, error } = await getSupabaseClient()
    .from('games')
    .select('*')
    .eq('is_public', true)
    .eq('status', 'waiting')
    .is('player_two_id', null)
    .order('created_at', { ascending: true });

  throwOnError(error);
  if (!Array.isArray(data)) throw new Error('Die offenen Spiele konnten nicht gelesen werden.');
  return data.map(parseOnlineGame);
}

export async function fetchMyGames(userId: string): Promise<OnlineGame[]> {
  const { data, error } = await getSupabaseClient()
    .from('games')
    .select('*')
    .or(`player_one_id.eq.${userId},player_two_id.eq.${userId}`)
    .in('status', ['waiting', 'ready', 'playing'])
    .order('updated_at', { ascending: false });

  throwOnError(error);
  if (!Array.isArray(data)) throw new Error('Deine Spiele konnten nicht gelesen werden.');
  return data.map(parseOnlineGame);
}

export async function fetchGame(gameId: string): Promise<OnlineGame> {
  const { data, error } = await getSupabaseClient()
    .from('games')
    .select('*')
    .eq('id', gameId)
    .single();

  throwOnError(error);
  return parseOnlineGame(data);
}

async function callGameRpc(
  name: string,
  args: Record<string, unknown>,
): Promise<OnlineGame> {
  const { data, error } = await getSupabaseClient().rpc(name, args);
  throwOnError(error);
  return parseOnlineGame(data);
}

export function createGame(isPublic: boolean): Promise<OnlineGame> {
  return callGameRpc('create_game', { p_is_public: isPublic });
}

export function joinGameByCode(code: string): Promise<OnlineGame> {
  return callGameRpc('join_game', { p_invite_code: code });
}

export function joinPublicGame(gameId: string): Promise<OnlineGame> {
  return callGameRpc('join_game', { p_game_id: gameId });
}

export function chooseGameSide(gameId: string, side: Turn): Promise<OnlineGame> {
  return callGameRpc('choose_game_side', { p_game_id: gameId, p_side: side });
}

export function startGame(gameId: string): Promise<OnlineGame> {
  return callGameRpc('start_game', { p_game_id: gameId });
}

export function leaveGameLobby(gameId: string): Promise<OnlineGame> {
  return callGameRpc('leave_game_lobby', { p_game_id: gameId });
}

export function submitGameMove(
  gameId: string,
  from: Position,
  to: Position,
): Promise<OnlineGame> {
  return callGameRpc('submit_game_move', {
    p_game_id: gameId,
    p_from_row: from.row,
    p_from_col: from.col,
    p_to_row: to.row,
    p_to_col: to.col,
  });
}

export async function subscribeToGameChanges(
  gameId: string,
  onChange: () => void,
  onError: () => void,
): Promise<() => Promise<void>> {
  const client = getSupabaseClient();
  const channel = client
    .channel(`game:${gameId}`)
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'games', filter: `id=eq.${gameId}` },
      onChange,
    )
    .subscribe((status) => {
      if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') onError();
    });

  return async () => {
    await client.removeChannel(channel);
  };
}

export async function subscribeToLobbyChanges(
  userId: string,
  onChange: () => void,
  onError: () => void,
): Promise<() => Promise<void>> {
  const client = getSupabaseClient();
  const channel = client
    .channel(`lobbies:${userId}`)
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'games' },
      onChange,
    )
    .subscribe((status) => {
      if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') onError();
    });

  return async () => {
    await client.removeChannel(channel);
  };
}
