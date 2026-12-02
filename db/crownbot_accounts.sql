-- CrownBot accounts database (Supabase / Postgres). Paste the whole file into the SQL Editor and press Run.
-- It can be run again safely: tables are kept, functions are replaced.
--
-- One row per dashboard account. `data` holds the same account object the dashboard always kept
-- (email, sub_until, tier, server, pay, ...), so nothing is renamed. Nobody reads the tables directly:
-- the browser only calls the kb_* functions below, and each one decides what the caller may see.
--   a customer  -> sees and changes his own row only (never his role or subscription)
--   owner/admin -> sees every row and may change them

create table if not exists public.kb_accounts (
  u_norm     text primary key,                 -- lower-case username
  role       text not null default 'user',     -- owner | admin | user (+ staff roles later)
  email_norm text,
  salt       text not null,
  hash       text not null,                    -- PBKDF2 made in the browser; the password itself never arrives here
  data       jsonb not null default '{}'::jsonb,
  fails      int not null default 0,
  fail_at    timestamptz,
  created    timestamptz not null default now(),
  updated    timestamptz not null default now()
);
create index if not exists kb_accounts_email on public.kb_accounts (email_norm);

create table if not exists public.kb_sessions (
  tok_hash text primary key,
  u_norm   text not null references public.kb_accounts (u_norm) on delete cascade,
  exp      timestamptz not null
);

alter table public.kb_accounts enable row level security;   -- no policy = no direct access for the browser
alter table public.kb_sessions enable row level security;
revoke all on public.kb_accounts, public.kb_sessions from anon, authenticated;

-- ---------- helpers (not callable from the browser) ----------
create or replace function public._kb_norm(t text) returns text language sql immutable as
$$ select lower(btrim(coalesce(t, ''))) $$;

create or replace function public._kb_sha(t text) returns text language sql immutable as
$$ select encode(sha256(convert_to(coalesce(t, ''), 'UTF8')), 'hex') $$;

create or replace function public._kb_staff(r text) returns boolean language sql immutable as
$$ select r in ('owner', 'admin') $$;

-- the account as the dashboard knows it
create or replace function public._kb_obj(a public.kb_accounts, secret boolean) returns jsonb language sql stable as
$$ select (a.data - 'salt' - 'hash') || jsonb_build_object('role', a.role)
          || case when secret then jsonb_build_object('salt', a.salt, 'hash', a.hash) else '{}'::jsonb end $$;

create or replace function public._kb_auth(p_tok text) returns public.kb_accounts
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  if p_tok is null or length(p_tok) < 32 then return null; end if;
  select acc.* into a from kb_sessions s join kb_accounts acc on acc.u_norm = s.u_norm
   where s.tok_hash = _kb_sha(p_tok) and s.exp > now();
  if a.u_norm is null or coalesce((a.data ->> 'disabled')::boolean, false) then return null; end if;
  return a;
end $$;

-- everything this account may see: {users:[...], admin:{...}}
create or replace function public._kb_view(a public.kb_accounts) returns jsonb
language plpgsql security definer set search_path = public as $$
declare users jsonb; adm public.kb_accounts; out jsonb;
begin
  if _kb_staff(a.role) then
    select coalesce(jsonb_agg(_kb_obj(x, x.u_norm = a.u_norm) order by x.created), '[]'::jsonb) into users
      from kb_accounts x where x.u_norm <> 'admin';
  else
    users := jsonb_build_array(_kb_obj(a, true));
  end if;
  out := jsonb_build_object('users', users);
  if _kb_staff(a.role) then
    select * into adm from kb_accounts where u_norm = 'admin';
    if adm.u_norm is not null then
      out := out || jsonb_build_object('admin', (adm.data - 'salt' - 'hash' - 'u' - 'role')
             || case when a.u_norm = 'admin' then jsonb_build_object('salt', adm.salt, 'hash', adm.hash)
                     else jsonb_build_object('hash', 'set') end);
    end if;
  end if;
  return out;
end $$;

