import { createClient } from "npm:@supabase/supabase-js@2";

declare const Deno: { env: { get(name: string): string | undefined }; serve(handler: (request: Request) => Response | Promise<Response>): void };
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") return json({ error: "Méthode non autorisée." }, 405);
  const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY"), service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const authorization = request.headers.get("Authorization");
  if (!url || !anon || !service || !authorization?.startsWith("Bearer ")) return json({ error: "Connexion requise." }, 401);
  const caller = createClient(url, anon, { global: { headers: { Authorization: authorization } }, auth: { persistSession: false } });
  const { data: { user }, error: authError } = await caller.auth.getUser();
  if (authError || !user) return json({ error: "Session invalide." }, 401);
  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { data: adminProfile } = await admin.from("profiles").select("role").eq("id", user.id).single();
  if (adminProfile?.role !== "admin") return json({ error: "Réservé à l’administration." }, 403);
  let input: { assessmentId?: string; forceNotification?: boolean };
  try { input = await request.json(); } catch { return json({ error: "Requête invalide." }, 400); }
  const assessmentId = input.assessmentId?.trim() || "";
  if (!/^[0-9a-f-]{36}$/i.test(assessmentId)) return json({ error: "Passation invalide." }, 400);
  const [{ data: assessment, error: assessmentError }, { data: report, error: reportError }] = await Promise.all([
    admin.from("assessments").select("id,owner_id,status").eq("id", assessmentId).eq("status", "completed").single(),
    admin.from("assessment_action_plans").select("assessment_id,published_at,notification_sent_at").eq("assessment_id", assessmentId).maybeSingle(),
  ]);
  if (assessmentError || !assessment) return json({ error: "Passation terminée introuvable." }, 404);
  if (reportError || !report) return json({ error: "Enregistrez le plan d’action avant de publier le rapport." }, 409);
  const publishedAt = report.published_at || new Date().toISOString();
  if (!report.published_at) {
    const { error } = await admin.from("assessment_action_plans").update({ published_at: publishedAt, published_by: user.id }).eq("assessment_id", assessmentId);
    if (error) return json({ error: "Le rapport n’a pas pu être publié." }, 500);
  }
  const { data: candidate, error: candidateError } = await admin.from("profiles").select("name,email").eq("id", assessment.owner_id).eq("role", "candidate").single();
  if (candidateError || !candidate?.email) return json({ published: true, notified: false, error: "Rapport publié, mais l’adresse e-mail est introuvable." });
  const resendKey = Deno.env.get("RESEND_API_KEY"), from = Deno.env.get("MAIL_FROM"), site = Deno.env.get("APP_SITE_URL")?.replace(/\/$/, "");
  if (!resendKey || !from || !site) return json({ published: true, notified: false, error: "Rapport publié. Configurez RESEND_API_KEY, MAIL_FROM et APP_SITE_URL pour envoyer l’e-mail." });
  if (report.notification_sent_at && !input.forceNotification) return json({ published: true, notified: true, alreadyNotified: true });
  const link = `${site}/app/rapport/${assessmentId}`;
  const mail = await fetch("https://api.resend.com/emails", { method: "POST", headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" }, body: JSON.stringify({ from, to: [candidate.email], subject: "Votre retour d’évaluation Makera est disponible", html: `<p>Bonjour ${escapeHtml(candidate.name || "")},</p><p>Votre rapport d’évaluation et les retours de votre coach sont maintenant disponibles dans votre espace candidat.</p><p><a href="${link}">Consulter mon rapport</a></p><p>Connectez-vous à votre compte pour accéder au contenu confidentiel.</p><p>Makera Institute</p>` }) });
  if (!mail.ok) return json({ published: true, notified: false, error: "Rapport publié, mais l’envoi de l’e-mail a échoué. Vous pouvez réessayer." });
  const { error: updateError } = await admin.from("assessment_action_plans").update({ notification_sent_at: new Date().toISOString() }).eq("assessment_id", assessmentId);
  if (updateError) return json({ published: true, notified: true, error: "E-mail envoyé, mais son statut n’a pas pu être enregistré." });
  return json({ published: true, notified: true });
});

function escapeHtml(value: string): string { return value.replace(/[&<>"']/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[character] || character); }


 trailing newline to trigger deploy detection