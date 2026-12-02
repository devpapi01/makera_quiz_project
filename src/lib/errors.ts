/**
 * Translate technical / English errors into clear French messages.
 * Supabase Auth and Postgres errors reach the UI in English; this maps the
 * common cases to friendly French text and keeps already-French messages
 * (from our own SQL functions and edge functions) as-is.
 */

const AUTH_ERROR_PATTERNS: Array<{ pattern: RegExp; message: string }> = [
  { pattern: /invalid login credentials/i, message: "Adresse e-mail ou mot de passe incorrect." },
  { pattern: /email not confirmed/i, message: "Votre adresse e-mail n'a pas encore été confirmée." },
  { pattern: /user not found/i, message: "Aucun compte n'existe pour cette adresse." },
  { pattern: /user already (registered|exists)/i, message: "Un compte existe déjà pour cette adresse." },
  { pattern: /new password should be different/i, message: "Le nouveau mot de passe doit être différent de l'ancien." },
  { pattern: /password should be at least \d+ characters/i, message: "Le mot de passe est trop court (10 caractères minimum)." },
  { pattern: /signups? not allowed/i, message: "L'inscription n'est pas autorisée. L'accès se fait sur invitation uniquement." },
  { pattern: /database error/i, message: "Erreur temporaire du service de connexion. Réessayez dans un instant." },
  { pattern: /email address is invalid|invalid email/i, message: "Adresse e-mail invalide." },
  { pattern: /token (has expired|is invalid)|invalid token|expired/i, message: "Ce lien a expiré ou a déjà été utilisé. Demandez un nouveau lien." },
  { pattern: /over (request|email) rate limit|rate limit exceeded/i, message: "Trop de tentatives. Réessayez dans quelques minutes." },
  { pattern: /anonymous sign-?ins are disabled/i, message: "L'accès anonyme n'est pas disponible." },
  { pattern: /failed to fetch|networkerror|load failed/i, message: "Connexion au serveur impossible. Vérifiez votre accès à Internet." },
  { pattern: /permission denied|row-level security/i, message: "Vous n'avez pas les droits nécessaires pour cette action." },
  { pattern: /jwt (expired|invalid)|session (expired|missing|not found)/i, message: "Votre session a expiré. Reconnectez-vous." },
];

// Messages thrown by our SQL functions and edge functions already start with
// a French capitalised sentence; detect the common openings to avoid
// double-translating them.
function looksFrench(message: string): boolean {
  return /\b(réservé|impossible|introuvable|invalide|expiré|réessayez|vérifiez|autorisation|connexion|passation|invitation|e-mail)\b/i.test(
    message,
  );
}

export function toFrenchError(error: unknown): string {
  const raw =
    error instanceof Error
      ? error.message
      : typeof error === "string"
        ? error
        : "";
  const message = (raw || "").trim();
  if (!message) return "Une erreur inattendue est survenue. Réessayez.";
  if (looksFrench(message)) return message;
  for (const entry of AUTH_ERROR_PATTERNS)
    if (entry.pattern.test(message)) return entry.message;
  return "Une erreur inattendue est survenue. Réessayez dans un instant.";
}
