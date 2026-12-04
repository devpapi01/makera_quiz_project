# Project memory

## Product intent & audience

- Application for managing candidate files, action plans, questionnaire opening/closing, and individual authorizations.
- Admin role can read candidate dossiers, manage action plans, open/close the questionnaire, and authorize individuals.
- Audience includes administrators and candidates (recruitment/evaluation workflow).

## Brand personality & voice

- UI copy is in French, including transactional emails (invitation emails read e.g. "Bienvenue sur Makera Quiz… Commencer").

## Visual design & UX direction

- Login screen includes a "Mot de passe oublié ?" flow.
- Admin space is distinct from the candidate-facing questionnaire area.
- Admin area has a "Candidats" menu with an invitation flow (email input, name, project fields).
- Branding cues observed: green accent (#267653), rounded buttons, "Makera Institute" signature in emails.

## Decisions, constraints & rationale

- **Backend**: Supabase (Auth + PostgreSQL).
- **Auth table**: `auth.users`; profiles are created via a database trigger `create_profile_for_invited_user` that reads `raw_app_meta_data->>'makera_role'`.
- **Roles**: stored in `makera_role` metadata field; known value `admin`.
- **Profiles table**: contains `authorized` (boolean) and role fields; admin profiles auto-set to `authorized = true`.
- Admin accounts are seeded via direct insert into `auth.users` with bcrypt-hashed password; `confirmed_at` is a generated column (must not be set manually).
- Recommended: admin passwords ≥ 10 characters for production; current seed password is short and should be rotated.
- **Authorization lifecycle (inverted per user request, applied via DB migration)**: invited candidates are `authorized = true` immediately after accepting the invite; on questionnaire submission they are automatically suspended (can see results but cannot start a new attempt); the admin can re-authorize for a new attempt from the candidate list. Applies to all future candidates via DB logic; pre-existing candidates keep their current state (admin can manually re-authorize).
- **Candidate invitations**: sent via a deployed Supabase Edge Function; site URL is configured in Edge Functions → Secrets. Invitation links point to `https://makera-quiz.bolt.host/invite/accept...`; old/wrong domains in links indicate a stale site-URL secret.
- Candidates set a password via the invite link, land in the candidate questionnaire area (never admin), and can later sign in with "Continuer avec Google" using the same email.
- **Email sending**: built-in Supabase auth email has low hourly limits on the free tier. Since mid-2026, Supabase blocks email template customization on free projects **only when using the built-in mail server**; adding a custom SMTP unlocks templates without a paid plan.
- **Plan chosen**: use Resend as custom SMTP (host `smtp.resend.com`, port 587, sender like `invitations@domaine`) configured in Supabase → Authentication → SMTP Settings, which unlocks the "Invite user" template editor and raises send volume. Alternative (not chosen yet): send invitation emails directly from the Edge Function via Resend API, like the existing report-publication email.
- Resend API key still pending from user; it must go into secrets, never code.
- **Invite email template**: customized in Supabase Dashboard → Authentication → Emails → Templates → "Invite user" (French copy with `{{ .ConfirmationURL }}` link). Template edits live in Supabase, not in code.
- Invitation endpoint requires an authenticated admin session; testing must be done in the browser by the user (logs visible in Supabase → Logs → invitation function).

## Open questions & assumptions

- User must create the Resend account and provide the API key; then decide between SMTP option (dashboard setup) vs Edge Function sending (code change).
- Whether candidate invitation emails actually send (user test pending) after SMTP switch.
- Whether the automated suspend-on-submission behavior works end-to-end (user test pending: invite → pass quiz → submit → status "Accès suspendu").
- Exact non-admin roles and their permissions are not yet documented.
- Whether the questionnaire is a single global instance or per-candidate is unconfirmed.
- Frontend routing structure and admin dashboard component inventory are not yet fully inferred.