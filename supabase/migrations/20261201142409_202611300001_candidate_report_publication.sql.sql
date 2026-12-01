/*
# Candidate report publication

## Features
- Admin can publish a completed candidate report; the candidate can then read
  their own published report from their space.
- Publishing resets whenever the plan or feedback changes (unpublish until
  republished).

## Schema changes
- `assessment_action_plans`: adds
  - `published_at` timestamptz (when the report was published, null = draft)
  - `published_by` uuid -> auth.users (admin who published)
  - `notification_sent_at` timestamptz (when the notification email was sent)

## Security
- New SELECT policy for candidates: a candidate can read their own action plan
  ONLY when `published_at` is set and the parent assessment is completed and
  owned by them. Admin read policy stays unchanged.
- `admin_save_assessment_action_plan` resets publication on save (draft mode).
- `admin_save_assessment_feedback` resets publication when feedback changes.
*/

alter table public.assessment_action_plans
  add column if not exists published_at timestamptz,
  add column if not exists published_by uuid references auth.users(id) on delete set null,
  add column if not exists notification_sent_at timestamptz;

drop policy if exists "assessment_action_plans_candidate_published_read" on public.assessment_action_plans;
create policy "assessment_action_plans_candidate_published_read"
  on public.assessment_action_plans for select to authenticated
  using (
    published_at is not null
    and exists (
      select 1 from public.assessments a
      where a.id = assessment_id and a.owner_id = (select auth.uid()) and a.status = 'completed'
    )
  );

create or replace function public.admin_save_assessment_action_plan(
  p_assessment_id uuid,
  p_action_plan jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select public.is_admin()) then
    raise exception 'Réservé à l’administration.' using errcode = '42501';
  end if;
  if p_action_plan is null
    or jsonb_typeof(p_action_plan) is distinct from 'object'
    or char_length(p_action_plan::text) > 50000
    or jsonb_typeof(p_action_plan->'aspects') is distinct from 'object'
    or jsonb_typeof(p_action_plan->'globalActions') is distinct from 'array'
    or char_length(coalesce(p_action_plan->>'coachName', '')) > 120
    or char_length(coalesce(p_action_plan->>'reassessmentDate', '')) > 10
  then
    raise exception 'Le plan d’action est invalide.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_action_plan->'globalActions') > 80 then
    raise exception 'Le plan d’action contient trop d’actions.' using errcode = '22023';
  end if;
  insert into public.assessment_action_plans (assessment_id, action_plan, updated_at, published_at, published_by, notification_sent_at)
    select id, p_action_plan, now(), null, null, null
    from public.assessments where id = p_assessment_id and status = 'completed'
    on conflict (assessment_id) do update
      set action_plan = excluded.action_plan, updated_at = excluded.updated_at,
          published_at = null, published_by = null, notification_sent_at = null;
  if not found then
    raise exception 'Passation terminée introuvable.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_save_assessment_action_plan(uuid,jsonb) from public, anon;
grant execute on function public.admin_save_assessment_action_plan(uuid,jsonb) to authenticated;

create or replace function public.admin_save_assessment_feedback(
  p_assessment_id uuid,
  p_feedback text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (select public.is_admin()) then
    raise exception 'Réservé à l’administration.' using errcode = '42501';
  end if;
  if char_length(coalesce(p_feedback, '')) > 5000 then
    raise exception 'Le commentaire ne peut pas dépasser 5 000 caractères.'
      using errcode = '22023';
  end if;
  update public.assessments set admin_feedback = nullif(trim(coalesce(p_feedback, '')), '')
    where id = p_assessment_id and status = 'completed';
  if not found then
    raise exception 'Passation terminée introuvable.' using errcode = 'P0002';
  end if;
  update public.assessment_action_plans set published_at = null, published_by = null, notification_sent_at = null
    where assessment_id = p_assessment_id;
end;
$$;

revoke all on function public.admin_save_assessment_feedback(uuid,text) from public, anon;
grant execute on function public.admin_save_assessment_feedback(uuid,text) to authenticated;
