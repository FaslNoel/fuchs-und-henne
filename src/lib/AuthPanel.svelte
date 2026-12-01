<script lang="ts">
  import type { Session } from '@supabase/supabase-js';
  import { getSupabaseClient, isGitHubOAuthEnabled } from './supabase';

  let { onAuthenticated }: { onAuthenticated: (session: Session) => void } = $props();

  let email = $state('');
  let password = $state('');
  let isSignUp = $state(false);
  let busy = $state(false);
  let error = $state('');
  let notice = $state('');
  let emailConfirmationRequired = $state(false);
  const githubOAuthEnabled = isGitHubOAuthEnabled();

  function getOnlineLobbyRedirectUrl(): string {
    const url = new URL(window.location.href);
    url.searchParams.set('online', '1');
    return url.toString();
  }

  function getAuthErrorCode(cause: unknown): string | undefined {
    if (typeof cause !== 'object' || cause === null || !('code' in cause)) return undefined;
    return typeof cause.code === 'string' ? cause.code : undefined;
  }

  async function submitEmail(event: SubmitEvent) {
    event.preventDefault();
    busy = true;
    error = '';
    notice = '';
    emailConfirmationRequired = false;

    try {
      const supabase = getSupabaseClient();
      if (isSignUp) {
        const { data, error: signUpError } = await supabase.auth.signUp({
          email: email.trim(),
          password,
          options: { emailRedirectTo: getOnlineLobbyRedirectUrl() },
        });
        if (signUpError) throw signUpError;
        if (data.session) {
          onAuthenticated(data.session);
        } else {
          emailConfirmationRequired = true;
          notice = 'Konto erstellt. Bestätige deine E-Mail-Adresse. Danach kehrst du automatisch zur Online-Lobby zurück.';
        }
      } else {
        const { data, error: signInError } = await supabase.auth.signInWithPassword({
          email: email.trim(),
          password,
        });
        if (signInError) throw signInError;
        if (!data.session) throw new Error('Die Anmeldung hat keine Sitzung zurückgegeben.');
        onAuthenticated(data.session);
      }
    } catch (cause) {
      if (getAuthErrorCode(cause) === 'email_not_confirmed') {
        emailConfirmationRequired = true;
        error = 'Bitte bestätige zuerst deine E-Mail-Adresse über den Link in deinem Posteingang oder Spam-Ordner.';
      } else {
        error = cause instanceof Error ? cause.message : 'Anmeldung fehlgeschlagen.';
      }
    } finally {
      busy = false;
    }
  }

  async function resendEmailConfirmation() {
    if (!email.trim()) {
      error = 'Gib zuerst deine E-Mail-Adresse ein.';
      return;
    }

    busy = true;
    error = '';
    notice = '';
    try {
      const { error: resendError } = await getSupabaseClient().auth.resend({
        type: 'signup',
        email: email.trim(),
        options: { emailRedirectTo: getOnlineLobbyRedirectUrl() },
      });
      if (resendError) throw resendError;
      notice = 'Bestätigungs-E-Mail erneut gesendet. Prüfe auch deinen Spam-Ordner.';
    } catch (cause) {
      error =
        getAuthErrorCode(cause) === 'over_email_send_rate_limit'
          ? 'Zu viele Anfragen. Warte mindestens 50 Sekunden und versuche es erneut.'
          : cause instanceof Error
            ? cause.message
            : 'Bestätigungs-E-Mail konnte nicht gesendet werden.';
    } finally {
      busy = false;
    }
  }

  async function signInWithGitHub() {
    busy = true;
    error = '';
    notice = '';
    try {
      const { error: signInError } = await getSupabaseClient().auth.signInWithOAuth({
        provider: 'github',
        options: { redirectTo: getOnlineLobbyRedirectUrl() },
      });
      if (signInError) throw signInError;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : 'GitHub-Anmeldung fehlgeschlagen.';
      busy = false;
    }
  }

</script>