create or replace function public._kb_new_session(p_u text) returns text
language plpgsql security definer set search_path = public as $$
declare tok text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  delete from kb_sessions where exp < now();
  insert into kb_sessions (tok_hash, u_norm, exp) values (_kb_sha(tok), p_u, now() + interval '5 days');
  return tok;
end $$;

-- ---------- functions the dashboard calls ----------
-- the salt of a username (needed to hash the password before sending it)
create or replace function public.kb_salt(p_u text) returns text
language sql security definer set search_path = public stable as
$$ select salt from kb_accounts where u_norm = _kb_norm(p_u) $$;

create or replace function public.kb_login(p_u text, p_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  select * into a from kb_accounts where u_norm = _kb_norm(p_u);
  if a.u_norm is null then return null; end if;
  if a.fails >= 10 and a.fail_at > now() - interval '5 minutes' then
    return jsonb_build_object('error', 'locked');
  end if;
  if a.hash <> coalesce(p_hash, '') or coalesce((a.data ->> 'disabled')::boolean, false) then
    update kb_accounts set fails = case when fail_at > now() - interval '5 minutes' then fails + 1 else 1 end, fail_at = now()
     where u_norm = a.u_norm;
    return null;
  end if;
  update kb_accounts set fails = 0 where u_norm = a.u_norm;
  return jsonb_build_object('token', _kb_new_session(a.u_norm), 'data', _kb_view(a));
end $$;

create or replace function public.kb_me(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null then return null; end if;
  return _kb_view(a);
end $$;

create or replace function public.kb_logout(p_tok text) returns void
language sql security definer set search_path = public as
$$ delete from kb_sessions where tok_hash = _kb_sha(p_tok) $$;

-- before a new account: is the name / email free, and is this the very first account (the owner)?
create or replace function public.kb_peek(p_u text, p_email text) returns jsonb
language sql security definer set search_path = public stable as
$$ select jsonb_build_object(
     'count', (select count(*) from kb_accounts where u_norm <> 'admin'),
     'u_taken', exists (select 1 from kb_accounts where u_norm = _kb_norm(p_u)),
     'mail_taken', _kb_norm(p_email) <> '' and exists (select 1 from kb_accounts where email_norm = _kb_norm(p_email))) $$;

create or replace function public.kb_register(p_row jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u text := btrim(coalesce(p_row ->> 'u', '')); un text := _kb_norm(p_row ->> 'u');
        em text := _kb_norm(p_row ->> 'email'); r text; a public.kb_accounts; d jsonb;
begin
  if un !~ '^[a-z0-9_.\-؀-ۿ]{3,30}$' or un in ('admin', 'administrator', 'root', 'owner', 'kingbot', 'crownbot')
     or coalesce(p_row ->> 'hash', '') !~ '^[0-9a-f]{64}$' or coalesce(p_row ->> 'salt', '') !~ '^[0-9a-f]{16,64}$'
     or em !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then
    return jsonb_build_object('error', 'bad');
  end if;
  perform pg_advisory_xact_lock(7461001);                    -- two "first accounts" at the same moment: one owner only
  if exists (select 1 from kb_accounts where u_norm = un) then return jsonb_build_object('error', 'user_taken'); end if;
  if exists (select 1 from kb_accounts where email_norm = em) then return jsonb_build_object('error', 'mail_taken'); end if;
  r := case when exists (select 1 from kb_accounts where u_norm <> 'admin') then 'user' else 'owner' end;
  -- a new account never brings its own subscription, server, role or payment state
  d := (p_row - 'salt' - 'hash' - 'role' - 'sub_until' - 'sub_paused' - 'server' - 'tier' - 'disabled' - 'pay' - 'must_change' - 'created_by')
       || jsonb_build_object('u', u, 'created', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
    values (un, r, em, p_row ->> 'salt', p_row ->> 'hash', d) returning * into a;
  return jsonb_build_object('token', _kb_new_session(a.u_norm), 'data', _kb_view(a));
end $$;

-- a signed-in account saves its own row. Role, subscription, server and a confirmed payment stay as they are.
create or replace function public.kb_save_self(p_tok text, p_row jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; d jsonb; keep text[] := array['u', 'sub_until', 'sub_paused', 'server', 'tier', 'disabled', 'created', 'created_by'];
        k text; em text; newpay jsonb; s text; h text;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null then return jsonb_build_object('error', 'auth'); end if;
  d := coalesce(p_row, '{}'::jsonb) - 'salt' - 'hash' - 'role';
  foreach k in array keep loop
    d := d - k;
    if a.data ? k then d := d || jsonb_build_object(k, a.data -> k); end if;
  end loop;
  newpay := p_row -> 'pay';                                   -- only a payment REQUEST may be written by the customer
  if newpay is not null and newpay is distinct from (a.data -> 'pay') then
    if coalesce(newpay ->> 'status', '') <> 'pending' then
      d := d - 'pay';
      if a.data ? 'pay' then d := d || jsonb_build_object('pay', a.data -> 'pay'); end if;
    end if;
  end if;
  em := _kb_norm(d ->> 'email');
  if em <> '' and exists (select 1 from kb_accounts where email_norm = em and u_norm <> a.u_norm) then
    return jsonb_build_object('error', 'mail_taken');
  end if;
  s := p_row ->> 'salt'; h := p_row ->> 'hash';
  if coalesce(h, '') !~ '^[0-9a-f]{64}$' or coalesce(s, '') !~ '^[0-9a-f]{16,64}$' then s := a.salt; h := a.hash; end if;
  update kb_accounts set data = d, email_norm = nullif(em, ''), salt = s, hash = h, updated = now() where u_norm = a.u_norm;
  return jsonb_build_object('ok', true);
end $$;

-- owner / admin: save changed rows, delete rows, set the separate admin login
create or replace function public.kb_admin_save(p_tok text, p_rows jsonb, p_deleted jsonb, p_admin jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; r jsonb; un text; old public.kb_accounts; s text; h text; rl text; n int := 0;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    un := _kb_norm(r ->> 'u');
    if un = '' or un = 'admin' then continue; end if;
    select * into old from kb_accounts where u_norm = un;
    s := r ->> 'salt'; h := r ->> 'hash';
    if coalesce(h, '') !~ '^[0-9a-f]{64}$' or coalesce(s, '') !~ '^[0-9a-f]{16,64}$' then s := old.salt; h := old.hash; end if;
    if h is null then continue; end if;                       -- a new row needs a password
    rl := coalesce(nullif(r ->> 'role', ''), old.role, 'user');
    if rl = 'admin' then rl := coalesce(old.role, 'user'); end if;
    if old.role = 'owner' and a.role <> 'owner' and a.u_norm <> 'admin' then rl := 'owner'; end if;
    insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
      values (un, rl, nullif(_kb_norm(r ->> 'email'), ''), s, h, r - 'salt' - 'hash' - 'role')
    on conflict (u_norm) do update set role = excluded.role, email_norm = excluded.email_norm, salt = excluded.salt,
      hash = excluded.hash, data = excluded.data, updated = now();
    n := n + 1;
  end loop;
  for un in select _kb_norm(value) from jsonb_array_elements_text(coalesce(p_deleted, '[]'::jsonb)) loop
    delete from kb_accounts where u_norm = un and u_norm <> 'admin' and role <> 'owner' and u_norm <> a.u_norm;
  end loop;
  if p_admin is not null and coalesce(p_admin ->> 'hash', '') ~ '^[0-9a-f]{64}$' and coalesce(p_admin ->> 'salt', '') ~ '^[0-9a-f]{16,64}$' then
    insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
      values ('admin', 'admin', null, p_admin ->> 'salt', p_admin ->> 'hash', (p_admin - 'salt' - 'hash' - 'role') || jsonb_build_object('u', 'admin'))
    on conflict (u_norm) do update set salt = excluded.salt, hash = excluded.hash, data = excluded.data, updated = now();
  end if;
  return jsonb_build_object('ok', true, 'saved', n);
end $$;

-- only these are open to the browser
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function public.kb_salt(text), public.kb_login(text, text), public.kb_me(text), public.kb_logout(text),
  public.kb_peek(text, text), public.kb_register(jsonb), public.kb_save_self(text, jsonb),
  public.kb_admin_save(text, jsonb, jsonb, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
