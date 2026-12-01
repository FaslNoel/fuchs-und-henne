<script lang="ts">
  import { onMount } from 'svelte';
  import type { Session } from '@supabase/supabase-js';
  import type { Turn } from './foxGame';
  import AuthPanel from './AuthPanel.svelte';
  import {
    chooseGameSide,
    createGame,
    fetchGame,
    fetchMyGames,
    fetchPublicGames,
    joinGameByCode,
    joinPublicGame,
    leaveGameLobby,
    startGame,
    subscribeToLobbyChanges,
    type OnlineGame,
  } from './onlineGame';
  import { getSupabaseClient, isSupabaseConfigured } from './supabase';

  let {
    onExit,
    onStartGame,
  }: {
    onExit: () => void;
    onStartGame: (gameId: string) => void;
  } = $props();

  let session = $state<Session | null>(null);
  let authLoading = $state(true);
  let room = $state<OnlineGame | null>(null);
  let publicGames = $state<OnlineGame[]>([]);
  let myGames = $state<OnlineGame[]>([]);
  let inviteCode = $state('');
  let busy = $state(false);
  let error = $state('');
  let message = $state('');
  let realtimeCleanup: (() => Promise<void>) | null = null;
  let openingGameId: string | null = null;

  const userId = $derived(session?.user.id ?? null);
  const mySide = $derived(
    !room || !userId ? null : room.fox_player_id === userId ? 'fox' : room.hen_player_id === userId ? 'hen' : null,
  );
  const isCreator = $derived(Boolean(room && userId === room.player_one_id));
  const opponentJoined = $derived(Boolean(room?.player_two_id));

  function setInviteUrl(code: string | null) {
    const url = new URL(window.location.href);
    if (code) url.searchParams.set('room', code);
    else url.searchParams.delete('room');
    window.history.replaceState(null, '', url);
  }

  function openGame(gameId: string) {
    if (openingGameId === gameId) return;
    openingGameId = gameId;
    onStartGame(gameId);
  }

  async function refreshLists() {
    if (!session) return;
    try {
      const [openGames, currentGames] = await Promise.all([
        fetchPublicGames(),
        fetchMyGames(session.user.id),
      ]);
      publicGames = openGames;
      myGames = currentGames;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Die Spiele konnten nicht geladen werden.';
    }
  }

  async function refreshRoom(gameId: string) {
    try {
      const updated = await fetchGame(gameId);
      if (updated.status === 'playing') {
        openGame(updated.id);
        return;
      }
      if (updated.status === 'cancelled') {
        room = null;
        setInviteUrl(null);
        message = 'Der Raum wurde vom Ersteller geschlossen.';
      } else {
        room = updated;
      }
      await refreshLists();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Der Raum konnte nicht aktualisiert werden.';
    }
  }

  function enterRoom(nextRoom: OnlineGame) {
    error = '';
    message = '';
    room = nextRoom;
    setInviteUrl(nextRoom.invite_code);
    if (nextRoom.status === 'playing') openGame(nextRoom.id);
    else void refreshLists();
  }

  async function onAuthenticated(nextSession: Session) {
    session = nextSession;
    error = '';
    try {
      realtimeCleanup = await subscribeToLobbyChanges(
        nextSession.user.id,
        () => {
          void refreshLists();
          if (room) void refreshRoom(room.id);
        },
        () => {
          error = 'Die Echtzeitverbindung zum Lobbyserver wurde unterbrochen. Bitte aktualisiere die Seite.';
        },
      );
      await refreshLists();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Die Lobby konnte nicht geladen werden.';
    }
  }

  async function signOut() {
    busy = true;
    error = '';
    try {
      if (room && ['waiting', 'ready'].includes(room.status)) {
        await leaveGameLobby(room.id);
        room = null;
        setInviteUrl(null);
      }
      const { error: signOutError } = await getSupabaseClient().auth.signOut();
      if (signOutError) throw signOutError;
      if (realtimeCleanup) await realtimeCleanup();
      realtimeCleanup = null;
      session = null;
      publicGames = [];
      myGames = [];
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Abmelden fehlgeschlagen.';
    } finally {
      busy = false;
    }
  }

  async function createRoom(isPublic: boolean) {
    busy = true;
    error = '';
    message = '';
    try {
      enterRoom(await createGame(isPublic));
      message = isPublic ? 'Dein öffentliches Spiel ist in der Lobby sichtbar.' : 'Teile den Einladungscode mit deinem Gegner.';
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Der Raum konnte nicht erstellt werden.';
    } finally {
      busy = false;
    }
  }

  async function joinByCode(event: SubmitEvent) {
    event.preventDefault();
    busy = true;
    error = '';
    try {
      enterRoom(await joinGameByCode(inviteCode.trim().toUpperCase()));
      inviteCode = '';
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Beitritt zum Raum fehlgeschlagen.';
    } finally {
      busy = false;
    }
  }

  async function joinOpenGame(gameId: string) {
    busy = true;
    error = '';
    try {
      enterRoom(await joinPublicGame(gameId));
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Das öffentliche Spiel ist nicht mehr verfügbar.';
      await refreshLists();
    } finally {
      busy = false;
    }
  }

  async function selectSide(side: Turn) {
    if (!room) return;
    busy = true;
    error = '';
    try {
      room = await chooseGameSide(room.id, side);
      await refreshLists();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Die Seite konnte nicht gewählt werden.';
    } finally {
      busy = false;
    }
  }

  async function startMatch() {
    if (!room) return;
    busy = true;
    error = '';
    try {
      const started = await startGame(room.id);
      room = started;
      openGame(started.id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Das Spiel konnte nicht gestartet werden.';
    } finally {
      busy = false;
    }
  }

  async function leaveRoom() {
    if (!room) {
      onExit();
      return;
    }
    busy = true;
    error = '';
    try {
      if (room.status === 'waiting' || room.status === 'ready') {
        await leaveGameLobby(room.id);
      }
      room = null;
      setInviteUrl(null);
      message = 'Du hast die Lobby verlassen.';
      await refreshLists();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Die Lobby konnte nicht verlassen werden.';
    } finally {
      busy = false;
    }
  }

  async function copyInviteLink() {
    if (!room) return;
    try {
      const url = new URL(window.location.href);
      url.searchParams.set('room', room.invite_code);
      await navigator.clipboard.writeText(url.toString());
      message = 'Einladungslink kopiert.';
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Der Einladungslink konnte nicht kopiert werden.';
    }
  }

  onMount(() => {
    if (!isSupabaseConfigured()) {
      error = 'Supabase ist noch nicht konfiguriert. Lege eine .env.local-Datei anhand von .env.example an.';
      authLoading = false;
      return;
    }

    let active = true;
    void (async () => {
      try {
        const { data, error: sessionError } = await getSupabaseClient().auth.getSession();
        if (sessionError) throw sessionError;
        if (!active) return;
        const code = new URLSearchParams(window.location.search).get('room');
        if (code) inviteCode = code.toUpperCase();
        if (data.session) await onAuthenticated(data.session);
      } catch (cause) {
        if (active) error = cause instanceof Error ? cause.message : 'Die Anmeldung konnte nicht geladen werden.';
      } finally {
        if (active) authLoading = false;
      }
    })();

    return () => {
      active = false;
      if (realtimeCleanup) void realtimeCleanup();
    };
  });

  async function resumeGame(game: OnlineGame) {
    if (game.status === 'playing') {
      openGame(game.id);
      return;
    }
    try {
      const updated = await fetchGame(game.id);
      if (updated.status === 'playing') openGame(updated.id);
      else enterRoom(updated);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'Das Spiel konnte nicht geöffnet werden.';
    }
  }

  function roleName(side: Turn | null): string {
    if (side === 'fox') return 'Fuchs';
    if (side === 'hen') return 'Hennen';
    return 'Noch nicht gewählt';
  }
</script>

<main class="online-page">
  <header class="online-header">
    <button type="button" class="back-btn" onclick={leaveRoom} disabled={busy}>← Zurück</button>
    <h1>Online spielen</h1>
    {#if session}
      <button type="button" class="signout-btn" onclick={signOut} disabled={busy}>Abmelden</button>
    {:else}
      <span></span>
    {/if}
  </header>

  {#if authLoading}
    <p class="feedback" role="status">Anmeldung wird geladen…</p>
  {:else if !session}
    <AuthPanel onAuthenticated={onAuthenticated} />
  {:else if room}
    <section class="room-card">
      <div class="room-heading">
        <div>
          <p class="eyebrow">{room.is_public ? 'Öffentliche Lobby' : 'Private Einladung'}</p>
          <h2>{room.status === 'ready' ? 'Bereit zum Spielen' : 'Warte auf Mitspieler'}</h2>
        </div>
        <span class="room-state">{opponentJoined ? '2 / 2 Spieler' : '1 / 2 Spieler'}</span>
      </div>

      <p class="room-code-label">Einladungscode</p>
      <div class="invite-row">
        <code>{room.invite_code}</code>
        <button type="button" class="secondary-btn" onclick={copyInviteLink}>Link kopieren</button>
      </div>

      <div class="players">
        <div class="player-row">
          <span>Du</span>
          <strong>{roleName(mySide)}</strong>
        </div>
        <div class="player-row">
          <span>Gegner</span>
          <strong>{roleName(room.fox_player_id && room.fox_player_id !== userId ? 'fox' : room.hen_player_id && room.hen_player_id !== userId ? 'hen' : null)}</strong>
        </div>
      </div>

      {#if opponentJoined}
        <p class="choose-prompt">Wählt beide eure Seite. Der Ersteller startet, sobald beide bereit sind.</p>
        <div class="side-buttons">
          <button type="button" class:chosen={mySide === 'fox'} onclick={() => selectSide('fox')} disabled={busy}>
            🦊 Fuchs
          </button>
          <button type="button" class:chosen={mySide === 'hen'} onclick={() => selectSide('hen')} disabled={busy}>
            🐔 Hennen
          </button>
        </div>
        {#if isCreator}
          <button type="button" class="primary-btn start-btn" onclick={startMatch} disabled={busy || room.status !== 'ready'}>
            {busy ? 'Bitte warten…' : 'Spiel starten'}
          </button>
        {:else}
          <p class="wait-hint">{room.status === 'ready' ? 'Der Ersteller kann das Spiel starten.' : 'Warte, bis beide Seiten gewählt wurden.'}</p>
        {/if}
      {:else}
        <p class="wait-hint">Sobald dein Gegner beitritt, könnt ihr eure Seiten wählen.</p>
      {/if}

      <button type="button" class="leave-btn" onclick={leaveRoom} disabled={busy}>Lobby verlassen</button>
    </section>
  {:else}
    <div class="account-row">
      <p>Angemeldet als <strong>{session.user.email ?? 'Online-Spieler'}</strong></p>
      <button type="button" class="secondary-btn" onclick={() => void refreshLists()}>Aktualisieren</button>
    </div>

    <section class="create-card">
      <h2>Neues Spiel</h2>
      <div class="create-buttons">
        <button type="button" class="primary-btn" onclick={() => createRoom(false)} disabled={busy}>
          Privaten Raum erstellen
        </button>
        <button type="button" class="secondary-btn" onclick={() => createRoom(true)} disabled={busy}>
          Öffentliches Spiel suchen
        </button>
      </div>
      <form class="join-form" onsubmit={joinByCode}>
        <label for="invite-code">Mit Einladungscode beitreten</label>
        <div class="invite-row">
          <input id="invite-code" bind:value={inviteCode} maxlength="8" autocomplete="off" placeholder="8-stelliger Code" required />
          <button type="submit" class="secondary-btn" disabled={busy}>Beitreten</button>
        </div>
      </form>
    </section>

    {#if myGames.length > 0}
      <section class="list-section">
        <h2>Deine offenen Spiele</h2>
        {#each myGames as game (game.id)}
          <div class="game-row">
            <div>
              <strong>{game.is_public ? 'Öffentliches Spiel' : 'Privates Spiel'}</strong>
              <span>{game.status === 'playing' ? 'Im Spiel' : game.player_two_id ? 'Gegner ist beigetreten' : 'Warte auf Gegner'}</span>
            </div>
            <button type="button" class="secondary-btn" onclick={() => resumeGame(game)} disabled={busy}>
              {game.status === 'playing' ? 'Fortsetzen' : 'Lobby öffnen'}
            </button>
          </div>
        {/each}
      </section>
    {/if}

    <section class="list-section">
      <h2>Öffentliche Spiele</h2>
      {#if publicGames.length === 0}
        <p class="wait-hint">Gerade sucht niemand öffentlich nach einem Spiel.</p>
      {:else}
        {#each publicGames as game (game.id)}
          <div class="game-row">
            <div>
              <strong>Offener Spielraum</strong>
              <span>Erstellt {new Date(game.created_at).toLocaleTimeString()}</span>
            </div>
            <button type="button" class="secondary-btn" onclick={() => joinOpenGame(game.id)} disabled={busy}>
              Beitreten
            </button>
          </div>
        {/each}
      {/if}
    </section>
  {/if}

  {#if error}
    <p class="feedback error" role="alert">{error}</p>
  {/if}
  {#if message}
    <p class="feedback notice" role="status">{message}</p>
  {/if}
</main>

<style>
  .online-page {
    width: min(100% - 32px, 620px);
    padding: 24px 0 40px;
    margin: 0 auto;
  }

  .online-header,
  .account-row,
  .room-heading,
  .player-row,
  .game-row,
  .invite-row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
  }

  .online-header {
    margin-bottom: 24px;
  }

  h1 {
    margin: 0;
    color: #fff;
    font-size: 26px;
    text-align: center;
  }

  h2 {
    margin: 0 0 14px;
    color: #fff;
    font-size: 19px;
  }

  .back-btn,
  .signout-btn,
  .secondary-btn,
  .primary-btn,
  .leave-btn {
    min-height: 40px;
    padding: 8px 14px;
    border: 1px solid rgba(255, 255, 255, 0.16);
    border-radius: 9px;
    font: inherit;
    font-size: 14px;
    font-weight: 600;
    cursor: pointer;
  }

  button:disabled {
    cursor: wait;
    opacity: 0.55;
  }

  .back-btn,
  .signout-btn,
  .secondary-btn {
    background: rgba(255, 255, 255, 0.08);
    color: rgba(255, 255, 255, 0.9);
  }

  .primary-btn {
    background: #4a8f3a;
    color: #fff;
  }

  .leave-btn {
    width: 100%;
    margin-top: 18px;
    border-color: rgba(196, 69, 69, 0.4);
    background: rgba(196, 69, 69, 0.12);
    color: #ffb2a7;
  }

  .account-row {
    margin-bottom: 16px;
    color: rgba(255, 255, 255, 0.65);
    font-size: 14px;
  }

  .account-row p {
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .account-row strong {
    color: #fff;
  }

  .create-card,
  .room-card {
    padding: 22px;
    border: 1px solid rgba(255, 255, 255, 0.12);
    border-radius: 16px;
    background: rgba(255, 255, 255, 0.06);
  }

  .create-buttons {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 10px;
  }

  .join-form {
    display: grid;
    gap: 8px;
    margin-top: 22px;
    color: rgba(255, 255, 255, 0.75);
    font-size: 14px;
  }

  input {
    min-width: 0;
    flex: 1;
    padding: 10px 12px;
    border: 1px solid rgba(255, 255, 255, 0.18);
    border-radius: 9px;
    background: rgba(0, 0, 0, 0.2);
    color: #fff;
    font: inherit;
    text-transform: uppercase;
  }

  .list-section {
    margin-top: 24px;
  }

  .list-section h2 {
    margin-bottom: 10px;
  }

  .game-row {
    padding: 13px 0;
    border-bottom: 1px solid rgba(255, 255, 255, 0.1);
  }

  .game-row > div {
    display: grid;
    gap: 4px;
  }

  .game-row strong {
    color: #fff;
    font-size: 14px;
  }

  .game-row span,
  .wait-hint {
    color: rgba(255, 255, 255, 0.55);
    font-size: 13px;
  }

  .room-heading {
    align-items: flex-start;
  }

  .room-heading h2 {
    margin-bottom: 0;
  }

  .eyebrow,
  .room-code-label {
    margin: 0 0 6px;
    color: rgba(255, 255, 255, 0.52);
    font-size: 13px;
  }

  .room-state {
    color: #d3efc4;
    font-size: 13px;
  }

  .room-code-label {
    margin-top: 22px;
  }

  .invite-row code {
    color: #fff;
    font-size: 20px;
    font-weight: 700;
    letter-spacing: 0.14em;
  }

  .players {
    display: grid;
    gap: 8px;
    padding: 16px 0;
    margin-top: 16px;
    border-top: 1px solid rgba(255, 255, 255, 0.1);
    border-bottom: 1px solid rgba(255, 255, 255, 0.1);
  }

  .player-row span {
    color: rgba(255, 255, 255, 0.65);
  }

  .player-row strong {
    color: #fff;
  }

  .choose-prompt {
    margin: 18px 0 10px;
    color: rgba(255, 255, 255, 0.68);
    font-size: 14px;
  }

  .side-buttons {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 10px;
  }

  .side-buttons button {
    min-height: 46px;
    border: 1px solid rgba(255, 255, 255, 0.15);
    border-radius: 10px;
    background: rgba(255, 255, 255, 0.07);
    color: #fff;
    font: inherit;
    font-weight: 600;
    cursor: pointer;
  }

  .side-buttons button.chosen {
    border-color: #7bb8ff;
    background: rgba(123, 184, 255, 0.2);
  }

  .start-btn {
    width: 100%;
    margin-top: 14px;
  }

  .wait-hint {
    margin: 12px 0 0;
    line-height: 1.5;
  }

  .feedback {
    margin: 14px 0 0;
    font-size: 14px;
    line-height: 1.5;
  }

  .error {
    color: #ffb2a7;
  }

  .notice {
    color: #d3efc4;
  }

  @media (max-width: 520px) {
    .online-header {
      flex-wrap: wrap;
    }

    .online-header h1 {
      flex: 1;
      font-size: 22px;
    }

    .create-buttons {
      grid-template-columns: 1fr;
    }

    .room-card,
    .create-card {
      padding: 18px;
    }
  }
</style>
