<script lang="ts">
  import { onMount } from 'svelte';
  import type { MoveDest, Piece, Position, Turn } from './foxGame';
  import { countHens, getFoxJumpsOnly, getFoxMoves, getHenMovesForPiece } from './foxGame';
  import GameBoard from './GameBoard.svelte';
  import {
    fetchGame,
    submitGameMove,
    subscribeToGameChanges,
    type OnlineGame as OnlineGameRecord,
  } from './onlineGame';
  import { getSupabaseClient } from './supabase';

  let { gameId, onBack }: { gameId: string; onBack: () => void } = $props();

  let game = $state<OnlineGameRecord | null>(null);
  let userId = $state<string | null>(null);
  let selected = $state<Position | null>(null);
  let validDests = $state<MoveDest[]>([]);
  let pending = $state(false);
  let loading = $state(true);
  let error = $state('');
  let unsubscribe: (() => Promise<void>) | null = null;

  const mySide = $derived(
    !game || !userId ? null : game.fox_player_id === userId ? 'fox' : game.hen_player_id === userId ? 'hen' : null,
  );
  const isMyTurn = $derived(Boolean(game && mySide && game.turn === mySide && game.status === 'playing'));
  const henCount = $derived(game ? countHens(game.board) : 0);

  function applyGame(nextGame: OnlineGameRecord) {
    if (game && nextGame.version < game.version) return;
    game = nextGame;
    selected = null;
    validDests = [];

    if (
      userId
      && nextGame.status === 'playing'
      && nextGame.turn === 'fox'
      && nextGame.fox_player_id === userId
      && nextGame.must_jump_from
    ) {
      validDests = getFoxJumpsOnly(
        nextGame.board,
        nextGame.must_jump_from.row,
        nextGame.must_jump_from.col,
      ).map((move) => ({ row: move.to.row, col: move.to.col, capture: true }));
    }
  }

  async function refreshGame() {
    try {
      applyGame(await fetchGame(gameId));
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Der Spielstand konnte nicht geladen werden.';
    }
  }

  function pieceAt(row: number, col: number): Piece {
    return game?.board[row]?.[col] ?? null;
  }

  function isSelected(row: number, col: number): boolean {
    return selected?.row === row && selected.col === col;
  }

  function isDest(row: number, col: number): boolean {
    return validDests.some((dest) => dest.row === row && dest.col === col);
  }

  function isCaptureDest(row: number, col: number): boolean {
    return validDests.some((dest) => dest.row === row && dest.col === col && dest.capture);
  }

  function isLastMove(_row: number, _col: number): boolean {
    return false;
  }

  function isFoxActive(): boolean {
    return Boolean(isMyTurn && mySide === 'fox' && !selected && !game?.must_jump_from);
  }

  function isHenActive(row: number, col: number): boolean {
    return Boolean(isMyTurn && mySide === 'hen' && !selected && game?.board[row]?.[col] === 'hen');
  }

  function selectPiece(row: number, col: number) {
    if (!game || !isMyTurn) return;
    selected = { row, col };

    if (game.turn === 'fox') {
      validDests = getFoxMoves(game.board, row, col).map((move) => ({
        row: move.to.row,
        col: move.to.col,
        capture: Boolean(move.capture),
      }));
    } else {
      validDests = getHenMovesForPiece(game.board, row, col).map((position) => ({
        row: position.row,
        col: position.col,
        capture: false,
      }));
    }
  }

  async function move(from: Position, to: Position) {
    if (!game || pending) return;
    pending = true;
    error = '';
    try {
      applyGame(await submitGameMove(game.id, from, to));
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Der Zug konnte nicht gespeichert werden.';
      await refreshGame();
    } finally {
      pending = false;
    }
  }

  function handleCellClick(row: number, col: number) {
    if (!game || !isMyTurn || pending) return;

    const destination = validDests.find((dest) => dest.row === row && dest.col === col);
    if (destination) {
      const from = game.must_jump_from ?? selected;
      if (from) void move(from, { row, col });
      return;
    }

    if (game.must_jump_from) return;
    if (game.turn === 'fox' && game.board[row][col] === 'fox') {
      if (selected?.row === row && selected.col === col) {
        selected = null;
        validDests = [];
      } else {
        selectPiece(row, col);
      }
      return;
    }

    if (game.turn === 'hen' && game.board[row][col] === 'hen') {
      if (selected?.row === row && selected.col === col) {
        selected = null;
        validDests = [];
      } else {
        selectPiece(row, col);
      }
    }
  }

  function sideName(side: Turn | null): string {
    return side === 'fox' ? 'Fuchs' : side === 'hen' ? 'Hennen' : 'Unbekannt';
  }

  onMount(() => {
    let active = true;
    void (async () => {
      try {
        const { data, error: sessionError } = await getSupabaseClient().auth.getSession();
        if (sessionError) throw sessionError;
        if (!data.session) throw new Error('Deine Sitzung ist abgelaufen. Melde dich erneut an.');
        if (!active) return;
        userId = data.session.user.id;

        const initialGame = await fetchGame(gameId);
        if (!active) return;
        applyGame(initialGame);
        unsubscribe = await subscribeToGameChanges(
          gameId,
          () => void refreshGame(),
          () => {
            error = 'Die Echtzeitverbindung wurde unterbrochen. Der Zug wird nach der Wiederverbindung synchronisiert.';
          },
        );
      } catch (cause) {
        if (active) error = cause instanceof Error ? cause.message : 'Das Spiel konnte nicht geöffnet werden.';
      } finally {
        if (active) loading = false;
      }
    })();

    return () => {
      active = false;
      if (unsubscribe) void unsubscribe();
    };
  });
