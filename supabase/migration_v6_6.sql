-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 — v6.6 Zero-Data-Loss Migration
-- Adds:
--   1. public.players.roster_unlocked boolean default false (strict submitted-pick lock!)
--   2. public._merge_player_picks_with_lock(existing, incoming, allow_change)
--   3. Updated player_update_own_picks (locks submitted picks & tiebreaker unless
--      roster_unlocked = true, allows filling blank upcoming picks, auto-relocks after edit!)
--   4. commissioner_set_roster_unlock(p_player_id, p_unlocked) + activity logging
-- Preserves 100% of existing players, picks, PINs, phones, emails, and settings!
-- Strictly ZERO PII in this file.
-- =============================================================================

alter table public.players
  add column if not exists roster_unlocked boolean not null default false;

-- Internal helper: merge incoming picks enforcing BOTH kickoff lock AND submitted-pick lock!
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
    -- Hard kickoff lock ALWAYS enforced!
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

-- Updated RPC 7: Player Update Own Picks (PIN Verified + Strict Kickoff & Submitted-Pick Lock + Auto-Relock)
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

  -- Tiebreaker lock: locked once set unless Commissioner explicitly unlocked roster (and before Championship kickoff)
  select kickoff_utc into champ_kickoff from public.game_kickoffs where game_id = 'champion';
  if (champ_kickoff is null or now() < champ_kickoff) and (was_unlocked or cur_player.tiebreaker is null) then
    next_tb := p_tiebreaker;
  else
    next_tb := cur_player.tiebreaker;
  end if;

  -- Always auto-relock roster_unlocked = false after saving!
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

-- New Commissioner RPC: Unlock 1 Edit or Re-Lock a player's submitted roster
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

revoke execute on function public._merge_player_picks_with_lock(jsonb, jsonb, boolean) from public, anon, authenticated;
grant execute on function public.player_update_own_picks(uuid, text, integer, jsonb) to anon, authenticated;
grant execute on function public.commissioner_set_roster_unlock(uuid, boolean) to authenticated;
