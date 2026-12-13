-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 Bowl Pick'em & 12-Team CFP Bracket
-- Production Supabase Cloud Schema (v6) — ZERO PII in Public Repo!
--
-- HOW TO DEPLOY (Run once inside your PRIVATE Supabase SQL Editor):
--   1. Paste this entire file into Supabase Dashboard -> SQL Editor -> New Query.
--   2. Scroll to the bottom ("COMMISSIONER SEED") and replace the two
--      YOUR_COMMISSIONER_EMAIL_* placeholders with the real lowercase emails
--      of your two Commissioners (never commit real emails to GitHub!).
--   3. Click Run. Safe to re-run (100% idempotent).
-- =============================================================================

create extension if not exists pgcrypto;

-- -----------------------------------------------------------------------------
-- 1. OFFICIAL 48-GAME KICKOFF SCHEDULE (UTC) — SERVER-SIDE LOCK ENFORCEMENT
--    (All Eastern Standard Time EST kickoffs = UTC-5)
-- -----------------------------------------------------------------------------
create table if not exists public.game_kickoffs (
  game_id text primary key,
  kickoff_utc timestamptz not null
);

insert into public.game_kickoffs (game_id, kickoff_utc) values
  -- 37 Non-CFP Bowl Games
  ('b1',  '2026-12-12T17:00:00Z'), -- Cricket Celebration (Dec 12, 12:00 PM ET)
  ('b2',  '2026-12-15T22:30:00Z'), -- IS4S Salute to Veterans (Dec 15, 5:30 PM ET)
  ('b3',  '2026-12-16T02:00:00Z'), -- Frisco Football Classic (Dec 15, 9:00 PM ET)
  ('b4',  '2026-12-17T00:30:00Z'), -- TransPerfect San Juan (Dec 16, 7:30 PM ET)
  ('b5',  '2026-12-18T16:00:00Z'), -- CURE Auto Insurance Boca Raton (Dec 18, 11:00 AM ET)
  ('b6',  '2026-12-18T19:30:00Z'), -- Union Home Mortgage Gasparilla (Dec 18, 2:30 PM ET)
  ('b7',  '2026-12-21T16:00:00Z'), -- Myrtle Beach (Dec 21, 11:00 AM ET)
  ('b8',  '2026-12-21T19:30:00Z'), -- Famous Idaho Potato (Dec 21, 2:30 PM ET)
  ('b9',  '2026-12-22T18:30:00Z'), -- Sanders Grossman Law Puerto Rico (Dec 22, 1:30 PM ET)
  ('b10', '2026-12-22T22:00:00Z'), -- StaffDNA Cure (Dec 22, 5:00 PM ET)
  ('b11', '2026-12-23T01:30:00Z'), -- Radiance Tech Independence (Dec 22, 8:30 PM ET)
  ('b12', '2026-12-23T19:00:00Z'), -- AWM New Orleans (Dec 23, 2:00 PM ET)
  ('b13', '2026-12-23T22:30:00Z'), -- Lockheed Martin Armed Forces (Dec 23, 5:30 PM ET)
  ('b14', '2026-12-24T00:30:00Z'), -- SDCCU Poinsettia (Dec 23, 7:30 PM ET)
  ('b15', '2026-12-24T02:00:00Z'), -- Frisco Bowl (Dec 23, 9:00 PM ET)
  ('b16', '2026-12-24T19:30:00Z'), -- Isleta New Mexico (Dec 24, 2:30 PM ET)
  ('b17', '2026-12-25T00:00:00Z'), -- Sheraton Hawai'i (Dec 24, 7:00 PM ET)
  ('b18', '2026-12-26T17:00:00Z'), -- Bad Boy Mowers Pinstripe (Dec 26, 12:00 PM ET)
  ('b19', '2026-12-26T19:00:00Z'), -- Wasabi Fenway (Dec 26, 2:00 PM ET)
  ('b20', '2026-12-26T20:30:00Z'), -- Duke's Mayo (Dec 26, 3:30 PM ET)
  ('b21', '2026-12-26T22:30:00Z'), -- 68 Ventures (Dec 26, 5:30 PM ET)
  ('b22', '2026-12-27T00:30:00Z'), -- Cactus Bowl (Dec 26, 7:30 PM ET)
  ('b23', '2026-12-28T19:00:00Z'), -- Freedom Mortgage Military (Dec 28, 2:00 PM ET)
  ('b24', '2026-12-28T22:00:00Z'), -- The Onion Holiday (Dec 28, 5:00 PM ET)
  ('b25', '2026-12-29T19:00:00Z'), -- JLab Birmingham (Dec 29, 2:00 PM ET)
  ('b26', '2026-12-29T22:30:00Z'), -- Pop-Tarts (Dec 29, 5:30 PM ET)
  ('b27', '2026-12-30T02:00:00Z'), -- Valero Alamo (Dec 29, 9:00 PM ET)
  ('b28', '2026-12-30T16:30:00Z'), -- TaxSlayer Gator (Dec 30, 11:30 AM ET)
  ('b29', '2026-12-30T20:00:00Z'), -- Liberty Mutual Music City (Dec 30, 3:00 PM ET)
  ('b30', '2026-12-31T17:00:00Z'), -- ReliaQuest (Dec 31, 12:00 PM ET)
  ('b31', '2026-12-31T19:00:00Z'), -- Old El Paso Sun (Dec 31, 2:00 PM ET)
  ('b32', '2026-12-31T20:45:00Z'), -- Las Vegas (Dec 31, 3:45 PM ET)
  ('b33', '2027-01-01T00:30:00Z'), -- Kinder's Texas (Dec 31, 7:30 PM ET)
  ('b34', '2027-01-02T17:00:00Z'), -- Citrus (Jan 2, 12:00 PM ET)
  ('b35', '2027-01-02T20:30:00Z'), -- First Responder (Jan 2, 3:30 PM ET)
  ('b36', '2027-01-02T21:30:00Z'), -- Arizona (Jan 2, 4:30 PM ET)
  ('b37', '2027-01-03T00:30:00Z'), -- Liberty Bowl (Jan 2, 7:30 PM ET)
  -- 11 CFP Playoff Games
  ('r1_1',     '2026-12-19T20:30:00Z'), -- At Texas (Dec 19, 3:30 PM ET)
  ('r1_2',     '2026-12-19T01:00:00Z'), -- At BYU (Dec 18, 8:00 PM ET)
  ('r1_3',     '2026-12-19T17:00:00Z'), -- At Tennessee (Dec 19, 12:00 PM ET)
  ('r1_4',     '2026-12-20T00:30:00Z'), -- At Miami (Dec 19, 7:30 PM ET)
  ('qf_1',     '2027-01-02T01:00:00Z'), -- Rose Bowl (Jan 1, 8:00 PM ET)
  ('qf_2',     '2027-01-01T21:00:00Z'), -- Peach Bowl (Jan 1, 4:00 PM ET)
  ('qf_3',     '2027-01-01T17:00:00Z'), -- Cotton Bowl (Jan 1, 12:00 PM ET)
  ('qf_4',     '2026-12-31T00:30:00Z'), -- Fiesta Bowl (Dec 30, 7:30 PM ET)
  ('sf_1',     '2027-01-15T00:30:00Z'), -- Orange Bowl (Jan 14, 7:30 PM ET)
  ('sf_2',     '2027-01-16T00:30:00Z'), -- Sugar Bowl (Jan 15, 7:30 PM ET)
  ('champion', '2027-01-26T00:30:00Z')  -- National Championship (Jan 25, 7:30 PM ET)
