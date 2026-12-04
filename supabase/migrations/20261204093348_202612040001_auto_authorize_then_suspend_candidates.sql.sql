/*
# Auto-authorize invited candidates, suspend after submission

1. Plain-English explanation
- Previously: an invited candidate's profile was created with `authorized = false`,
  so the admin had to manually authorize each candidate BEFORE they could start the quiz.
- Now: an invited candidate is authorized immediately on accepting their invitation
  (they can take the quiz right away). When they SUBMIT the quiz, their access is
  automatically suspended. The admin can then re-authorize them from the admin area
  (existing "Accès autorisé / Accès suspendu" toggle) if they should pass again.

2. Modified functions
- `create_profile_for_invited_user`: the candidate branch now inserts the profile
  with `authorized = true` instead of `false`. Admin branch unchanged.
- `submit_assessment`: after a successful submission (status moves to 'completed'),
  the submitting candidate's profile is set to `authorized = false`. The score,
  result and all validations are unchanged. Suspension happens only after the
  submission transaction's update succeeded.

3. Security
- Both functions remain SECURITY DEFINER with a locked search_path.
- No new grants; existing EXECUTE grants/revocations are preserved by CREATE OR REPLACE.
- RLS policies are untouched: the INSERT policy for assessments still requires
  `authorized = true` at quiz start, so a suspended candidate cannot start a new attempt.
*/

-- 1. Invited candidates are authorized as soon as their profile is created.
create or replace function public.create_profile_for_invited_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare invite_record public.invitations%rowtype;
begin
  -- The first administrator is provisioned through trusted Supabase service-role app metadata.
  if new.raw_app_meta_data->>'makera_role' = 'admin' then
    insert into public.profiles(id,email,name,role,authorized)
      values (new.id,lower(new.email),coalesce(new.raw_user_meta_data->>'name','Équipe Makera'),'admin',true);
    return new;
  end if;
  if coalesce(new.raw_app_meta_data->>'provider','') = 'email' then
    select * into invite_record from public.invitations i
      where lower(i.email) = lower(new.email) and i.status = 'pending' and i.expires_at > now()
      order by i.created_at desc limit 1;
    if not found then
      raise exception 'An active Makera invitation is required.' using errcode = '42501';
    end if;
    insert into public.profiles(id,email,name,role,project,authorized)
      values (new.id,lower(new.email),invite_record.candidate_name,'candidate',invite_record.project,true);
    update public.invitations set status='sent' where id=invite_record.id;
  else
    return new;
  end if;
  return new;
end;
$$;

