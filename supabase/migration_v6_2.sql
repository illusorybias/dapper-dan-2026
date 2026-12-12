-- =============================================================================
-- 6th Annual Dapper Dan 2026-2027 — v6.2 Zero-Data-Loss Cloud Migration
-- Adds:
--   1. public.claim_requests (private RLS; self-service claim requests by name)
--   2. public.commissioner_activity_log (private RLS; full audit trail)
--   3. public.commissioner_settings (private RLS; optional ntfy.sh push topic)
--   4. Hardened SECURITY DEFINER RPCs for requesting, listing, and reviewing
--      claim requests + activity log, plus Supabase Realtime publication.
--
-- 100% additive & idempotent — preserves all live players, picks & contacts!
-- =============================================================================

-- 1. Private Table: Claim Requests (ZERO public SELECT; Commissioner-only!)
create table if not exists public.claim_requests (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references public.players(id) on delete cascade,
  phone text not null,
  email text,
  pin_hash text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'denied')),
  reviewed_by text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.claim_requests enable row level security;
drop policy if exists "claim_requests_commissioner_all" on public.claim_requests;
create policy "claim_requests_commissioner_all"
  on public.claim_requests for all
  using (public.is_commissioner())
  with check (public.is_commissioner());

-- 2. Private Table: Commissioner Activity & Approval Log (Commissioner-only!)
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

-- 3. Private Table: Commissioner Settings Singleton (id = 1; optional ntfy.sh topic)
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

-- 4. RPC: Request Player Claim by Name (Self-Service, ZERO PII returned!)
create or replace function public.request_player_claim(
  p_player_id uuid,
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
  v_pin   text := btrim(coalesce(p_pin, ''));
  v_phone text := public._normalize_us_phone(p_phone);
  v_email text := public._normalize_optional_email(p_email);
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

  -- Replace any prior pending request for this same player cleanly
  delete from public.claim_requests
  where player_id = p_player_id and status = 'pending';

  insert into public.claim_requests (player_id, phone, email, pin_hash, status)
  values (p_player_id, v_phone, v_email, crypt(v_pin, gen_salt('bf')), 'pending')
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

-- 5. RPC: Commissioner List Claim Requests (NEVER exposes pin_hash!)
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
    select
      cr.id,
      cr.player_id,
      p.name as player_name,
      cr.phone,
      cr.email,
      cr.status,
      cr.reviewed_by,
      cr.reviewed_at,
      cr.created_at
    from public.claim_requests cr
    join public.players p on p.id = cr.player_id
    order by (cr.status = 'pending') desc, cr.created_at desc
    limit 30;
end;
$$;

-- 6. RPC: Commissioner Review Claim Request (Approve or Deny atomically!)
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

    update public.claim_requests
       set status = 'approved',
           reviewed_by = v_actor,
           reviewed_at = now()
     where id = p_request_id;

    -- Mark any other pending requests for the same player as denied
    update public.claim_requests
       set status = 'denied',
           reviewed_by = v_actor,
           reviewed_at = now()
     where player_id = v_req.player_id
       and id <> p_request_id
       and status = 'pending';

    insert into public.commissioner_activity_log (action, player_name, actor_email, details)
    values ('claim_approved', coalesce(v_pname, 'Player'), v_actor, 'Bracket claim approved and PIN activated');
  else
    v_status := 'denied';

    update public.claim_requests
       set status = 'denied',
           reviewed_by = v_actor,
           reviewed_at = now()
     where id = p_request_id;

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

-- 7. RPC: Commissioner List Activity Log (Last 25 events)
create or replace function public.commissioner_list_activity_log()
returns table(
  id uuid,
  action text,
  player_name text,
  actor_email text,
  details text,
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
    select
      al.id,
      al.action,
      al.player_name,
      al.actor_email,
      al.details,
      al.created_at
    from public.commissioner_activity_log al
    order by al.created_at desc
    limit 25;
end;
$$;

-- 8. Explicit Execute Grants
grant execute on function public.request_player_claim(uuid, text, text, text) to anon, authenticated;
grant execute on function public.commissioner_list_claim_requests() to authenticated;
grant execute on function public.commissioner_review_claim_request(uuid, boolean) to authenticated;
grant execute on function public.commissioner_list_activity_log() to authenticated;

-- 9. Enable Supabase Realtime on claim_requests & commissioner_activity_log (Idempotent)
do $$
begin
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
