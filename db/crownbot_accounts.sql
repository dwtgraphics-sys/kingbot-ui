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

-- public settings every visitor may read (plans, community links, live limits, referral reward). The rows are
-- copies of kingbot-syn/config/*.json, which visitors cannot read because that repository is private.
create table if not exists public.kb_config (
  k       text primary key,
  v       jsonb not null,
  updated timestamptz not null default now()
);
alter table public.kb_config enable row level security;
insert into public.kb_config (k, v) values ('referral', '{"on": true, "referrer_days": 7, "new_days": 3}'::jsonb) on conflict (k) do nothing;
insert into public.kb_config (k, v) values ('plans', $cfg${"_doc": "PLAN-01: subscription tiers and what each one may run. 1 slot = 1 device running 1 game account. Prepaid monthly, no auto-renewal. The admin sets a slot's tier in servers/<id>/control.json \"plan\" (and server.json client.tier). The bot skips activities the slot's tier does not include and logs why. routine = the bot task key; null = not built yet (shown as 'قريباً').", "version": 1, "billing": {"currency": "USD", "period": "month", "prepaid": true, "auto_renew": false, "slot": "1 slot = 1 device running 1 game account"}, "tiers": {"solo": {"name": "Solo", "name_ar": "سولو", "price": 25, "slots": 1, "groups": ["solo"], "features": ["live_screen", "web_panel", "smart_scheduler"]}, "leader": {"name": "Leader", "name_ar": "القائد", "price": 25, "slots": 1, "groups": ["leader"], "features": ["live_screen", "web_panel", "smart_scheduler"]}, "solo_leader_bundle": {"name": "Solo + Leader", "name_ar": "سولو + القائد", "price": 45, "compare_at": 50, "best_value": true, "slots": 1, "groups": ["solo", "leader"], "features": ["live_screen", "web_panel", "smart_scheduler"]}, "group": {"name": "Group", "name_ar": "المجموعات", "price": null, "custom": true, "slots": "custom", "groups": ["solo", "leader"], "features": ["live_screen", "web_panel", "smart_scheduler", "multi_slot", "dedicated_server", "dedicated_support", "setup_help"]}, "farms": {"name": "Farms", "name_ar": "باقة المزارع", "price": null, "custom": true, "slots": 1, "groups": ["solo"], "only": ["gather", "collect_city", "attack_barbarians", "alliance_flag", "tavern", "tavern_legendary", "daily_objectives", "daily_rewards", "vip_chests"], "features": ["live_screen", "web_panel"]}}, "default_tier": "solo_leader_bundle", "activities": {"solo": [{"id": "gather_resources", "name": "Gather Resources", "name_ar": "جمع الموارد", "routine": "gather"}, {"id": "gather_gems", "name": "Gather Gems", "name_ar": "جمع الجواهر", "routine": "gather_gems"}, {"id": "chain_barbarians", "name": "Chain Barbarians", "name_ar": "سلسلة البرابرة", "routine": "attack_barbarians"}, {"id": "attack_barbarians", "name": "Attack Barbarians", "name_ar": "مهاجمة البرابرة", "routine": "attack_barbarians"}, {"id": "attack_baulur", "name": "Attack Baulur", "name_ar": "مهاجمة باولور", "routine": null}, {"id": "attack_marauders", "name": "Attack Marauders", "name_ar": "مهاجمة المغيرين", "routine": null}, {"id": "join_rally", "name": "Join Rally", "name_ar": "الانضمام للحشود", "routine": "join_rally"}, {"id": "rally_forts", "name": "Open Rally Forts", "name_ar": "حشد على حصون البرابرة", "routine": "rally_fort"}, {"id": "auto_shield", "name": "Auto Shield", "name_ar": "الدرع التلقائي", "routine": "auto_shield"}, {"id": "fill_pass", "name": "Fill Pass", "name_ar": "ملء الممر", "routine": null}, {"id": "sunset_canyon", "name": "Sunset Canyon", "name_ar": "وادي الغروب", "routine": "sunset_canyon"}, {"id": "lost_canyon", "name": "Lost Canyon", "name_ar": "الوادي المفقود", "routine": "lost_canyon"}, {"id": "city_upgrade", "name": "City Upgrade", "name_ar": "تطوير المدينة", "routine": "build_upgrade"}, {"id": "research", "name": "Technology Research", "name_ar": "البحث العلمي", "routine": "research"}, {"id": "train_troops", "name": "Train Troops", "name_ar": "تدريب القوات", "routine": "train"}, {"id": "heal_troops", "name": "Healing Troops", "name_ar": "علاج القوات", "routine": "heal"}, {"id": "materials", "name": "Materials Production", "name_ar": "إنتاج المواد", "routine": "materials"}, {"id": "crystal_production", "name": "Crystal Production", "name_ar": "إنتاج الكريستال", "routine": null}, {"id": "crystal_research", "name": "Crystal Research", "name_ar": "أبحاث الكريستال", "routine": null}, {"id": "collect_city", "name": "Collect City Resources", "name_ar": "جمع موارد المدينة", "routine": "collect_city"}, {"id": "repair_wall", "name": "Repair City's Wall", "name_ar": "إصلاح سور المدينة", "routine": null}, {"id": "explore_fog", "name": "Explore Fog", "name_ar": "استكشاف الضباب", "routine": "scout"}, {"id": "caves", "name": "Investigate Mysterious Caves", "name_ar": "التحقيق في الكهوف الغامضة", "routine": "scout"}, {"id": "villages", "name": "Visit Tribal Villages", "name_ar": "زيارة القرى القبلية", "routine": "scout"}, {"id": "alliance_help", "name": "Alliance Help", "name_ar": "مساعدة التحالف", "routine": "alliance_help"}, {"id": "alliance_donation", "name": "Alliance Donation", "name_ar": "تبرعات التحالف", "routine": "alliance_tech"}, {"id": "alliance_gifts", "name": "Alliance Gifts", "name_ar": "هدايا التحالف", "routine": "alliance_gifts"}, {"id": "territory_earnings", "name": "Territory Resource Earnings", "name_ar": "موارد أراضي التحالف", "routine": "alliance_gifts"}, {"id": "build_flag", "name": "Build The Alliance Flag", "name_ar": "بناء علم التحالف", "routine": null}, {"id": "transport", "name": "Transport Resources", "name_ar": "نقل الموارد", "routine": null}, {"id": "chat_hero", "name": "Chat With Hero", "name_ar": "محادثة البطل", "routine": null}, {"id": "dispatch", "name": "Dispatch", "name_ar": "الإرسال (Dispatch)", "routine": null}, {"id": "open_mails", "name": "Open Mails", "name_ar": "قراءة البريد", "routine": "read_mail"}, {"id": "quest_rewards", "name": "Quest Rewards", "name_ar": "مكافآت المهام", "routine": "daily_objectives"}, {"id": "event_rewards", "name": "Event Rewards", "name_ar": "مكافآت الأحداث", "routine": "events"}, {"id": "vip_gifts", "name": "Daily VIP Gifts", "name_ar": "هدايا VIP اليومية", "routine": "vip_chests"}, {"id": "expedition", "name": "Daily Expedition Rewards", "name_ar": "مكافآت البعثة اليومية", "routine": null}, {"id": "lucerne", "name": "Lucerne Scrolls Rewards", "name_ar": "مكافآت لفائف لوسيرن", "routine": null}, {"id": "bastion", "name": "Bastion Quests", "name_ar": "مهام الحصن", "routine": null}, {"id": "mobilization_quests", "name": "Alliance Mobilization Quests", "name_ar": "مهام تعبئة التحالف", "routine": null}, {"id": "tavern", "name": "Open Free Chests At Tavern", "name_ar": "صناديق الحانة المجانية", "routine": "tavern"}, {"id": "travelers_tales", "name": "Traveler's Tales", "name_ar": "حكايات المسافر", "routine": null}, {"id": "merchant", "name": "Mysterious Merchant's Boutique", "name_ar": "التاجر الغامض", "routine": "merchant"}, {"id": "vip_shop", "name": "VIP Shop", "name_ar": "متجر VIP", "routine": "vip_shop"}, {"id": "melon_market", "name": "Melon Market", "name_ar": "سوق البطيخ", "routine": null}, {"id": "relogin", "name": "Re-Login From Another Device", "name_ar": "إعادة الدخول من جهاز آخر", "routine": null}, {"id": "switch_character", "name": "Switch Character", "name_ar": "تبديل الشخصية", "routine": "switch_character"}, {"id": "tutorial", "name": "New Player Tutorial", "name_ar": "درس اللاعب الجديد", "routine": null}], "leader": [{"id": "resource_point", "name": "Resource Point", "name_ar": "نقطة موارد التحالف", "area": "alliance", "routine": "leader_resource_point", "built": false}, {"id": "daily_credit", "name": "Daily Credit", "name_ar": "الرصيد اليومي", "area": "alliance", "routine": "leader_daily_credit", "built": false}, {"id": "members", "name": "Members", "name_ar": "الأعضاء وطلبات الانضمام", "area": "alliance", "routine": "leader_members", "built": false}, {"id": "mobilization_event", "name": "Alliance Mobilization Event", "name_ar": "حدث تعبئة التحالف", "area": "alliance", "routine": "leader_mobilization", "built": false}, {"id": "rally_management", "name": "Rally Management", "name_ar": "إدارة الحشود", "area": "kingdom", "routine": "leader_rally_mgmt", "built": false}, {"id": "title_management", "name": "Title Management", "name_ar": "إدارة الألقاب", "area": "kingdom", "routine": "leader_titles", "built": false}, {"id": "city_finder", "name": "City Finder", "name_ar": "البحث عن مدينة", "area": "kingdom", "routine": "leader_city_finder", "built": false}, {"id": "scan_kingdom", "name": "Scan Kingdom Data", "name_ar": "مسح بيانات المملكة", "area": "kingdom", "routine": "leader_scan_kingdom", "built": false}]}}$cfg$::jsonb) on conflict (k) do nothing;
insert into public.kb_config (k, v) values ('community', $cfg${"_note": "Community links shown in the dashboard menu (TOOLS-00) and as quick pills above the assistant input (AI-03: discord, whatsapp or whatsapp_group, support). Empty = hidden; empty support = the dashboard's own support page. Public file - links only, no secrets.", "discord": "https://discord.gg/MJWvUJvJC", "whatsapp": "", "whatsapp_group": "", "telegram": "https://t.me/CrownKingsBot", "youtube": "", "support": ""}$cfg$::jsonb) on conflict (k) do nothing;
insert into public.kb_config (k, v) values ('live', $cfg${"_note": "Live screen (GUIDE-09): stream views allowed per hour in each browser. Public file - no secrets.", "views_per_hour": 10}$cfg$::jsonb) on conflict (k) do nothing;

-- STAFF-02: what staff did to an account (who, when, what) - read by the owner / admin
create table if not exists public.kb_audit (
  id  bigint generated always as identity primary key,
  at  timestamptz not null default now(),
  by_u text not null, u_norm text, act text not null, detail jsonb
);
alter table public.kb_audit enable row level security;

-- RESET-01: password reset codes (hash only) and things the browser must never see (the mail service private key)
create table if not exists public.kb_resets (
  u_norm text primary key references public.kb_accounts (u_norm) on delete cascade,
  code_hash text not null, exp timestamptz not null, tries int not null default 0,
  sent timestamptz[] not null default '{}'
);
alter table public.kb_resets enable row level security;
create table if not exists public.kb_secrets (k text primary key, v jsonb not null);
alter table public.kb_secrets enable row level security;
-- the EmailJS ids already used by the dashboard (public ids). The private key is added by the owner, once:
--   update kb_secrets set v = v || '{"token": "PRIVATE_KEY"}' where k = 'mail';
insert into public.kb_secrets (k, v) values ('mail', '{"service": "service_uipervn", "template": "template_fbbinhr", "user": "w4qsLy-wiVhUPx2dg", "token": "", "reply": "kingbot.rok@gmail.com"}'::jsonb)
  on conflict (k) do nothing;

alter table public.kb_accounts enable row level security;   -- no policy = no direct access for the browser
alter table public.kb_sessions enable row level security;
revoke all on public.kb_accounts, public.kb_sessions from anon, authenticated;

-- ---------- helpers (not callable from the browser) ----------
create or replace function public._kb_norm(t text) returns text language sql immutable as
$$ select lower(btrim(coalesce(t, ''))) $$;

create or replace function public._kb_sha(t text) returns text language sql immutable as
$$ select encode(sha256(convert_to(coalesce(t, ''), 'UTF8')), 'hex') $$;

create or replace function public._kb_iso(t timestamptz) returns text language sql immutable as
$$ select to_char(t at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') $$;

create or replace function public._kb_ts(t text) returns timestamptz language plpgsql immutable as
$$ begin return nullif(t, '')::timestamptz; exception when others then return null; end $$;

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
        em text := _kb_norm(p_row ->> 'email'); r text; a public.kb_accounts; d jsonb; rf text;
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
  -- a new account never brings its own subscription, server, role, payment state or referral marks
  d := (p_row - 'salt' - 'hash' - 'role' - 'sub_until' - 'sub_paused' - 'server' - 'tier' - 'disabled' - 'pay' - 'must_change' - 'created_by'
              - 'ref' - 'ref_by' - 'ref_paid' - 'ref_bonus' - 'ref_days')
       || jsonb_build_object('u', u, 'created', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  rf := _kb_norm(p_row ->> 'ref');                           -- who invited this account (the name in the ?ref= link)
  if rf <> '' and rf <> un and rf <> 'admin' and exists (select 1 from kb_accounts where u_norm = rf) then
    d := d || jsonb_build_object('ref_by', rf);
  end if;
  insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
    values (un, r, em, p_row ->> 'salt', p_row ->> 'hash', d) returning * into a;
  return jsonb_build_object('token', _kb_new_session(a.u_norm), 'data', _kb_view(a));
end $$;

-- a signed-in account saves its own row. Role, subscription, server and a confirmed payment stay as they are.
create or replace function public.kb_save_self(p_tok text, p_row jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; d jsonb; keep text[] := array['u', 'sub_until', 'sub_paused', 'server', 'tier', 'disabled', 'created', 'created_by',
                              'ref_by', 'ref_paid', 'ref_bonus', 'ref_days'];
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
        k text; cfg jsonb; nd int; rd int; rw int := 0; ns timestamptz;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  select v into cfg from kb_config where kb_config.k = 'referral';
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) loop
    un := _kb_norm(r ->> 'u');
    if un = '' or un = 'admin' then continue; end if;
    select * into old from kb_accounts where u_norm = un;
    s := r ->> 'salt'; h := r ->> 'hash';
    if coalesce(h, '') !~ '^[0-9a-f]{64}$' or coalesce(s, '') !~ '^[0-9a-f]{16,64}$' then s := old.salt; h := old.hash; end if;
    if h is null then continue; end if;                       -- a new row needs a password
    rl := coalesce(nullif(r ->> 'role', ''), old.role, 'user');
    if rl = 'admin' then rl := coalesce(old.role, 'user'); end if;
    if old.role in ('coordinator', 'marketer') then rl := old.role; end if;   -- staff jobs change through kb_set_role only
    if old.role = 'owner' and a.role <> 'owner' and a.u_norm <> 'admin' then rl := 'owner'; end if;
    foreach k in array array['ref_by', 'ref_paid', 'ref_bonus', 'ref_days'] loop   -- referral marks are the server's
      r := r - k;
      if old.data ? k then r := r || jsonb_build_object(k, old.data -> k); end if;
    end loop;
    insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
      values (un, rl, nullif(_kb_norm(r ->> 'email'), ''), s, h, r - 'salt' - 'hash' - 'role')
    on conflict (u_norm) do update set role = excluded.role, email_norm = excluded.email_norm, salt = excluded.salt,
      hash = excluded.hash, data = excluded.data, updated = now();
    n := n + 1;
    -- referral reward, once: the first PAID subscription of an invited account gives days to both sides
    begin ns := nullif(r ->> 'sub_until', '')::timestamptz; exception when others then ns := null; end;
    if (r ? 'ref_by') and not (r ? 'ref_paid') and ns is not null and ns > now() and (r -> 'pay' ->> 'status') = 'paid'
       and coalesce((cfg ->> 'on')::boolean, true) then
      nd := greatest(0, least(60, coalesce((cfg ->> 'new_days')::int, 3)));
      rd := greatest(0, least(60, coalesce((cfg ->> 'referrer_days')::int, 7)));
      update kb_accounts set updated = now(), data = data || jsonb_build_object('ref_paid', _kb_iso(now()), 'ref_bonus', nd,
               'sub_until', _kb_iso(ns + make_interval(days => nd))) where u_norm = un;
      update kb_accounts set updated = now(), data = data || jsonb_build_object(
               'ref_days', coalesce((data ->> 'ref_days')::int, 0) + rd,
               'sub_until', _kb_iso(greatest(now(), coalesce(_kb_ts(data ->> 'sub_until'), now())) + make_interval(days => rd)))
       where u_norm = (r ->> 'ref_by') and u_norm <> un;
      rw := rw + 1;
    end if;
  end loop;
  for un in select _kb_norm(value) from jsonb_array_elements_text(coalesce(p_deleted, '[]'::jsonb)) loop
    delete from kb_accounts where u_norm = un and u_norm <> 'admin' and role <> 'owner' and u_norm <> a.u_norm;
  end loop;
  if p_admin is not null and coalesce(p_admin ->> 'hash', '') ~ '^[0-9a-f]{64}$' and coalesce(p_admin ->> 'salt', '') ~ '^[0-9a-f]{16,64}$' then
    insert into kb_accounts (u_norm, role, email_norm, salt, hash, data)
      values ('admin', 'admin', null, p_admin ->> 'salt', p_admin ->> 'hash', (p_admin - 'salt' - 'hash' - 'role') || jsonb_build_object('u', 'admin'))
    on conflict (u_norm) do update set salt = excluded.salt, hash = excluded.hash, data = excluded.data, updated = now();
  end if;
  return jsonb_build_object('ok', true, 'saved', n, 'rewards', rw);
end $$;

-- public settings: any visitor reads them, owner / admin writes them
create or replace function public.kb_config_get() returns jsonb
language sql security definer set search_path = public stable as
$$ select coalesce(jsonb_object_agg(k, v), '{}'::jsonb) from kb_config where k in ('plans', 'community', 'live', 'referral') $$;

create or replace function public.kb_config_set(p_tok text, p_k text, p_v jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  if p_k not in ('plans', 'community', 'live', 'referral') or p_v is null or jsonb_typeof(p_v) <> 'object'
     or length(p_v::text) > 200000 then return jsonb_build_object('error', 'bad'); end if;
  insert into kb_config (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v, updated = now();
  return jsonb_build_object('ok', true);
end $$;

-- my referrals: how many accounts came from my link, how many paid, the days I earned (names are shortened)
create or replace function public.kb_ref_stats(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; out jsonb;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null then return jsonb_build_object('error', 'auth'); end if;
  select jsonb_build_object(
      'count', count(*), 'paid', count(*) filter (where x.data ? 'ref_paid'),
      'list', coalesce(jsonb_agg(jsonb_build_object('u', left(x.data ->> 'u', 2) || '***', 'at', x.data ->> 'created',
                                                    'paid', x.data ? 'ref_paid') order by x.created desc)
                       filter (where true), '[]'::jsonb))
    into out from kb_accounts x where x.data ->> 'ref_by' = a.u_norm;
  return out || jsonb_build_object('days', coalesce((a.data ->> 'ref_days')::int, 0), 'by', a.data ->> 'ref_by',
                                   'cfg', (select v from kb_config where k = 'referral'));
end $$;

-- ---------- STAFF-02: coordinator and marketer ----------
create or replace function public.kb_whoami(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null then return null; end if;
  return jsonb_build_object('u', a.data ->> 'u', 'role', a.role);
end $$;

-- owner / admin gives a customer account a staff job, or takes it back
create or replace function public.kb_set_role(p_tok text, p_u text, p_role text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; t public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  if p_role not in ('user', 'coordinator', 'marketer') then return jsonb_build_object('error', 'bad'); end if;
  select * into t from kb_accounts where u_norm = _kb_norm(p_u);
  if t.u_norm is null then return jsonb_build_object('error', 'not_found'); end if;
  if t.role in ('owner', 'admin') or t.u_norm = a.u_norm then return jsonb_build_object('error', 'protected'); end if;
  update kb_accounts set role = p_role, updated = now() where u_norm = t.u_norm;
  delete from kb_sessions where u_norm = t.u_norm;             -- the new job starts with a fresh sign-in
  insert into kb_audit (by_u, u_norm, act, detail) values (a.u_norm, t.u_norm, 'role', jsonb_build_object('from', t.role, 'to', p_role));
  return jsonb_build_object('ok', true);
end $$;

-- the subscribers table for owner / admin / coordinator (no password data, no owner / admin rows)
create or replace function public.kb_staff_subs(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; out jsonb;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or a.role not in ('owner', 'admin', 'coordinator') then return jsonb_build_object('error', 'auth'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('u', x.data ->> 'u', 'email', x.data ->> 'email', 'role', x.role,
           'sub_until', x.data ->> 'sub_until', 'sub_paused', coalesce((x.data ->> 'sub_paused')::boolean, false),
           'tier', x.data ->> 'tier', 'server', x.data ->> 'server', 'created', x.data ->> 'created',
           'pay', x.data -> 'pay' ->> 'status', 'ref_by', x.data ->> 'ref_by') order by x.created desc), '[]'::jsonb)
    into out from kb_accounts x where x.role not in ('owner', 'admin');
  return jsonb_build_object('users', out, 'me', a.role,
    'audit', case when _kb_staff(a.role) then (select coalesce(jsonb_agg(jsonb_build_object('at', _kb_iso(q.at), 'by', q.by_u, 'u', q.u_norm,
                    'act', q.act, 'detail', q.detail)), '[]'::jsonb) from (select * from kb_audit order by id desc limit 50) q) else null end);
end $$;

-- coordinator (and owner / admin): add days to a customer's subscription, pause it or resume it. Nothing else.
create or replace function public.kb_coord_set(p_tok text, p_u text, p_act text, p_days int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; t public.kb_accounts; nu timestamptz; d jsonb;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or a.role not in ('owner', 'admin', 'coordinator') then return jsonb_build_object('error', 'auth'); end if;
  select * into t from kb_accounts where u_norm = _kb_norm(p_u);
  if t.u_norm is null or t.role <> 'user' then return jsonb_build_object('error', 'protected'); end if;
  if p_act = 'extend' then
    if p_days is null or p_days < 1 or p_days > 366 then return jsonb_build_object('error', 'bad'); end if;
    if a.role = 'coordinator' and (select count(*) from kb_audit where by_u = a.u_norm and act = 'extend' and at > now() - interval '1 day') >= 30 then
      return jsonb_build_object('error', 'limit');           -- a coordinator: at most 30 renewals a day
    end if;
    nu := greatest(now(), coalesce(_kb_ts(t.data ->> 'sub_until'), now())) + make_interval(days => p_days);
    d := jsonb_build_object('sub_until', _kb_iso(nu), 'sub_paused', false);
  elsif p_act = 'pause' then d := jsonb_build_object('sub_paused', true);
  elsif p_act = 'resume' then d := jsonb_build_object('sub_paused', false);
  else return jsonb_build_object('error', 'bad');
  end if;
  update kb_accounts set data = data || d, updated = now() where u_norm = t.u_norm;
  insert into kb_audit (by_u, u_norm, act, detail) values (a.u_norm, t.u_norm, p_act, jsonb_build_object('days', p_days, 'sub_until', d ->> 'sub_until'));
  return jsonb_build_object('ok', true, 'sub_until', d ->> 'sub_until');
end $$;

-- marketing numbers for owner / admin / marketer: counts only, names shortened, no e-mail
create or replace function public.kb_mkt_stats(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or a.role not in ('owner', 'admin', 'marketer') then return jsonb_build_object('error', 'auth'); end if;
  return jsonb_build_object(
    'total', (select count(*) from kb_accounts where role = 'user'),
    'd7', (select count(*) from kb_accounts where role = 'user' and created > now() - interval '7 days'),
    'd30', (select count(*) from kb_accounts where role = 'user' and created > now() - interval '30 days'),
    'active', (select count(*) from kb_accounts where role = 'user' and _kb_ts(data ->> 'sub_until') > now()
                 and not coalesce((data ->> 'sub_paused')::boolean, false)),
    'referred', (select count(*) from kb_accounts where data ? 'ref_by'),
    'ref_paid', (select count(*) from kb_accounts where data ? 'ref_paid'),
    'by_day', (select coalesce(jsonb_agg(jsonb_build_object('d', q.d, 'n', q.n) order by q.d), '[]'::jsonb) from (
                 select to_char(created at time zone 'utc', 'YYYY-MM-DD') d, count(*) n from kb_accounts
                  where role = 'user' and created > now() - interval '30 days' group by 1) q),
    'top_ref', (select coalesce(jsonb_agg(jsonb_build_object('u', q.u, 'n', q.n, 'paid', q.p) order by q.n desc), '[]'::jsonb) from (
                 select left(data ->> 'ref_by', 3) || '***' u, count(*) n, count(*) filter (where data ? 'ref_paid') p
                   from kb_accounts where data ? 'ref_by' group by data ->> 'ref_by' order by 2 desc limit 15) q),
    'promos', (select coalesce(jsonb_agg(jsonb_build_object('code', q.c, 'n', q.n) order by q.n desc), '[]'::jsonb) from (
                 select upper(btrim(data ->> 'promo')) c, count(*) n from kb_accounts
                  where coalesce(btrim(data ->> 'promo'), '') <> '' group by 1 order by 2 desc limit 30) q),
    'me', a.role, 'my_u', a.data ->> 'u');
end $$;

-- ---------- RESET-01: forgotten password ----------
create or replace function public._kb_code() returns text language sql volatile as
$$ select (100000 + (('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 7))::bit(28)::int % 900000))::text $$;

-- step 1: a code goes to the account's e-mail (sent by the database, the browser never sees it).
-- The answer is the same whether the account exists or not.
create or replace function public.kb_reset_request(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; r public.kb_resets; code text; m jsonb; recent timestamptz[];
begin
  select * into a from kb_accounts where (u_norm = _kb_norm(p_id) or email_norm = _kb_norm(p_id)) and u_norm <> 'admin'
   order by (u_norm = _kb_norm(p_id)) desc limit 1;
  if a.u_norm is null or coalesce(a.email_norm, '') = '' or coalesce((a.data ->> 'disabled')::boolean, false) then
    return jsonb_build_object('ok', true);
  end if;
  select * into r from kb_resets where u_norm = a.u_norm;
  recent := array(select t from unnest(coalesce(r.sent, '{}'::timestamptz[])) t where t > now() - interval '1 hour');
  if exists (select 1 from unnest(recent) t where t > now() - interval '1 minute') or coalesce(array_length(recent, 1), 0) >= 5 then
    return jsonb_build_object('ok', true, 'wait', true);
  end if;
  select v into m from kb_secrets where k = 'mail';
  if m is null then return jsonb_build_object('error', 'no_mail'); end if;
  code := _kb_code();
  begin
    execute 'select net.http_post(url := $1, body := $2, headers := $3)'
      using 'https://api.emailjs.com/api/v1.0/email/send',
            jsonb_strip_nulls(jsonb_build_object('service_id', m ->> 'service', 'template_id', m ->> 'template', 'user_id', m ->> 'user',
              'accessToken', nullif(m ->> 'token', ''),
              'template_params', jsonb_build_object('to_email', a.data ->> 'email', 'username', a.data ->> 'u', 'code', code,
                                                    'email', coalesce(m ->> 'reply', '')))),
            '{"Content-Type": "application/json"}'::jsonb;
  exception when others then
    return jsonb_build_object('error', 'no_mail');
  end;
  insert into kb_resets (u_norm, code_hash, exp, tries, sent) values (a.u_norm, _kb_sha(a.u_norm || ':' || code), now() + interval '15 minutes', 0, recent || now())
    on conflict (u_norm) do update set code_hash = excluded.code_hash, exp = excluded.exp, tries = 0, sent = excluded.sent;
  return jsonb_build_object('ok', true);
end $$;

-- the salt for the new password is made in the browser; step 2 checks the code and stores the new hash
create or replace function public.kb_reset_apply(p_id text, p_code text, p_salt text, p_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; r public.kb_resets;
begin
  if coalesce(p_hash, '') !~ '^[0-9a-f]{64}$' or coalesce(p_salt, '') !~ '^[0-9a-f]{16,64}$' then return jsonb_build_object('error', 'bad'); end if;
  select * into a from kb_accounts where (u_norm = _kb_norm(p_id) or email_norm = _kb_norm(p_id)) and u_norm <> 'admin'
   order by (u_norm = _kb_norm(p_id)) desc limit 1;
  if a.u_norm is null then return jsonb_build_object('error', 'code'); end if;
  select * into r from kb_resets where u_norm = a.u_norm;
  if r.u_norm is null or r.exp < now() then return jsonb_build_object('error', 'expired'); end if;
  if r.tries >= 5 then return jsonb_build_object('error', 'tries'); end if;
  if r.code_hash <> _kb_sha(a.u_norm || ':' || regexp_replace(coalesce(p_code, ''), '\D', '', 'g')) then
    update kb_resets set tries = tries + 1 where u_norm = a.u_norm;
    return jsonb_build_object('error', 'code');
  end if;
  update kb_accounts set salt = p_salt, hash = p_hash, fails = 0, updated = now(),
         data = (data - 'must_change') || jsonb_build_object('pw_changed', _kb_iso(now())) where u_norm = a.u_norm;
  delete from kb_resets where u_norm = a.u_norm;
  delete from kb_sessions where u_norm = a.u_norm;
  insert into kb_audit (by_u, u_norm, act, detail) values (a.u_norm, a.u_norm, 'reset', null);
  return jsonb_build_object('ok', true, 'u', a.data ->> 'u');
end $$;

-- owner / admin: a reset code to hand to the customer by hand (when the e-mail does not arrive)
create or replace function public.kb_admin_reset_code(p_tok text, p_u text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; t public.kb_accounts; code text;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  select * into t from kb_accounts where u_norm = _kb_norm(p_u);
  if t.u_norm is null or t.role in ('owner', 'admin') then return jsonb_build_object('error', 'protected'); end if;
  code := _kb_code();
  insert into kb_resets (u_norm, code_hash, exp, tries, sent) values (t.u_norm, _kb_sha(t.u_norm || ':' || code), now() + interval '30 minutes', 0, '{}')
    on conflict (u_norm) do update set code_hash = excluded.code_hash, exp = excluded.exp, tries = 0;
  insert into kb_audit (by_u, u_norm, act, detail) values (a.u_norm, t.u_norm, 'reset_code', null);
  return jsonb_build_object('ok', true, 'code', code, 'minutes', 30);
end $$;

-- ---------- LINK-01: the owner links a customer's dashboard to his server; the customer does nothing ----------
-- The server's access key is kept here (kb_secrets, never readable by the browser as a table). The owner stores it
-- once per server; an account whose `server` is that server (and whose subscription is active) receives it at
-- sign-in. No link to send, nothing for the customer to type.
create or replace function public.kb_srv_tok_set(p_tok text, p_sid text, p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null or not _kb_staff(a.role) then return jsonb_build_object('error', 'auth'); end if;
  if coalesce(p_sid, '') !~ '^[a-z0-9][a-z0-9_.\-]{2,40}$' then return jsonb_build_object('error', 'bad'); end if;
  if coalesce(p_key, '') = '' then
    delete from kb_secrets where k = 'tok:' || p_sid;
  elsif p_key !~ '^(ghp_|github_pat_)[A-Za-z0-9_]{20,}$' then return jsonb_build_object('error', 'bad');
  else
    insert into kb_secrets (k, v) values ('tok:' || p_sid, jsonb_build_object('t', p_key))
      on conflict (k) do update set v = excluded.v;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.kb_my_link(p_tok text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.kb_accounts; sid text; t text;
begin
  a := _kb_auth(p_tok);
  if a.u_norm is null then return jsonb_build_object('error', 'auth'); end if;
  sid := coalesce(a.data ->> 'server', '');
  if sid = '' then return jsonb_build_object('linked', false, 'why', 'no_server'); end if;
  if a.role = 'user' and (coalesce((a.data ->> 'sub_paused')::boolean, false)
       or coalesce(_kb_ts(a.data ->> 'sub_until'), now() - interval '1 day') <= now()) then
    return jsonb_build_object('linked', false, 'why', 'no_sub');
  end if;
  select v ->> 't' into t from kb_secrets where k = 'tok:' || sid;
  if t is null then return jsonb_build_object('linked', false, 'why', 'not_set', 'sid', sid); end if;
  return jsonb_build_object('linked', true, 'sid', sid, 'k', t);
end $$;

-- only these are open to the browser
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function public.kb_salt(text), public.kb_login(text, text), public.kb_me(text), public.kb_logout(text),
  public.kb_peek(text, text), public.kb_register(jsonb), public.kb_save_self(text, jsonb),
  public.kb_admin_save(text, jsonb, jsonb, jsonb), public.kb_config_get(), public.kb_config_set(text, text, jsonb),
  public.kb_ref_stats(text), public.kb_whoami(text), public.kb_set_role(text, text, text), public.kb_staff_subs(text),
  public.kb_coord_set(text, text, text, int), public.kb_mkt_stats(text), public.kb_reset_request(text),
  public.kb_reset_apply(text, text, text, text), public.kb_admin_reset_code(text, text),
  public.kb_srv_tok_set(text, text, text), public.kb_my_link(text) to anon, authenticated;
notify pgrst, 'reload schema';