-- 2. Submitting the quiz suspends the candidate's access.
create or replace function public.submit_assessment(
  assessment_id uuid,
  submitted_responses jsonb,
  submitted_reflections jsonb,
  submitted_swot jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  answer_count integer;
  total_score integer;
  global_score integer;
  profile_index integer;
  filled_count integer;
  swot_section record;
  section_len integer;
  profile_names text[] := array[
    'Potentiel à découvrir',
    'Potentiel à éveiller',
    'Potentiel en construction',
    'Potentiel prometteur',
    'Potentiel affirmé',
    'Potentiel élevé'
  ];
  profile_readings text[] := array[
    'L’entrepreneuriat est encore éloigné du profil actuel. Le découvrir pas à pas, avec un accompagnement rapproché.',
    'Quelques bases existent. Une formation et un accompagnement sont nécessaires avant de se lancer.',
    'Des bases réelles mais encore fragiles. Travailler en priorité les aspects les plus faibles.',
    'Un profil d’entrepreneur qui prend forme. Consolider les points faibles pour gagner en solidité.',
    'Un bon profil d’entrepreneur. Consolider les derniers points faibles et passer à l’étape suivante.',
    'Un profil entrepreneurial très solide. Passer à l’action et viser la croissance.'
  ];
begin
  if jsonb_typeof(submitted_responses) <> 'array'
    or jsonb_array_length(submitted_responses) <> 8
    or jsonb_typeof(submitted_reflections) <> 'array'
    or jsonb_array_length(submitted_reflections) <> 8 then
    raise exception 'Les huit dimensions sont requises.' using errcode = '22023';
  end if;

  if exists(
    select 1 from jsonb_array_elements(submitted_reflections) as reflection(value)
    where jsonb_typeof(reflection.value) is distinct from 'string'
      or char_length(reflection.value #>> '{}') > 2000
  ) then
    raise exception 'Chaque réflexion doit être un texte de 2 000 caractères maximum.' using errcode = '22023';
  end if;

  if exists(
    select 1
    from jsonb_array_elements(submitted_responses) as dimension(value)
    where jsonb_typeof(dimension.value) <> 'array'
      or (jsonb_typeof(dimension.value) = 'array' and jsonb_array_length(dimension.value) <> 7)
  ) then
    raise exception 'Chaque dimension doit contenir sept affirmations.' using errcode = '22023';
  end if;

  select count(*), coalesce(sum((answer.value #>> '{}')::integer), 0)
    into answer_count, total_score
    from jsonb_array_elements(submitted_responses) as dimension(value)
    cross join lateral jsonb_array_elements(dimension.value) as answer(value)
    where jsonb_typeof(answer.value) = 'number'
      and answer.value #>> '{}' ~ '^[0-5]$';
  if answer_count <> 56 then
    raise exception 'Les 56 réponses doivent être comprises entre 0 et 5.' using errcode = '22023';
  end if;

  if jsonb_typeof(submitted_swot) is distinct from 'object' then
    raise exception 'Les quatre rubriques de l’analyse SWOT sont requises.' using errcode = '22023';
  end if;
  if jsonb_object_length(submitted_swot) <> 4
    or not (submitted_swot ?& array['strengths','weaknesses','opportunities','threats']) then
    raise exception 'Les quatre rubriques de l’analyse SWOT sont requises.' using errcode = '22023';
  end if;

  for swot_section in select key, value from jsonb_each(submitted_swot) loop
    section_len := case when jsonb_typeof(swot_section.value) = 'array'
      then jsonb_array_length(swot_section.value) else -1 end;
    if jsonb_typeof(swot_section.value) <> 'array' or section_len <> 3 then
      raise exception 'Chaque rubrique SWOT doit contenir trois champs.' using errcode = '22023';
    end if;
    if exists(
      select 1 from jsonb_array_elements(swot_section.value) as entry(value)
      where jsonb_typeof(entry.value) <> 'string'
        or char_length(entry.value #>> '{}') > 500
    ) then
      raise exception 'Chaque élément SWOT doit être du texte de 500 caractères maximum.' using errcode = '22023';
    end if;
    select count(*) into filled_count
      from jsonb_array_elements(swot_section.value) as entry(value)
      where char_length(trim(entry.value #>> '{}')) > 0;
    if filled_count < 2 then
      raise exception 'Chaque rubrique SWOT doit comporter au moins deux éléments.' using errcode = '22023';
    end if;
  end loop;

  global_score := round(total_score::numeric / 280 * 100)::integer;
  profile_index := least(5, floor(global_score::numeric / 100 * 6)::integer) + 1;
  update public.assessments
    set responses = submitted_responses,
        reflections = submitted_reflections,
        swot = submitted_swot,
        status = 'completed',
        completed_at = now(),
        updated_at = now(),
        result = jsonb_build_object(
          'score', global_score,
          'level', profile_index - 1,
          'profile', profile_names[profile_index],
          'reading', profile_readings[profile_index]
        )
    where id = assessment_id and owner_id = auth.uid() and status = 'in_progress';
  if not found then
    raise exception 'Passation inaccessible ou déjà terminée.' using errcode = '42501';
  end if;

  -- Access is suspended once the quiz is submitted; the admin can re-authorize.
  update public.profiles
    set authorized = false, updated_at = now()
    where id = auth.uid() and role = 'candidate';

  return jsonb_build_object(
    'score', global_score,
    'level', profile_index - 1,
    'profile', profile_names[profile_index],
    'reading', profile_readings[profile_index]
  );
end;
$$;

revoke all on function public.submit_assessment(uuid, jsonb, jsonb, jsonb)
  from public, anon;
grant execute on function public.submit_assessment(uuid, jsonb, jsonb, jsonb)
  to authenticated;
