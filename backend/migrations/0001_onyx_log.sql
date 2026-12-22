-- Onyx online log. Holds how the phone-watch link behaves: never message text, names, numbers or health readings.
-- The tables live in a schema the web API does not expose. The only way in from outside is onyx_ingest().
create schema onyx;
revoke all on schema onyx from public, anon, authenticated;

create table onyx.devices (
  id uuid primary key,
  secret_hash text not null,
  model text, os text, app_version text, watch_model text, watch_version text,
  paired boolean not null default false,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  day date not null default current_date,
  day_count int not null default 0
);
create table onyx.link_sessions (
  device_id uuid not null references onyx.devices on delete cascade,
  id text not null,
  started_at timestamptz not null,
  ended_at timestamptz,
  end_reason text,
  primary key (device_id, id)
);
create table onyx.route_events (
  device_id uuid not null references onyx.devices on delete cascade,
  id text not null,
  at timestamptz not null,
  kind text not null check (kind in ('call','missed','message','alert','audio','alerts','battery')),
  outcome text not null check (outcome ~ '^[a-z0-9_]{1,16}$'),
  primary key (device_id, id)
);
create table onyx.sync_runs (
  device_id uuid not null references onyx.devices on delete cascade,
  id text not null,
  at timestamptz not null,
  duration_ms int not null,
  bytes int not null,
  ok boolean not null,
  primary key (device_id, id)
);
create table onyx.errors (
  device_id uuid not null references onyx.devices on delete cascade,
  id text not null,
  at timestamptz not null,
  code text not null check (code ~ '^[a-z0-9_]{1,40}$'),
  step text not null check (step ~ '^[a-z0-9_]{1,40}$'),
  app_version text,
  primary key (device_id, id)
);
create index on onyx.link_sessions (started_at);
create index on onyx.route_events (at);
create index on onyx.sync_runs (at);
create index on onyx.errors (at);

alter table onyx.devices enable row level security;
alter table onyx.link_sessions enable row level security;
alter table onyx.route_events enable row level security;
alter table onyx.sync_runs enable row level security;
alter table onyx.errors enable row level security;

-- One call per batch. The first call from a new device registers it; later calls must present the same secret.
-- Repeating a batch changes nothing, so the phone can safely send again after a lost connection.
create function public.onyx_ingest(p_device uuid, p_secret text, p_info jsonb, p_records jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare
  h text;
  known text;
  n int;
begin
  if p_device is null or coalesce(length(p_secret), 0) < 32 or length(p_secret) > 200 then raise exception 'bad credentials' using errcode = '28000'; end if;
  if jsonb_typeof(p_records) is distinct from 'array' or jsonb_array_length(p_records) > 500 then raise exception 'bad batch' using errcode = '22023'; end if;
  n := jsonb_array_length(p_records);
  h := encode(sha256(convert_to(p_secret, 'UTF8')), 'hex');

  select secret_hash into known from onyx.devices where id = p_device for update;
  if known is null then
    perform pg_advisory_xact_lock(726001);
    if (select count(*) from onyx.devices) >= 10 then raise exception 'too many devices' using errcode = '53400'; end if;
    insert into onyx.devices (id, secret_hash) values (p_device, h);
  elsif known <> h then
    raise exception 'bad credentials' using errcode = '28000';
  end if;

  update onyx.devices set
    day_count = case when day = current_date then day_count + n else n end,
    day = current_date, last_seen = now(),
    model = left(p_info->>'model', 40), os = left(p_info->>'os', 20), app_version = left(p_info->>'app', 20),
    watch_model = left(p_info->>'watch', 40), watch_version = left(p_info->>'watch_app', 20),
    paired = coalesce((p_info->>'paired')::boolean, false)
  where id = p_device and (case when day = current_date then day_count + n else n end) <= 10000;
  if not found then raise exception 'daily limit reached' using errcode = '53400'; end if;

  insert into onyx.link_sessions (device_id, id, started_at, ended_at, end_reason)
    select p_device, left(r->>'id', 80), (r->>'at')::timestamptz, (r->>'ended')::timestamptz, left(r->>'reason', 40)
    from jsonb_array_elements(p_records) r where r->>'t' = 'session'
    on conflict (device_id, id) do update set ended_at = excluded.ended_at, end_reason = excluded.end_reason
      where onyx.link_sessions.ended_at is null;
  insert into onyx.route_events (device_id, id, at, kind, outcome)
    select p_device, left(r->>'id', 80), (r->>'at')::timestamptz, r->>'kind', r->>'outcome'
    from jsonb_array_elements(p_records) r where r->>'t' = 'route' on conflict do nothing;
  insert into onyx.sync_runs (device_id, id, at, duration_ms, bytes, ok)
    select p_device, left(r->>'id', 80), (r->>'at')::timestamptz, (r->>'ms')::int, (r->>'bytes')::int, (r->>'ok')::boolean
    from jsonb_array_elements(p_records) r where r->>'t' = 'sync' on conflict do nothing;
  insert into onyx.errors (device_id, id, at, code, step, app_version)
    select p_device, left(r->>'id', 80), (r->>'at')::timestamptz, r->>'code', r->>'step', left(p_info->>'app', 20)
    from jsonb_array_elements(p_records) r where r->>'t' = 'error' on conflict do nothing;
  return n;
end $$;
revoke all on function public.onyx_ingest(uuid, text, jsonb, jsonb) from public;
grant execute on function public.onyx_ingest(uuid, text, jsonb, jsonb) to anon;

-- Deletes everything a device sent. Used by the switch in the app that turns the log off.
create function public.onyx_erase(p_device uuid, p_secret text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  delete from onyx.devices where id = p_device and secret_hash = encode(sha256(convert_to(p_secret, 'UTF8')), 'hex');
  return found;
end $$;
revoke all on function public.onyx_erase(uuid, text) from public;
grant execute on function public.onyx_erase(uuid, text) to anon;

create extension if not exists pg_cron;
select cron.schedule('onyx-cleanup', '17 3 * * *', $$
  delete from onyx.link_sessions where started_at < now() - interval '30 days';
  delete from onyx.route_events where at < now() - interval '30 days';
  delete from onyx.sync_runs where at < now() - interval '30 days';
  delete from onyx.errors where at < now() - interval '30 days';
  delete from onyx.devices where last_seen < now() - interval '60 days';
$$);

-- For looking things over: one row per device and day.
create view onyx.daily with (security_invoker = true) as
select d.id as device_id, g.day::date as day,
  (select count(*) from onyx.link_sessions s where s.device_id = d.id and s.started_at::date = g.day) as links,
  (select count(*) from onyx.route_events e where e.device_id = d.id and e.at::date = g.day and e.kind in ('call','missed','message','alert')) as alerts,
  (select count(*) from onyx.route_events e where e.device_id = d.id and e.at::date = g.day and e.outcome in ('blocked','stale','down')) as trouble,
  (select count(*) from onyx.sync_runs r where r.device_id = d.id and r.at::date = g.day and r.ok) as syncs_ok,
  (select count(*) from onyx.sync_runs r where r.device_id = d.id and r.at::date = g.day and not r.ok) as syncs_failed,
  (select count(*) from onyx.errors x where x.device_id = d.id and x.at::date = g.day) as errors
from onyx.devices d cross join generate_series(current_date - 29, current_date, interval '1 day') g(day);
