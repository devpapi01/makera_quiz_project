# Project memory

## Product intent & audience

- Application for managing candidate files, action plans, questionnaire opening/closing, and individual authorizations.
- Admin role can read candidate dossiers, manage action plans, open/close the questionnaire, and authorize individuals.
- Audience includes administrators and candidates (recruitment/evaluation workflow).

## Brand personality & voice

- UI copy is in French, including transactional emails (invitation emails should read e.g. "Bienvenue sur Makera Quiz… Commencer").

## Visual design & UX direction

- Login screen includes a "Mot de passe oublié ?" (forgot password) flow.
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
- **Candidate invitations**: sent via a deployed Supabase Edge Function; site URL is configured in Edge Functions → Secrets. Invitation links point to `https://makera-quiz.bolt.host/invite/accept...`; old/wrong domains in links indicate a stale site-URL secret.
- Candidates set a password via the invite link, land in the candidate questionnaire area (never admin), and can later sign in with "Continuer avec Google" using the same email.
- **Email sending**: built-in Supabase auth email has low hourly limits on the free tier; plan is to switch to a real SMTP or Resend (already used for the published-report email). Resend migration pending API key from user.
- **Invite email template**: customized in Supabase Dashboard → Authentication → Emails → Templates → "Invite user" (French copy with `{{ .ConfirmationURL }}` link). Template edits live in Supabase, not in code.
- Invitation endpoint requires an authenticated admin session; testing must be done in the browser by the user (logs visible in Supabase → Logs → invitation function).

## Open questions & assumptions

- Exact non-admin roles and their permissions are not yet documented.
- Whether the questionnaire is a single global instance or per-candidate is unconfirmed.
- Frontend routing structure and admin dashboard component inventory are not yet fully inferred.
- Whether candidate invitation emails actually send (user test pending) and whether to migrate sending to Resend.