</script>

<main class="online-game">
  <header class="game-header">
    <button type="button" class="back-btn" onclick={onBack}>← Lobby</button>
    <span class="game-name">Online-Spiel · {sideName(mySide)}</span>
    <span class="move-count">Zug {game?.move_count ?? 0}</span>
  </header>

  {#if loading}
    <p class="instruction" role="status">Spiel wird geladen…</p>
  {:else if game}
    <div class="status-bar">
      <div class="stat">
        <span class="stat-icon">🐔</span>
        <strong>{henCount}</strong>
        <span>Hennen</span>
      </div>
      <div class="stat">
        <span class="stat-icon">✕</span>
        <strong>{game.captured}</strong>
        <span>gefressen</span>
      </div>
      <div class="turn-indicator" class:fox-turn={game.turn === 'fox'} class:hen-turn={game.turn === 'hen'}>
        {sideName(game.turn)}
      </div>
    </div>

    <div class="board-wrapper">
      <GameBoard
        board={game.board}
        {selected}
        {validDests}
        mustJumpFrom={game.must_jump_from}
        lastMove={null}
        foxActive={isFoxActive()}
        henActiveAt={isHenActive}
        {pieceAt}
        {isSelected}
        {isDest}
        {isCaptureDest}
        isLastMove={isLastMove}
        onCellClick={handleCellClick}
        ariaLabel="Online-Spielbrett"
      />
    </div>

    <p class="instruction" aria-live="polite">
      {#if game.status === 'completed'}
        {game.winner === mySide ? 'Du hast gewonnen!' : 'Dein Gegner hat gewonnen.'}
      {:else if game.must_jump_from && isMyTurn}
        Weitere Sprünge möglich – setze die Schlagserie fort.
      {:else if pending}
        Zug wird synchronisiert…
      {:else if isMyTurn}
        Du bist am Zug.
      {:else}
        Warte auf den Zug deines Gegners…
      {/if}
    </p>

    {#if game.status === 'completed'}
      <section class="result-card" role="status">
        <span class="winner-icon">{game.winner === 'fox' ? '🦊' : '🐔'}</span>
        <h2>{game.winner === 'fox' ? 'Der Fuchs gewinnt!' : 'Die Hennen gewinnen!'}</h2>
        <p>Die Partie wurde auf dem Server abgeschlossen.</p>
        <button type="button" class="primary-btn" onclick={onBack}>Zur Lobby</button>
      </section>
    {/if}
  {:else}
    <p class="instruction">Das Spiel ist nicht verfügbar.</p>
  {/if}

  {#if error}
    <p class="error" role="alert">{error}</p>
  {/if}
</main>

<style>
  .online-game {
    width: min(100% - 24px, 560px);
    padding: 8px 0 24px;
    margin: 0 auto;
  }

  .game-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding: 8px 0 16px;
  }

  .back-btn {
    padding: 7px 12px;
    border: 1px solid rgba(255, 255, 255, 0.15);
    border-radius: 8px;
    background: rgba(255, 255, 255, 0.1);
    color: #fff;
    font: inherit;
    cursor: pointer;
  }

  .game-name,
  .move-count {
    color: rgba(255, 255, 255, 0.58);
    font-size: 13px;
  }

  .status-bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 12px 16px;
    margin-bottom: 16px;
    border-radius: 12px;
    background: rgba(255, 255, 255, 0.06);
  }

  .stat {
    display: flex;
    align-items: baseline;
    gap: 6px;
    color: rgba(255, 255, 255, 0.5);
    font-size: 12px;
  }

  .stat-icon {
    font-size: 18px;
  }

  .stat strong {
    color: #fff;
    font-size: 20px;
  }

  .turn-indicator {
    padding: 6px 12px;
    border-radius: 20px;
    font-size: 13px;
    font-weight: 700;
  }

  .fox-turn {
    background: rgba(224, 122, 60, 0.2);
    color: #f4a86a;
  }

  .hen-turn {
    background: rgba(240, 208, 80, 0.15);
    color: #fae890;
  }

  .board-wrapper {
    display: flex;
    justify-content: center;
  }

  .instruction {
    min-height: 24px;
    padding: 8px;
    color: rgba(255, 255, 255, 0.65);
    font-size: 15px;
    text-align: center;
  }

  .error {
    color: #ffb2a7;
    font-size: 14px;
    line-height: 1.5;
    text-align: center;
  }

  .result-card {
    padding: 24px;
    border: 1px solid rgba(255, 255, 255, 0.15);
    border-radius: 16px;
    background: rgba(26, 34, 24, 0.96);
    text-align: center;
  }

  .winner-icon {
    font-size: 40px;
  }

  .result-card h2 {
    color: #fff;
  }

  .result-card p {
    color: rgba(255, 255, 255, 0.6);
  }

  .primary-btn {
    min-height: 42px;
    padding: 8px 18px;
    border: 0;
    border-radius: 9px;
    background: #4a8f3a;
    color: #fff;
    font: inherit;
    font-weight: 600;
    cursor: pointer;
  }
</style>