<section class="auth-card" aria-labelledby="auth-heading">
  <h2 id="auth-heading">Online spielen</h2>
  <p class="intro">Melde dich an, um ein Spiel zu erstellen oder beizutreten.</p>

  {#if githubOAuthEnabled}
    <button type="button" class="github-btn" onclick={signInWithGitHub} disabled={busy}>
      Mit GitHub anmelden
    </button>
    <div class="separator"><span>oder mit E-Mail</span></div>
  {:else}
    <p class="feedback notice">
      GitHub-Anmeldung ist noch nicht eingerichtet. Aktiviere den GitHub-Provider in Supabase und setze danach
      <code>VITE_GITHUB_OAUTH_ENABLED=true</code>.
    </p>
  {/if}

  <form onsubmit={submitEmail}>
    <label>
      E-Mail-Adresse
      <input bind:value={email} type="email" autocomplete="email" required />
    </label>
    <label>
      Passwort
      <input
        bind:value={password}
        type="password"
        autocomplete={isSignUp ? 'new-password' : 'current-password'}
        minlength="8"
        required
      />
    </label>
    <button type="submit" class="primary-btn" disabled={busy}>
      {busy ? 'Bitte warten…' : isSignUp ? 'Konto erstellen' : 'Anmelden'}
    </button>
  </form>

  {#if emailConfirmationRequired}
    <button type="button" class="switch-btn" onclick={resendEmailConfirmation} disabled={busy}>
      {busy ? 'Bitte warten…' : 'Bestätigungs-E-Mail erneut senden'}
    </button>
  {/if}

  <button
    type="button"
    class="switch-btn"
    onclick={() => {
      isSignUp = !isSignUp;
      error = '';
      notice = '';
      emailConfirmationRequired = false;
    }}
    disabled={busy}
  >
    {isSignUp ? 'Schon ein Konto? Anmelden' : 'Noch kein Konto? Registrieren'}
  </button>

  {#if error}
    <p class="feedback error" role="alert">{error}</p>
  {/if}
  {#if notice}
    <p class="feedback notice" role="status">{notice}</p>
  {/if}
</section>

<style>
  .auth-card {
    width: 100%;
    padding: 28px;
    border: 1px solid rgba(255, 255, 255, 0.12);
    border-radius: 16px;
    background: rgba(255, 255, 255, 0.06);
  }

  h2 {
    margin: 0;
    color: #fff;
    font-size: 22px;
  }

  .intro {
    margin: 8px 0 20px;
    color: rgba(255, 255, 255, 0.62);
  }

  form {
    display: grid;
    gap: 14px;
  }

  label {
    display: grid;
    gap: 6px;
    color: rgba(255, 255, 255, 0.8);
    font-size: 14px;
  }

  input {
    width: 100%;
    padding: 11px 12px;
    border: 1px solid rgba(255, 255, 255, 0.18);
    border-radius: 9px;
    background: rgba(0, 0, 0, 0.2);
    color: #fff;
    font: inherit;
  }

  button {
    min-height: 42px;
    border: 0;
    border-radius: 9px;
    font: inherit;
    font-weight: 600;
    cursor: pointer;
  }

  button:disabled {
    cursor: wait;
    opacity: 0.6;
  }

  .github-btn,
  .primary-btn {
    width: 100%;
    color: #fff;
  }

  .github-btn {
    background: #24292f;
  }

  .primary-btn {
    background: #4a8f3a;
  }

  .separator {
    display: flex;
    align-items: center;
    gap: 12px;
    margin: 18px 0;
    color: rgba(255, 255, 255, 0.45);
    font-size: 13px;
  }

  .separator::before,
  .separator::after {
    height: 1px;
    flex: 1;
    background: rgba(255, 255, 255, 0.12);
    content: '';
  }

  .switch-btn {
    width: 100%;
    margin-top: 12px;
    background: transparent;
    color: #b7dba8;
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
    .auth-card {
      padding: 20px;
    }
  }
</style>
