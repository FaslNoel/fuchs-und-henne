import type { Board, Position, Turn } from './foxGame';
import { FunctionsHttpError } from '@supabase/supabase-js';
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

type GameAction =
  | { action: 'create'; isPublic: boolean }
  | { action: 'join_code'; code: string }
  | { action: 'join_public'; gameId: string }
  | { action: 'choose_side'; gameId: string; side: Turn }
  | { action: 'start'; gameId: string }
  | { action: 'leave'; gameId: string }
  | { action: 'move'; gameId: string; from: Position; to: Position };

async function callGameFunction(action: GameAction): Promise<OnlineGame> {
  const { data, error } = await getSupabaseClient().functions.invoke('game-api', { body: action });
  if (error instanceof FunctionsHttpError) {
    const responseBody: unknown = await error.context.json();
    if (isRecord(responseBody) && typeof responseBody.error === 'string') {
      throw new Error(responseBody.error);
    }
  }
  throwOnError(error);
  return parseOnlineGame(data);
}

export function createGame(isPublic: boolean): Promise<OnlineGame> {
  return callGameFunction({ action: 'create', isPublic });
}

export function joinGameByCode(code: string): Promise<OnlineGame> {
  return callGameFunction({ action: 'join_code', code });
}

export function joinPublicGame(gameId: string): Promise<OnlineGame> {
  return callGameFunction({ action: 'join_public', gameId });
}

export function chooseGameSide(gameId: string, side: Turn): Promise<OnlineGame> {
  return callGameFunction({ action: 'choose_side', gameId, side });
}

export function startGame(gameId: string): Promise<OnlineGame> {
  return callGameFunction({ action: 'start', gameId });
}

export function leaveGameLobby(gameId: string): Promise<OnlineGame> {
  return callGameFunction({ action: 'leave', gameId });
}

export function submitGameMove(
  gameId: string,
  from: Position,
  to: Position,
): Promise<OnlineGame> {
  return callGameFunction({ action: 'move', gameId, from, to });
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
