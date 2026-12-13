-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 — v7.1 Zero-Data-Loss Migration
-- Adds User Profile Photo Upload (96x96 JPEG <= 20KB) & Preset Emoji Icons:
--   1. public.players.avatar_url text + public.claim_requests.avatar_url text
--   2. Hardened public._normalize_avatar(p_raw text) — strictly rejects SVG/XSS/oversized payloads!
--   3. NEW RPC public.player_update_own_avatar(p_player_id, p_pin, p_avatar_url)
--      (changes ONLY avatar_url even while submitted picks are locked!)
--   4. Updated submit_new_player_bracket, claim_player_bracket, request_player_claim,
--      commissioner_review_claim_request, and commissioner_upsert_player (keeping v7.0 Fair-Play Lock!)
-- Preserves 100% of existing players, picks, PINs, phones, emails, and settings!
-- Strictly ZERO PII in this file.
-- =============================================================================

alter table public.players
  add column if not exists avatar_url text;

alter table public.claim_requests
  add column if not exists avatar_url text;

-- Hardened avatar validator (zero SVG, zero XSS, max ~20KB compressed raster or safe emoji:<icon>)
create or replace function public._normalize_avatar(p_raw text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v text := btrim(coalesce(p_raw, ''));
begin
  if v = '' then
    return null;
  end if;

  -- Case A: Safe preset emoji icon (e.g. 'emoji:🏈')
  if v like 'emoji:%' then
    if length(v) >= 7 and length(v) <= 24 and v !~ '[<>"''&\\]' then
      return v;
    end if;
    raise exception 'Invalid icon format.';
  end if;

  -- Case B: Safe compressed raster photo data URL (JPEG/WebP/PNG ONLY — NEVER SVG!)
  if length(v) <= 28000 and v ~ '^data:image/(jpeg|webp|png);base64,[A-Za-z0-9+/=]+$' then
    return v;
  end if;

  raise exception 'Invalid avatar format or file too large (max ~20KB compressed image).';
end;
$$;

revoke execute on function public._normalize_avatar(text) from public, anon, authenticated;

-- NEW RPC: Player Update Own Avatar (PIN Verified — works anytime even while picks are locked!)
create or replace function public.player_update_own_avatar(
  p_player_id uuid,
  p_pin text,
  p_avatar_url text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin text := btrim(coalesce(p_pin, ''));
  v_hash text;
  v_avatar text := public._normalize_avatar(p_avatar_url);
  row_player public.players;
begin
  if v_pin !~ '^\d{4,6}$' then
    raise exception 'Invalid PIN format';
  end if;

  select pin_hash into v_hash from public.player_secrets where player_id = p_player_id;
  if v_hash is null or v_hash <> crypt(v_pin, v_hash) then
    raise exception 'Incorrect PIN. Ask a Commissioner if you need a claim reset.';
  end if;

  update public.players
     set avatar_url = v_avatar,
         updated_at = now()
   where id = p_player_id
   returning * into row_player;

  if not found then
    raise exception 'Player not found';
  end if;

  return to_jsonb(row_player);
end;
$$;

-- Updated RPC: submit_new_player_bracket (adds optional p_avatar_url)
drop function if exists public.submit_new_player_bracket(text, integer, jsonb, text, text, text);
create or replace function public.submit_new_player_bracket(
  p_name text,
  p_tiebreaker integer,
  p_picks jsonb,
  p_pin text,
  p_phone text,
  p_email text default null,
  p_avatar_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  cfg public.pool_settings;
  clean_name text := btrim(coalesce(p_name, ''));
  v_pin    text := btrim(coalesce(p_pin, ''));
  v_phone  text := public._normalize_us_phone(p_phone);
  v_email  text := public._normalize_optional_email(p_email);
  v_avatar text := public._normalize_avatar(p_avatar_url);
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

  filtered_picks := public._merge_unlocked_picks('{"bowls":{},"cfp":{}}'::jsonb, coalesce(p_picks, '{"bowls":{},"cfp":{}}'::jsonb));

  insert into public.players (name, tiebreaker, picks, is_claimed, approved, avatar_url, owner_user_id)
  values (
    clean_name,
    p_tiebreaker,
    filtered_picks,
    true,
    not coalesce(cfg.require_approval, false),
    v_avatar,
    auth.uid()
  )
  returning * into row_player;

  insert into public.player_secrets (player_id, claim_code, pin_hash, phone, email, updated_at)
  values (row_player.id, null, crypt(v_pin, gen_salt('bf')), v_phone, v_email, now());

  return to_jsonb(row_player);
end;
$$;

-- Updated RPC: claim_player_bracket (adds optional p_avatar_url)
drop function if exists public.claim_player_bracket(text, text, text, text);
create or replace function public.claim_player_bracket(
  p_claim_code text,
  p_pin text,
  p_phone text,
  p_email text default null,
  p_avatar_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code   text := upper(btrim(coalesce(p_claim_code, '')));
  v_pin    text := btrim(coalesce(p_pin, ''));
  v_phone  text := public._normalize_us_phone(p_phone);
  v_email  text := public._normalize_optional_email(p_email);
  v_avatar text := case when p_avatar_url is null then null else public._normalize_avatar(p_avatar_url) end;
  v_pid    uuid;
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
         avatar_url = coalesce(v_avatar, avatar_url),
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

-- Updated RPC: request_player_claim (adds optional p_avatar_url)
drop function if exists public.request_player_claim(uuid, text, text, text);
create or replace function public.request_player_claim(
  p_player_id uuid,
  p_pin text,
  p_phone text,
  p_email text default null,
  p_avatar_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin    text := btrim(coalesce(p_pin, ''));
  v_phone  text := public._normalize_us_phone(p_phone);
  v_email  text := public._normalize_optional_email(p_email);
  v_avatar text := case when p_avatar_url is null then null else public._normalize_avatar(p_avatar_url) end;
  v_player public.players;
  v_req_id uuid;
begin
  if v_pin !~ '^\d{4,6}$' then
    raise exception 'PIN must be 4 to 6 digits';
  end if;

  select * into v_player from public.players where id = p_player_id;
  if not found then
    raise exception 'Player not found';
  end if;
  if v_player.is_claimed then
    raise exception 'This bracket is already claimed. Use Edit My Picks with your PIN, or ask a Commissioner to reset it.';
  end if;

  delete from public.claim_requests
  where player_id = p_player_id and status = 'pending';

  insert into public.claim_requests (player_id, phone, email, pin_hash, avatar_url, status)
  values (p_player_id, v_phone, v_email, crypt(v_pin, gen_salt('bf')), v_avatar, 'pending')
  returning id into v_req_id;

  insert into public.commissioner_activity_log (action, player_name, actor_email, details)
  values ('claim_requested', v_player.name, null, 'Self-service claim request submitted awaiting Commissioner approval');

  return jsonb_build_object(
    'request_id', v_req_id,
    'player_name', v_player.name,
    'status', 'pending'
  );
end;
$$;

-- Updated RPC: commissioner_review_claim_request (copies approved avatar_url onto players!)
create or replace function public.commissioner_review_claim_request(
  p_request_id uuid,
  p_approve boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor text := lower(coalesce(auth.jwt() ->> 'email', 'commissioner'));
  v_req   public.claim_requests;
  v_pname text;
  v_status text;
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;

  select * into v_req from public.claim_requests where id = p_request_id;
  if not found then
    raise exception 'Claim request not found';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'This claim request has already been reviewed (%).', v_req.status;
  end if;

  select name into v_pname from public.players where id = v_req.player_id;

  if p_approve then
    v_status := 'approved';
    update public.players
       set is_claimed = true,
           avatar_url = coalesce(v_req.avatar_url, avatar_url),
           updated_at = now()
     where id = v_req.player_id;
    insert into public.player_secrets (player_id, claim_code, pin_hash, phone, email, updated_at)
    values (v_req.player_id, null, v_req.pin_hash, v_req.phone, v_req.email, now())
    on conflict (player_id) do update
      set claim_code = null,
          pin_hash = excluded.pin_hash,
          phone = excluded.phone,
          email = coalesce(excluded.email, public.player_secrets.email),
          updated_at = now();
    update public.claim_requests set status = 'approved', reviewed_by = v_actor, reviewed_at = now() where id = p_request_id;
    update public.claim_requests set status = 'denied', reviewed_by = v_actor, reviewed_at = now()
     where player_id = v_req.player_id and id <> p_request_id and status = 'pending';
    insert into public.commissioner_activity_log (action, player_name, actor_email, details)
    values ('claim_approved', coalesce(v_pname, 'Player'), v_actor, 'Bracket claim approved and PIN activated');
  else
    v_status := 'denied';
    update public.claim_requests set status = 'denied', reviewed_by = v_actor, reviewed_at = now() where id = p_request_id;
    insert into public.commissioner_activity_log (action, player_name, actor_email, details)
    values ('claim_denied', coalesce(v_pname, 'Player'), v_actor, 'Bracket claim request denied');
  end if;

  return jsonb_build_object(
    'status', v_status,
    'player_id', v_req.player_id,
    'player_name', coalesce(v_pname, ''),
    'phone', v_req.phone,
    'email', v_req.email,
    'reviewed_by', v_actor
  );
end;
$$;

-- Updated RPC: commissioner_upsert_player (adds optional p_avatar_url, keeps v7.0 Fair-Play Lock!)
drop function if exists public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean, text, text);
create or replace function public.commissioner_upsert_player(
  p_id uuid,
  p_name text,
  p_tiebreaker integer,
  p_picks jsonb,
  p_approved boolean default true,
  p_phone text default null,
  p_email text default null,
  p_avatar_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  clean_name text := btrim(coalesce(p_name, ''));
  clean_picks jsonb := coalesce(p_picks, '{"bowls":{},"cfp":{}}'::jsonb);
  v_actor text := lower(coalesce(auth.jwt() ->> 'email', ''));
  is_update boolean := false;
  v_avatar text := case
    when p_avatar_url is null then null
    when btrim(p_avatar_url) = '' then ''
    else public._normalize_avatar(p_avatar_url)
  end;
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

  if public._is_own_commissioner_player(p_id, clean_name) then
    raise exception 'Integrity Lock: Commissioners cannot edit their own picks or bracket! Ask your Co-Commissioner for any approved change.';
  end if;

  if p_id is not null and exists (select 1 from public.players where id = p_id) then
    is_update := true;
    update public.players
       set name = clean_name,
           tiebreaker = p_tiebreaker,
           picks = clean_picks,
           approved = coalesce(p_approved, true),
           avatar_url = case
             when v_avatar is null then avatar_url
             when v_avatar = '' then null
             else v_avatar
           end,
           updated_at = now()
     where id = p_id
     returning * into row_player;
  else
    is_update := exists (select 1 from public.players where lower(name) = lower(clean_name));
    insert into public.players (name, tiebreaker, picks, is_claimed, approved, avatar_url)
    values (clean_name, p_tiebreaker, clean_picks, false, coalesce(p_approved, true), nullif(v_avatar, ''))
    on conflict (name) do update
      set tiebreaker = excluded.tiebreaker,
          picks = excluded.picks,
          approved = excluded.approved,
          avatar_url = case
            when v_avatar is null then public.players.avatar_url
            when v_avatar = '' then null
            else v_avatar
          end,
          updated_at = now()
    returning * into row_player;
  end if;

  select * into cur_sec from public.player_secrets where player_id = row_player.id;

  if p_phone is null then
    v_phone := cur_sec.phone;
  elsif btrim(p_phone) = '' then
    v_phone := null;
  else
    v_phone := public._normalize_us_phone(p_phone);
  end if;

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

  insert into public.commissioner_activity_log (action, player_name, actor_email, details)
  values (
    case when is_update then 'player_updated_by_comm' else 'player_added_by_comm' end,
    row_player.name,
    v_actor,
    case when is_update then 'Updated player bracket/info' else 'Added player to pool' end
  );

  return to_jsonb(row_player) || jsonb_build_object(
    'claim_code', v_code,
    'phone', v_phone,
    'email', v_email
  );
end;
$$;

grant execute on function public.player_update_own_avatar(uuid, text, text) to anon, authenticated;
grant execute on function public.submit_new_player_bracket(text, integer, jsonb, text, text, text, text) to anon, authenticated;
grant execute on function public.claim_player_bracket(text, text, text, text, text) to anon, authenticated;
grant execute on function public.request_player_claim(uuid, text, text, text, text) to anon, authenticated;
grant execute on function public.commissioner_review_claim_request(uuid, boolean) to authenticated;
grant execute on function public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean, text, text, text) to authenticated;
