-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 — v6.1 Zero-Data-Loss Cloud Migration
-- Adds strictly private cell phone (required for player self-entry/claim) and
-- optional email to public.player_secrets (ZERO public access, Commissioner-only!).
--
-- Safe to run on the live Supabase project with existing players (100% additive
-- & idempotent; preserves all 10+ live players, picks, and claim codes!).
-- =============================================================================

-- 1. Add strictly private contact columns to player_secrets (no public RLS!)
alter table public.player_secrets add column if not exists phone text;
alter table public.player_secrets add column if not exists email text;

-- 2. Internal Validation / Normalization Helpers (revoked from public/anon/auth)
create or replace function public._normalize_us_phone(raw text)
returns text
language plpgsql
immutable
security definer
set search_path = public, extensions
as $$
declare
  digits text := regexp_replace(coalesce(raw, ''), '\D', '', 'g');
begin
  if length(digits) = 11 and left(digits, 1) = '1' then
    digits := substr(digits, 2);
  end if;
  if length(digits) <> 10 then
    raise exception 'Valid 10-digit cell phone number is required';
  end if;
  return digits;
end;
$$;

create or replace function public._normalize_optional_email(raw text)
returns text
language plpgsql
immutable
security definer
set search_path = public, extensions
as $$
declare
  clean text := lower(btrim(coalesce(raw, '')));
begin
  if clean = '' then
    return null;
  end if;
  if clean !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(clean) > 120 then
    raise exception 'Please enter a valid email address (or leave blank)';
  end if;
  return clean;
end;
$$;

revoke execute on function public._normalize_us_phone(text) from public, anon, authenticated;
revoke execute on function public._normalize_optional_email(text) from public, anon, authenticated;

-- 3. Drop old RPC signatures cleanly so PostgREST has zero ambiguous overloads
drop function if exists public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean);
drop function if exists public.submit_new_player_bracket(text, integer, jsonb, text);
drop function if exists public.claim_player_bracket(text, text);

