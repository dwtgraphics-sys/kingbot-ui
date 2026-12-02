-- CrownBot payments (Dodo Payments). Run AFTER crownbot_accounts.sql: paste the whole file into the
-- Supabase SQL Editor and press Run. It can be run again safely.
--
-- Flow: the dashboard opens Dodo's hosted checkout with metadata_user=<username>. Dodo calls the
-- `dodo-webhook` Edge Function (supabase/functions/dodo-webhook), which checks Dodo's signature and
-- calls kb_pay_apply() below with the service-role key. The browser can never call kb_pay_apply.
--   subscription.active / subscription.renewed -> +30 days on the account (from today, or from the
--                                                 current end if days are left), tier from the product
--   subscription.plan_changed                  -> tier only
--   on_hold / past_due / cancelled / failed / expired -> pay.status only; paid days are kept

create table if not exists public.kb_pay_products (
  product_id text primary key,                 -- Dodo product id (pdt_...)
  tier       text not null,                    -- solo | leader | solo_leader_bundle | ...
  days       int  not null default 30,
  mode       text not null default 'test'      -- test | live (for your own reference)
);
insert into public.kb_pay_products (product_id, tier, days, mode) values
  ('pdt_0NtEkiVIzjMZ7jxCMTqLT', 'solo',               30, 'test'),   -- CrownBot Solo - Monthly
  ('pdt_0NtEl2GPVtQJXfbq20z6x', 'solo_leader_bundle', 30, 'test'),   -- CrownBot Solo + Leader - Monthly
  ('pdt_0NtEuGa3lPSqE4YYpWvu7', 'solo',               30, 'live'),   -- CrownBot Solo - Monthly (14.99$)
  ('pdt_0NtEv3VTARfM75md0WnHm', 'solo_leader_bundle', 30, 'live')    -- CrownBot Solo + Leader - Monthly (19.99$)
on conflict (product_id) do update set tier = excluded.tier, days = excluded.days, mode = excluded.mode;

create table if not exists public.kb_payments (
  wh_id   text primary key,                    -- webhook-id header (Dodo retries reuse it)
  pay_key text unique,                         -- one extension per paid period: <sub>:<payment|active>
  type    text,
  u_norm  text,
  sub_id  text,
  product text,
  ok      boolean not null default false,
  note    text,
  body    jsonb,
  at      timestamptz not null default now()
);
alter table public.kb_pay_products enable row level security;
alter table public.kb_payments enable row level security;
revoke all on public.kb_pay_products, public.kb_payments from anon, authenticated;

create or replace function public.kb_pay_apply(p_id text, p_evt jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  t    text  := coalesce(p_evt ->> 'type', '');
  d    jsonb := coalesce(p_evt -> 'data', '{}'::jsonb);
  un   text  := _kb_norm(d -> 'metadata' ->> 'user');
  em   text  := _kb_norm(coalesce(d -> 'customer' ->> 'email', d ->> 'email'));
  sub  text  := coalesce(d ->> 'subscription_id', '');
  prod text  := coalesce(d ->> 'product_id', '');
  a    public.kb_accounts;
  pp   public.kb_pay_products;
  k    text;
  cur  timestamptz;
  til  timestamptz;
  nd   jsonb;
begin
  if p_id is null or p_id = '' then return jsonb_build_object('ok', false, 'error', 'no_id'); end if;
  if exists (select 1 from kb_payments where wh_id = p_id) then return jsonb_build_object('ok', true, 'dup', true); end if;

  -- FOR UPDATE: Dodo sends subscription.active and subscription.renewed together for the first payment;
  -- the row lock makes them run one after the other so the second sees the first
  if un <> '' then select * into a from kb_accounts where u_norm = un for update; end if;
  if a.u_norm is null and em <> '' then select * into a from kb_accounts where email_norm = em order by created limit 1 for update; end if;
  select * into pp from kb_pay_products where product_id = prod;

  if t not like 'subscription.%' then
    insert into kb_payments (wh_id, type, u_norm, sub_id, product, ok, note, body)
      values (p_id, t, a.u_norm, sub, prod, true, 'ignored', p_evt);
    return jsonb_build_object('ok', true, 'ignored', t);
  end if;
  if a.u_norm is null then
    insert into kb_payments (wh_id, type, u_norm, sub_id, product, ok, note, body)
      values (p_id, t, nullif(un, ''), sub, prod, false, 'no account for user=' || un || ' email=' || em, p_evt);
    return jsonb_build_object('ok', false, 'error', 'no_account');
  end if;

  nd  := a.data;
  cur := nullif(a.data ->> 'sub_until', '')::timestamptz;

  if t in ('subscription.active', 'subscription.renewed') then
    k := sub || ':' || case when t = 'subscription.renewed' then coalesce(d ->> 'payment_id', p_id) else 'active' end;
    -- one paid period per subscription per 2 days: the first payment arrives as active + renewed
    if exists (select 1 from kb_payments where pay_key = k)
       or exists (select 1 from kb_payments where sub_id = sub and sub <> '' and pay_key is not null and at > now() - interval '2 days') then
      insert into kb_payments (wh_id, type, u_norm, sub_id, product, ok, note, body)
        values (p_id, t, a.u_norm, sub, prod, true, 'period already applied', p_evt);
      return jsonb_build_object('ok', true, 'dup', true);
    end if;
    til := greatest(coalesce(cur, now()), now()) + make_interval(days => coalesce(pp.days, 30));
    nd := nd || jsonb_build_object('sub_until', to_char(til at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'sub_paused', false);
    if pp.tier is not null then nd := nd || jsonb_build_object('tier', pp.tier); end if;
    nd := nd || jsonb_build_object('pay', coalesce(a.data -> 'pay', '{}'::jsonb) || jsonb_build_object(
            'status', 'paid', 'provider', 'dodo', 'tier', coalesce(pp.tier, a.data ->> 'tier'), 'sub_id', sub,
            'product', prod, 'event', t, 'approved_at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
  elsif t = 'subscription.plan_changed' then
    if pp.tier is not null then nd := nd || jsonb_build_object('tier', pp.tier); end if;
    nd := nd || jsonb_build_object('pay', coalesce(a.data -> 'pay', '{}'::jsonb) || jsonb_build_object(
            'provider', 'dodo', 'tier', coalesce(pp.tier, a.data ->> 'tier'), 'sub_id', sub, 'product', prod, 'event', t));
  else
    nd := nd || jsonb_build_object('pay', coalesce(a.data -> 'pay', '{}'::jsonb) || jsonb_build_object(
            'provider', 'dodo', 'sub_id', sub, 'event', t,
            'dodo_status', coalesce(d ->> 'status', replace(t, 'subscription.', ''))));
  end if;

  update kb_accounts set data = nd, updated = now() where u_norm = a.u_norm;
  insert into kb_payments (wh_id, pay_key, type, u_norm, sub_id, product, ok, note, body)
    values (p_id, k, t, a.u_norm, sub, prod, true, coalesce('until ' || til::text, 'status'), p_evt);
  return jsonb_build_object('ok', true, 'u', a.u_norm, 'until', til);
end $$;

-- the Edge Function calls this with the service-role key; nobody else may
revoke all on function public.kb_pay_apply(text, jsonb) from public, anon, authenticated;
grant execute on function public.kb_pay_apply(text, jsonb) to service_role;
notify pgrst, 'reload schema';
