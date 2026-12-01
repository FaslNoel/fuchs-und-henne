# Fuchs & Henne 🦊🐔

Ein traditionelles Brettspiel für zwei Spieler oder gegen den Computer.

## Jetzt spielen

[![Jetzt spielen](https://img.shields.io/badge/Jetzt%20spielen-%F0%9F%8E%AE%20Los!-2ea44f?style=for-the-badge)](https://faslnoel.github.io/fuchs-und-henne/)

## Spielregeln

- **Der Fuchs** bewegt sich in alle Richtungen, auch schräg. Er springt über eine Henne, um sie zu fressen. Es gibt zwei Füchse.
- **Die Hennen** bewegen sich nach unten (auch schräg) und seitwärts. Sie können nicht rückwärts ziehen.
- **Fuchs gewinnt:** Wenn weniger als 4 Hennen übrig sind.
- **Hennen gewinnen:** Wenn sie den Fuchs so einkreisen, dass er nicht mehr ziehen kann.

## Lokal starten

```bash
pnpm install
pnpm dev
```

## Build

```bash
pnpm build
pnpm check
```

## Online-Modus einrichten

Der Online-Modus verwendet Supabase Auth, Postgres und Realtime. Die Spielzüge werden serverseitig geprüft; der Browser darf den Spielstand nicht direkt ändern.

1. Lege `.env.local` anhand von `.env.example` an und trage die Supabase Project URL sowie den **Publishable Key** ein. Verwende niemals einen Secret- oder `service_role`-Key im Frontend.
2. Aktiviere im Supabase Dashboard unter **Authentication → Sign In / Providers** die E-Mail-Anmeldung. Für Anmeldung ohne zusätzliche E-Mail-Bestätigung deaktiviere dort die E-Mail-Bestätigung; die lokale Supabase-Konfiguration ist bereits entsprechend eingestellt.
3. Unter **Authentication → URL Configuration** ist die Site URL `https://faslnoel.github.io/fuchs-und-henne/`. Als Redirect URLs sind die Produktion `https://faslnoel.github.io/fuchs-und-henne/**` und für lokale Entwicklung `http://localhost:5173/**` erlaubt. Die Produktionsseite verwendet weiterhin ihre eigene URL.
4. Die Spielaktionen laufen über die authentifizierte Edge Function `game-api` in `supabase/functions/game-api/`; die Spielregeln und Transaktionen bleiben in den Postgres-Funktionen der Migration. Verknüpfe das Projekt mit `supabase link --project-ref prmtmololnvqztkovcmc` und deploye die Edge Function mit `supabase functions deploy game-api`, bevor du die Frontend-Version veröffentlichst.
5. Für GitHub-Anmeldung erstelle eine GitHub OAuth App. Setze deren Homepage URL auf `https://faslnoel.github.io/fuchs-und-henne/` und die Authorization callback URL auf `https://prmtmololnvqztkovcmc.supabase.co/auth/v1/callback`. Aktiviere GitHub unter **Authentication → Sign In / Providers → GitHub** und trage dort Client ID und Secret ein.
6. Für GitHub-Pages-Deployments setze `VITE_SUPABASE_URL` und `VITE_SUPABASE_PUBLISHABLE_KEY` unter **Settings → Secrets and variables → Actions** als Repository- oder Environment-Variable bzw. Secret. Die E-Mail-/Passwort- und GitHub-Optionen werden beide in der App angezeigt. Pushes auf `main` starten den Deploy automatisch; alternativ kannst du ihn unter **Actions → Deploy to GitHub Pages → Run workflow** manuell starten. Der Workflow bricht mit einer deutlichen Fehlermeldung ab, falls eine Supabase-Konfiguration fehlt.

Die Datenbankstruktur und Zugriffsregeln liegen in `supabase/migrations/`. Private Räume verwenden Einladungscodes; öffentliche Räume erscheinen in der Lobby. Beide Spieler wählen vor dem Start ihre Seite und können die Lobby jederzeit verlassen.

## Technologien

- Vite
- Svelte 5
- TypeScript
- Supabase Auth, Postgres und Realtime