on conflict (game_id) do update set kickoff_utc = excluded.kickoff_utc;

alter table public.game_kickoffs enable row level security;
drop policy if exists "game_kickoffs_public_read" on public.game_kickoffs;
create policy "game_kickoffs_public_read"
  on public.game_kickoffs for select using (true);

-- -----------------------------------------------------------------------------
-- 2. COMMISSIONERS TABLE & AUTH HELPER (ZERO PUBLIC ACCESS)
-- -----------------------------------------------------------------------------
create table if not exists public.commissioners (
  email text primary key
);

create or replace function public.is_commissioner()
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select exists (
    select 1
    from public.commissioners
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

alter table public.commissioners enable row level security;
drop policy if exists "commissioners_self_only" on public.commissioners;
create policy "commissioners_self_only"
  on public.commissioners for select
  using (public.is_commissioner());

-- -----------------------------------------------------------------------------
-- 3. POOL SETTINGS SINGLETON (id = 1)
-- -----------------------------------------------------------------------------
create table if not exists public.pool_settings (
  id integer primary key check (id = 1),
  scoring_mode text not null default 'standard' check (scoring_mode in ('standard', 'cfp_escalating', 'custom')),
  scoring_weights jsonb not null default '{"bowl":1,"r1":1,"qf":1,"sf":1,"champ":1}'::jsonb,
  overrides jsonb not null default '{}'::jsonb,
  allow_self_entry boolean not null default true,
  require_approval boolean not null default false,
  updated_at timestamptz not null default now()
);

insert into public.pool_settings (id) values (1) on conflict (id) do nothing;

alter table public.pool_settings enable row level security;
drop policy if exists "pool_settings_public_read" on public.pool_settings;
create policy "pool_settings_public_read"
  on public.pool_settings for select using (true);

drop policy if exists "pool_settings_commissioner_insert" on public.pool_settings;
create policy "pool_settings_commissioner_insert"
  on public.pool_settings for insert
  with check (public.is_commissioner());

drop policy if exists "pool_settings_commissioner_update" on public.pool_settings;
create policy "pool_settings_commissioner_update"
  on public.pool_settings for update
  using (public.is_commissioner())
  with check (public.is_commissioner());

-- -----------------------------------------------------------------------------
-- 4. PLAYERS TABLE (PUBLIC READ-ONLY FOR APPROVED ENTRIES — ZERO PII)
-- -----------------------------------------------------------------------------
create table if not exists public.players (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  tiebreaker integer,
  picks jsonb not null default '{"bowls":{},"cfp":{}}'::jsonb,
  is_claimed boolean not null default false,
  approved boolean not null default true,
  roster_unlocked boolean not null default false,
  avatar_url text,
  owner_user_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.players add column if not exists roster_unlocked boolean not null default false;
alter table public.players add column if not exists avatar_url text;

alter table public.players enable row level security;

drop policy if exists "players_public_read_approved" on public.players;
create policy "players_public_read_approved"
  on public.players for select
  using (approved = true or public.is_commissioner());

drop policy if exists "players_commissioner_insert" on public.players;
create policy "players_commissioner_insert"
  on public.players for insert
  with check (public.is_commissioner());

-- Defense-in-depth helper (v7.0): checks if a player belongs to the signed-in Commissioner
create or replace function public._is_own_commissioner_player(
  p_player_id uuid,
  p_name text default null
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_email text := lower(btrim(coalesce(auth.jwt() ->> 'email', '')));
  v_uid   uuid := auth.uid();
  v_clean text := lower(btrim(coalesce(p_name, '')));
begin
  if v_email = '' and v_uid is null then
    return false;
  end if;

  return exists (
    select 1
    from public.players p
    left join public.player_secrets ps on ps.player_id = p.id
    where (
      (p_player_id is not null and p.id = p_player_id)
      or (v_clean <> '' and lower(p.name) = v_clean)
    )
    and (
      (v_email <> '' and lower(btrim(coalesce(ps.email, ''))) = v_email)
      or (v_uid is not null and p.owner_user_id = v_uid)
    )
  );
end;
$$;

revoke execute on function public._is_own_commissioner_player(uuid, text) from public, anon;
grant execute on function public._is_own_commissioner_player(uuid, text) to authenticated;

drop policy if exists "players_commissioner_update" on public.players;
create policy "players_commissioner_update"
  on public.players for update
  using (public.is_commissioner() and not public._is_own_commissioner_player(id, name))
  with check (public.is_commissioner() and not public._is_own_commissioner_player(id, name));

drop policy if exists "players_commissioner_delete" on public.players;
create policy "players_commissioner_delete"
  on public.players for delete
  using (public.is_commissioner() and not public._is_own_commissioner_player(id, name));

-- -----------------------------------------------------------------------------
-- 5. PLAYER SECRETS (STRICTLY PRIVATE — ZERO PUBLIC / ANON ACCESS)
-- -----------------------------------------------------------------------------
create table if not exists public.player_secrets (
  player_id uuid primary key references public.players(id) on delete cascade,
  claim_code text unique,
  pin_hash text,
  phone text,
  email text,
  updated_at timestamptz not null default now()
);
alter table public.player_secrets add column if not exists phone text;
alter table public.player_secrets add column if not exists email text;

alter table public.player_secrets enable row level security;
-- No direct public SELECT/INSERT/UPDATE/DELETE policies.
-- Even Commissioners access claim_code strictly through RPCs so pin_hash is NEVER exposed!

-- -----------------------------------------------------------------------------
-- 6. INTERNAL HELPERS (CLAIM CODE GENERATOR + KICKOFF LOCK MERGER)
-- -----------------------------------------------------------------------------
create or replace function public._generate_claim_code()
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  code text;
  i integer;
  b bytea;
begin
  loop
    code := '';
    b := gen_random_bytes(8);
    for i in 0..7 loop
      code := code || substr(alphabet, (get_byte(b, i) % length(alphabet)) + 1, 1);
    end loop;
    exit when not exists (select 1 from public.player_secrets where claim_code = code);
  end loop;
  return code;
end;
$$;

create or replace function public._merge_unlocked_picks(p_existing jsonb, p_incoming jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  ex_bowls jsonb := coalesce(p_existing -> 'bowls', '{}'::jsonb);
  ex_cfp   jsonb := coalesce(p_existing -> 'cfp',   '{}'::jsonb);
  in_bowls jsonb := coalesce(p_incoming -> 'bowls', '{}'::jsonb);
  in_cfp   jsonb := coalesce(p_incoming -> 'cfp',   '{}'::jsonb);
  out_bowls jsonb := ex_bowls;
  out_cfp   jsonb := ex_cfp;
  gk record;
begin
  for gk in select game_id, kickoff_utc from public.game_kickoffs loop
    if now() < gk.kickoff_utc then
      if left(gk.game_id, 1) = 'b' then
        if in_bowls ? gk.game_id then
          out_bowls := jsonb_set(out_bowls, array[gk.game_id], in_bowls -> gk.game_id, true);
        end if;
      else
        if in_cfp ? gk.game_id then
          out_cfp := jsonb_set(out_cfp, array[gk.game_id], in_cfp -> gk.game_id, true);
        end if;
      end if;
    end if;
  end loop;

  return jsonb_build_object('bowls', out_bowls, 'cfp', out_cfp);
end;
$$;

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

-- -----------------------------------------------------------------------------
-- 7. HARDENED SERVER-SIDE RPC FUNCTIONS (SECURITY DEFINER)
-- -----------------------------------------------------------------------------
drop function if exists public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean);
drop function if exists public.submit_new_player_bracket(text, integer, jsonb, text);
drop function if exists public.claim_player_bracket(text, text);

-- Hardened avatar validator (v7.1): zero SVG/XSS, max ~20KB compressed raster or safe emoji:<icon>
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
  if v like 'emoji:%' then
    if length(v) >= 7 and length(v) <= 24 and v !~ '[<>"''&\\]' then
      return v;
    end if;
    raise exception 'Invalid icon format.';
  end if;
  if length(v) <= 28000 and v ~ '^data:image/(jpeg|webp|png);base64,[A-Za-z0-9+/=]+$' then
    return v;
  end if;
  raise exception 'Invalid avatar format or file too large (max ~20KB compressed image).';
end;
$$;

-- RPC 1: Commissioner Upsert Player (creates/updates player + private phone/email/avatar + claim_code; v7.0 Fair-Play Lock!)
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

-- RPC 2: Commissioner Delete Player
create or replace function public.commissioner_delete_player(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  if public._is_own_commissioner_player(p_id, null) then
    raise exception 'Integrity Lock: Commissioners cannot delete their own bracket!';
  end if;
  delete from public.players where id = p_id;
  return found;
end;
$$;

-- RPC 3: Commissioner Reset Claim (clears PIN & rotates fresh 1-time Claim Code)
create or replace function public.commissioner_reset_claim(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_code text;
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  if public._is_own_commissioner_player(p_id, null) then
    raise exception 'Integrity Lock: Commissioners cannot reset their own claim! Ask your Co-Commissioner.';
  end if;
  if not exists (select 1 from public.players where id = p_id) then
    raise exception 'Player not found';
  end if;

  v_code := public._generate_claim_code();
  update public.players
     set is_claimed = false,
         owner_user_id = null,
         updated_at = now()
   where id = p_id;

  insert into public.player_secrets (player_id, claim_code, pin_hash, updated_at)
  values (p_id, v_code, null, now())
  on conflict (player_id) do update
    set claim_code = excluded.claim_code,
        pin_hash = null,
        updated_at = now();

  return jsonb_build_object('player_id', p_id, 'claim_code', v_code);
end;
$$;

-- RPC 4: Commissioner List Claim Codes (never exposes pin_hash!)
create or replace function public.commissioner_list_claim_codes()
returns table(player_id uuid, claim_code text)
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  return query
    select ps.player_id, ps.claim_code
    from public.player_secrets ps;
end;
$$;

-- RPC 4B: Commissioner List Player Contacts (claim_code + phone + email; NEVER pin_hash!)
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

-- RPC 5: Claim Pre-Entered Bracket (One-Time Claim Code + PIN + Required Cell Phone + Optional Email/Avatar)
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

-- RPC 6: Self-Entry New Player Bracket (Server-Enforced Kickoff Lock + PIN + Required Cell Phone + Optional Email/Avatar)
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

  -- Strip any picks for games that have already kicked off!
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

-- Internal helper (v6.6): merge incoming picks enforcing BOTH kickoff lock AND submitted-pick lock!
create or replace function public._merge_player_picks_with_lock(
  p_existing jsonb,
  p_incoming jsonb,
  p_allow_change boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  ex_bowls jsonb := coalesce(p_existing -> 'bowls', '{}'::jsonb);
  ex_cfp   jsonb := coalesce(p_existing -> 'cfp',   '{}'::jsonb);
  in_bowls jsonb := coalesce(p_incoming -> 'bowls', '{}'::jsonb);
  in_cfp   jsonb := coalesce(p_incoming -> 'cfp',   '{}'::jsonb);
  res_bowls jsonb := ex_bowls;
  res_cfp   jsonb := ex_cfp;
  gk record;
  ex_val text;
  in_val text;
begin
  for gk in select game_id, kickoff_utc from public.game_kickoffs loop
    if now() < gk.kickoff_utc then
      if gk.game_id ~ '^b[0-9]+$' then
        ex_val := btrim(coalesce(ex_bowls ->> gk.game_id, ''));
        if coalesce(p_allow_change, false) or ex_val = '' then
          if in_bowls ? gk.game_id then
            in_val := btrim(coalesce(in_bowls ->> gk.game_id, ''));
            if in_val in ('1', '2') then
              res_bowls := jsonb_set(res_bowls, array[gk.game_id], in_bowls -> gk.game_id, true);
            elsif coalesce(p_allow_change, false) and in_val = '' then
              res_bowls := res_bowls - gk.game_id;
            end if;
          elsif coalesce(p_allow_change, false) then
            res_bowls := res_bowls - gk.game_id;
          end if;
        end if;
      else
        ex_val := btrim(coalesce(ex_cfp ->> gk.game_id, ''));
        if coalesce(p_allow_change, false) or ex_val = '' then
          if in_cfp ? gk.game_id then
            in_val := btrim(coalesce(in_cfp ->> gk.game_id, ''));
            if in_val <> '' then
              res_cfp := jsonb_set(res_cfp, array[gk.game_id], in_cfp -> gk.game_id, true);
            elsif coalesce(p_allow_change, false) then
              res_cfp := res_cfp - gk.game_id;
            end if;
          elsif coalesce(p_allow_change, false) then
            res_cfp := res_cfp - gk.game_id;
          end if;
        end if;
      end if;
    end if;
  end loop;
  return jsonb_build_object('bowls', res_bowls, 'cfp', res_cfp);
end;
$$;

-- RPC 7: Player Update Own Picks (PIN Verified + Strict Server-Side Kickoff & Submitted-Pick Lock + Auto-Relock)
create or replace function public.player_update_own_picks(
  p_player_id uuid,
  p_pin text,
  p_tiebreaker integer,
  p_picks jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_pin text := btrim(coalesce(p_pin, ''));
  v_hash text;
  cur_player public.players;
  was_unlocked boolean := false;
  merged_picks jsonb;
  champ_kickoff timestamptz;
  next_tb integer;
  row_player public.players;
begin
  if v_pin !~ '^\d{4,6}$' then
    raise exception 'Invalid PIN format';
  end if;

  select pin_hash into v_hash from public.player_secrets where player_id = p_player_id;
  if v_hash is null or v_hash <> crypt(v_pin, v_hash) then
    raise exception 'Incorrect PIN. Ask a Commissioner if you need a claim reset.';
  end if;

  select * into cur_player from public.players where id = p_player_id;
  if not found then
    raise exception 'Player not found';
  end if;

  was_unlocked := coalesce(cur_player.roster_unlocked, false);

  merged_picks := public._merge_player_picks_with_lock(
    cur_player.picks,
    coalesce(p_picks, '{}'::jsonb),
    was_unlocked
  );

  select kickoff_utc into champ_kickoff from public.game_kickoffs where game_id = 'champion';
  if (champ_kickoff is null or now() < champ_kickoff) and (was_unlocked or cur_player.tiebreaker is null) then
    next_tb := p_tiebreaker;
  else
    next_tb := cur_player.tiebreaker;
  end if;

  update public.players
     set picks = merged_picks,
         tiebreaker = next_tb,
         roster_unlocked = false,
         updated_at = now()
   where id = p_player_id
   returning * into row_player;

  if was_unlocked then
    insert into public.commissioner_activity_log (action, player_name, actor_email, details)
    values (
      'roster_edited_and_relocked',
      row_player.name,
      null,
      'Completed Commissioner-approved edit; roster automatically re-locked'
    );
  end if;

  return to_jsonb(row_player);
end;
$$;

-- Commissioner RPC (v6.6): Unlock 1 Edit or Re-Lock a player's submitted roster
create or replace function public.commissioner_set_roster_unlock(
  p_player_id uuid,
  p_unlocked boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_unlock boolean := coalesce(p_unlocked, false);
  row_player public.players;
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;

  if public._is_own_commissioner_player(p_player_id, null) then
    raise exception 'Integrity Lock: Commissioners cannot unlock their own roster! Ask your Co-Commissioner.';
  end if;

  update public.players
     set roster_unlocked = v_unlock,
         updated_at = now()
   where id = p_player_id
   returning * into row_player;

  if not found then
    raise exception 'Player not found';
  end if;

  insert into public.commissioner_activity_log (action, player_name, actor_email, details)
  values (
    case when v_unlock then 'roster_unlocked' else 'roster_locked' end,
    row_player.name,
    v_actor,
    case when v_unlock then 'Unlocked roster for 1 approved edit (auto-relocks on save)' else 'Re-locked submitted roster' end
  );

  return to_jsonb(row_player);
end;
$$;

-- RPC 7B (v7.1): Player Update Own Avatar (PIN Verified — works anytime even while picks are locked!)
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

-- Explicit RPC Execute Grants & Internal Helper Hardening
revoke execute on function public._generate_claim_code() from public, anon, authenticated;
revoke execute on function public._merge_unlocked_picks(jsonb, jsonb) from public, anon, authenticated;
revoke execute on function public._merge_player_picks_with_lock(jsonb, jsonb, boolean) from public, anon, authenticated;
revoke execute on function public._normalize_us_phone(text) from public, anon, authenticated;
revoke execute on function public._normalize_optional_email(text) from public, anon, authenticated;
revoke execute on function public._normalize_avatar(text) from public, anon, authenticated;
grant execute on function public.is_commissioner() to anon, authenticated;
grant execute on function public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean, text, text, text) to authenticated;
grant execute on function public.commissioner_delete_player(uuid) to authenticated;
grant execute on function public.commissioner_reset_claim(uuid) to authenticated;
grant execute on function public.commissioner_list_claim_codes() to authenticated;
grant execute on function public.commissioner_list_player_contacts() to authenticated;
grant execute on function public.commissioner_set_roster_unlock(uuid, boolean) to authenticated;
grant execute on function public.claim_player_bracket(text, text, text, text, text) to anon, authenticated;
grant execute on function public.submit_new_player_bracket(text, integer, jsonb, text, text, text, text) to anon, authenticated;
grant execute on function public.player_update_own_picks(uuid, text, integer, jsonb) to anon, authenticated;
grant execute on function public.player_update_own_avatar(uuid, text, text) to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 7B. CLAIM REQUESTS, COMMISSIONER ACTIVITY LOG & NTFY SETTINGS (v6.2)
-- -----------------------------------------------------------------------------
create table if not exists public.claim_requests (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.players(id) on delete cascade,
  phone text not null,
  email text,
  pin_hash text not null,
  avatar_url text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'denied')),
  reviewed_by text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.claim_requests add column if not exists avatar_url text;

alter table public.claim_requests enable row level security;
drop policy if exists "claim_requests_commissioner_all" on public.claim_requests;
create policy "claim_requests_commissioner_all"
  on public.claim_requests for all
  using (public.is_commissioner())
  with check (public.is_commissioner());

create table if not exists public.commissioner_activity_log (
  id uuid primary key default gen_random_uuid(),
  action text not null,
  player_name text not null,
  actor_email text,
  details text,
  created_at timestamptz not null default now()
);

alter table public.commissioner_activity_log enable row level security;
drop policy if exists "comm_activity_commissioner_all" on public.commissioner_activity_log;
create policy "comm_activity_commissioner_all"
  on public.commissioner_activity_log for all
  using (public.is_commissioner())
  with check (public.is_commissioner());

create table if not exists public.commissioner_settings (
  id integer primary key check (id = 1),
  ntfy_topic text,
  updated_at timestamptz not null default now()
);

insert into public.commissioner_settings (id) values (1) on conflict (id) do nothing;

alter table public.commissioner_settings enable row level security;
drop policy if exists "comm_settings_commissioner_all" on public.commissioner_settings;
create policy "comm_settings_commissioner_all"
  on public.commissioner_settings for all
  using (public.is_commissioner())
  with check (public.is_commissioner());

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

create or replace function public.commissioner_list_claim_requests()
returns table(
  id uuid,
  player_id uuid,
  player_name text,
  phone text,
  email text,
  status text,
  reviewed_by text,
  reviewed_at timestamptz,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  return query
    select cr.id, cr.player_id, p.name as player_name, cr.phone, cr.email, cr.status, cr.reviewed_by, cr.reviewed_at, cr.created_at
    from public.claim_requests cr
    join public.players p on p.id = cr.player_id
    order by (cr.status = 'pending') desc, cr.created_at desc
    limit 30;
end;
$$;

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

create or replace function public.commissioner_list_activity_log()
returns table(id uuid, action text, player_name text, actor_email text, details text, created_at timestamptz)
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.is_commissioner() then
    raise exception 'Unauthorized: Commissioner access required';
  end if;
  return query
    select al.id, al.action, al.player_name, al.actor_email, al.details, al.created_at
    from public.commissioner_activity_log al
    order by al.created_at desc
    limit 25;
end;
$$;

grant execute on function public.request_player_claim(uuid, text, text, text, text) to anon, authenticated;
grant execute on function public.commissioner_list_claim_requests() to authenticated;
grant execute on function public.commissioner_review_claim_request(uuid, boolean) to authenticated;
grant execute on function public.commissioner_list_activity_log() to authenticated;

-- -----------------------------------------------------------------------------
-- 8. ENABLE SUPABASE REALTIME (IDEMPOTENT)
-- -----------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'players'
  ) then
    alter publication supabase_realtime add table public.players;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'pool_settings'
  ) then
    alter publication supabase_realtime add table public.pool_settings;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'claim_requests'
  ) then
    alter publication supabase_realtime add table public.claim_requests;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'commissioner_activity_log'
  ) then
    alter publication supabase_realtime add table public.commissioner_activity_log;
  end if;
end $$;

-- -----------------------------------------------------------------------------
-- 9. COMMISSIONER SEED (REPLACE PLACEHOLDERS INSIDE PRIVATE SUPABASE SQL EDITOR!)
--    NEVER COMMIT REAL EMAIL ADDRESSES TO PUBLIC GITHUB!
-- -----------------------------------------------------------------------------
-- Uncomment and replace with your two Commissioners' lowercase emails in Supabase SQL Editor:
-- insert into public.commissioners (email) values
--   ('YOUR_COMMISSIONER_EMAIL_1'),
--   ('YOUR_COMMISSIONER_EMAIL_2')
-- on conflict (email) do nothing;
