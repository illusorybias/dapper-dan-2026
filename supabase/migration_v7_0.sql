-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 — v7.0 Zero-Data-Loss Migration
-- Enforces Commissioner Self-Edit Integrity Lock at BOTH Postgres RLS + ALL 4 RPCs:
--   A Commissioner CANNOT edit, unlock, delete, or reset their OWN bracket.
--   Only the Co-Commissioner can make an approved change on their bracket!
-- Preserves 100% of existing players, picks, PINs, phones, emails, and settings!
-- Strictly ZERO PII in this file (dynamic match via auth.jwt() email / owner_user_id).
-- =============================================================================

-- 1. Defense-in-depth helper: checks if a player belongs to the signed-in Commissioner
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

-- 2. Direct Table RLS Policies on public.players (Defense in Depth!)
drop policy if exists "players_commissioner_update" on public.players;
create policy "players_commissioner_update"
  on public.players for update
  using (public.is_commissioner() and not public._is_own_commissioner_player(id, name))
  with check (public.is_commissioner() and not public._is_own_commissioner_player(id, name));

drop policy if exists "players_commissioner_delete" on public.players;
create policy "players_commissioner_delete"
  on public.players for delete
  using (public.is_commissioner() and not public._is_own_commissioner_player(id, name));

-- 3. Lock RPC 1: commissioner_upsert_player (+ Commissioner Activity Audit Log!)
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
  v_actor text := lower(coalesce(auth.jwt() ->> 'email', ''));
  is_update boolean := false;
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
           updated_at = now()
     where id = p_id
     returning * into row_player;
  else
    is_update := exists (select 1 from public.players where lower(name) = lower(clean_name));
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

-- 4. Lock RPC 2: commissioner_set_roster_unlock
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

-- 5. Lock RPC 3: commissioner_delete_player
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

-- 6. Lock RPC 4: commissioner_reset_claim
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

grant execute on function public.commissioner_upsert_player(uuid, text, integer, jsonb, boolean, text, text) to authenticated;
grant execute on function public.commissioner_set_roster_unlock(uuid, boolean) to authenticated;
grant execute on function public.commissioner_delete_player(uuid) to authenticated;
grant execute on function public.commissioner_reset_claim(uuid) to authenticated;