-- 4. RPC: Commissioner Upsert Player (supports optional private phone & email)
--    Passing NULL for p_phone/p_email preserves existing saved values;
--    passing '' clears the field; passing non-blank validates & saves cleanly!
create or replace function public.commissioner_upsert_player(
  p_id uuid,
  p_name text,
  p_tiebreaker integer,
  p_picks jsonb,
  p_approved boolean default true,
  p_phone text default null,
  p_email text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  clean_name text := btrim(coalesce(p_name, ''));
  clean_picks jsonb := coalesce(p_picks, '{"bowls":{},"cfp":{}}'::jsonb);
  row_player public.players;
  v_code text;
  v_phone text;
  v_email text;
  cur_sec public.player_secrets;
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  if clean_name = '' or length(clean_name) > 40 then
    raise exception 'Player name must be 1 to 40 characters';
  end if;

  if p_id is not null and exists (select 1 from public.players where id = p_id) then
    update public.players
       set name = clean_name,
           tiebreaker = p_tiebreaker,
           picks = clean_picks,
           approved = coalesce(p_approved, true),
           updated_at = now()
     where id = p_id
     returning * into row_player;
  else
    insert into public.players (name, tiebreaker, picks, is_claimed, approved)
    values (clean_name, p_tiebreaker, clean_picks, false, coalesce(p_approved, true))
    on conflict (name) do update
      set tiebreaker = excluded.tiebreaker,
          picks = excluded.picks,
          approved = excluded.approved,
          updated_at = now()
    returning * into row_player;
  end if;

  select * into cur_sec from public.player_secrets where player_id = row_player.id;

  -- Resolve phone: NULL preserves existing, '' clears, non-blank normalizes 10 digits
  if p_phone is null then
    v_phone := cur_sec.phone;
  elsif btrim(p_phone) = '' then
    v_phone := null;
  else
    v_phone := public._normalize_us_phone(p_phone);
  end if;

  -- Resolve email: NULL preserves existing, '' clears, non-blank validates lowercase
  if p_email is null then
    v_email := cur_sec.email;
  elsif btrim(p_email) = '' then
    v_email := null;
  else
    v_email := public._normalize_optional_email(p_email);
  end if;

  if not found then
    v_code := case when row_player.is_claimed then null else public._generate_claim_code() end;
    insert into public.player_secrets (player_id, claim_code, phone, email, updated_at)
    values (row_player.id, v_code, v_phone, v_email, now());
  else
    v_code := cur_sec.claim_code;
    if not row_player.is_claimed and v_code is null then
      v_code := public._generate_claim_code();
    end if;
    update public.player_secrets
       set claim_code = v_code,
           phone = v_phone,
           email = v_email,
           updated_at = now()
     where player_id = row_player.id;
  end if;

  return to_jsonb(row_player) || jsonb_build_object(
    'claim_code', v_code,
    'phone', v_phone,
    'email', v_email
  );
end;
$$;

-- 5. RPC: Commissioner List Player Contacts (claim_code + phone + email; NEVER pin_hash!)
create or replace function public.commissioner_list_player_contacts()
returns table(player_id uuid, claim_code text, phone text, email text)
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  return query
    select ps.player_id, ps.claim_code, ps.phone, ps.email
    from public.player_secrets ps;
end;
$$;

-- 6. RPC: Claim Pre-Entered Bracket (Requires valid 10-digit cell phone + PIN; optional email)
create or replace function public.claim_player_bracket(
  p_claim_code text,
  p_pin text,
  p_phone text,
  p_email text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code  text := upper(btrim(coalesce(p_claim_code, '')));
  v_pin   text := btrim(coalesce(p_pin, ''));
  v_phone text := public._normalize_us_phone(p_phone);
  v_email text := public._normalize_optional_email(p_email);
  v_pid   uuid;
  row_player public.players;
begin
  if v_code = '' then
    raise exception 'Claim code is required';
  end if;
  if v_pin !~ '^\d{4,6}$' then
    raise exception 'PIN must be 4 to 6 digits';
  end if;

  select ps.player_id into v_pid
  from public.player_secrets ps
  join public.players p on p.id = ps.player_id
  where upper(ps.claim_code) = v_code
    and p.is_claimed = false;

  if v_pid is null then
    raise exception 'Invalid or already claimed code. Ask a Commissioner to reset your claim code.';
  end if;

  update public.players
     set is_claimed = true,
         owner_user_id = auth.uid(),
         updated_at = now()
   where id = v_pid
   returning * into row_player;

  update public.player_secrets
     set pin_hash = crypt(v_pin, gen_salt('bf')),
         claim_code = null,
         phone = v_phone,
         email = coalesce(v_email, email),
         updated_at = now()
   where player_id = v_pid;

  return to_jsonb(row_player);
end;
$$;

-- 7. RPC: Submit New Player Bracket (Requires valid 10-digit cell phone + PIN; optional email)
create or replace function public.submit_new_player_bracket(
  p_name text,
  p_tiebreaker integer,
  p_picks jsonb,
  p_pin text,
  p_phone text,
  p_email text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  cfg public.pool_settings;
  clean_name text := btrim(coalesce(p_name, ''));
  v_pin   text := btrim(coalesce(p_pin, ''));
  v_phone text := public._normalize_us_phone(p_phone);
  v_email text := public._normalize_optional_email(p_email);
  filtered_picks jsonb;
  row_player public.players;
begin
  select * into cfg from public.pool_settings where id = 1;
  if not coalesce(cfg.allow_self_entry, true) then
    raise exception 'Self-entry is currently closed by the Commissioner';
  end if;
  if clean_name = '' or length(clean_name) > 40 then
    raise exception 'Player name must be 1 to 40 characters';
  end if;
  if v_pin !~ '^\d{4,6}$' then
    raise exception 'PIN must be 4 to 6 digits';
  end if;
  if exists (select 1 from public.players where lower(name) = lower(clean_name)) then
    raise exception 'That player name is already taken. Use Claim / Edit if this is your bracket.';
  end if;

  -- Strip any picks for games that have already kicked off!
  filtered_picks := public._merge_unlocked_picks('{"bowls":{},"cfp":{}}'::jsonb, coalesce(p_picks, '{"bowls":{},"cfp":{}}'::jsonb));

  insert into public.players (name, tiebreaker, picks, is_claimed, approved, owner_user_id)
  values (
    clean_name,
    p_tiebreaker,
    filtered_picks,
    true,
    not coalesce(cfg.require_approval, false),
    auth.uid()
  )
  returning * into row_player;

  insert into public.player_secrets (player_id, claim_code, pin_hash, phone, email, updated_at)
  values (row_player.id, null, crypt(v_pin, gen_salt('bf')), v_phone, v_email, now());

  return to_jsonb(row_player);
end;
$$;

-- 8. Explicit RPC Execute Grants
grant execute on function public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean, text, text) to authenticated;
grant execute on function public.commissioner_list_player_contacts() to authenticated;
grant execute on function public.claim_player_bracket(text, text, text, text) to anon, authenticated;
grant execute on function public.submit_new_player_bracket(text, integer, jsonb, text, text, text) to anon, authenticated;
