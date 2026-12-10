-- 共テ社会アプリ：アカウント・同期・ランキング用（Supabase の SQL Editor に貼って Run する）
-- 何度実行してもよい。記録の中身はブラウザ側で暗号化してから送るので、サーバーには読めない形で保存される。

create extension if not exists pgcrypto;

create table if not exists public.acc (
  id         text primary key check (id ~ '^u[0-9a-f]{40}$'),
  salt       text not null check (char_length(salt) between 16 and 64),
  ver        text not null check (ver ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now()
);

create table if not exists public.acc_data (
  id   text not null references public.acc(id) on delete cascade,
  subj text not null check (subj ~ '^[a-z0-9]{2,16}$'),
  iv   text not null check (char_length(iv) <= 64),
  ct   text not null check (char_length(ct) <= 4000000),
  t    timestamptz not null default now(),
  primary key (id, subj)
);

create table if not exists public.ranking (
  id   text not null references public.acc(id) on delete cascade,
  subj text not null check (subj ~ '^[a-z0-9]{2,16}$'),
  n    text not null check (char_length(n) between 2 and 24),
  sc   int not null default 0,   -- 予想点
  c    int not null default 0,   -- 正解数
  a    int not null default 0,   -- 解答数
  m    int not null default 0,   -- 定着数
  z    int not null default 0,   -- 図鑑
  zn   int not null default 0,   -- 図鑑の総数
  x    int not null default -1,  -- 今日の模試
  xd   text not null default '' check (char_length(xd) <= 12),  -- 今日の模試の日付
  cv   jsonb,                    -- 忘却曲線
  t    timestamptz not null default now(),
  primary key (id, subj),
  check (cv is null or pg_column_size(cv) < 300000)
);

alter table public.acc      enable row level security;
alter table public.acc_data enable row level security;
alter table public.ranking  enable row level security;

revoke all on public.acc, public.acc_data, public.ranking from anon, authenticated;
grant select on public.ranking to anon, authenticated;
drop policy if exists ranking_read on public.ranking;
create policy ranking_read on public.ranking for select to anon, authenticated using (true);

-- ユーザー名から id を作る（ブラウザ側と同じ計算）。名前のなりすましを防ぐのに使う。
create or replace function public.acc_name_id(p_n text) returns text
language sql immutable set search_path = public, extensions as $$
  select 'u' || substr(encode(extensions.digest(convert_to('kyote-acc:' || lower(btrim(normalize(p_n, NFKC))), 'UTF8'), 'sha256'), 'hex'), 1, 40)
$$;

create or replace function public.acc_ok(p_id text, p_ver text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from acc where id = p_id and ver = p_ver)
$$;

create or replace function public.acc_salt(p_id text) returns text
language sql stable security definer set search_path = public as $$
  select salt from acc where id = p_id
$$;

create or replace function public.acc_register(p_id text, p_salt text, p_ver text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  insert into acc(id, salt, ver) values (p_id, p_salt, p_ver) on conflict (id) do nothing;
  return found;
end $$;

-- 合言葉が違えば null。合っていれば {ok:true, iv, ct, t}（その科目の記録がまだなければ iv/ct は null）
create or replace function public.acc_load(p_id text, p_ver text, p_subj text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r acc_data;
begin
  if not acc_ok(p_id, p_ver) then return null; end if;
  select * into r from acc_data where id = p_id and subj = p_subj;
  return jsonb_build_object('ok', true, 'iv', r.iv, 'ct', r.ct, 't', r.t);
end $$;

create or replace function public.acc_save(p_id text, p_ver text, p_subj text, p_iv text, p_ct text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not acc_ok(p_id, p_ver) then return false; end if;
  insert into acc_data(id, subj, iv, ct, t) values (p_id, p_subj, p_iv, p_ct, now())
  on conflict (id, subj) do update set iv = excluded.iv, ct = excluded.ct, t = now();
  return true;
end $$;

create or replace function public.rank_set(p_id text, p_ver text, p_subj text, p_n text,
  p_sc int, p_c int, p_a int, p_m int, p_z int, p_zn int, p_x int, p_xd text, p_cv jsonb, p_show boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not acc_ok(p_id, p_ver) then return false; end if;
  if not p_show then delete from ranking where id = p_id and subj = p_subj; return true; end if;
  if acc_name_id(p_n) <> p_id then return false; end if;
  insert into ranking(id, subj, n, sc, c, a, m, z, zn, x, xd, cv, t)
  values (p_id, p_subj, btrim(p_n), greatest(0, least(p_sc, 100)), greatest(p_c, 0), greatest(p_a, 0), greatest(p_m, 0),
          greatest(p_z, 0), greatest(p_zn, 0), greatest(-1, least(p_x, 100)), left(coalesce(p_xd, ''), 12), p_cv, now())
  on conflict (id, subj) do update set n = excluded.n, sc = excluded.sc, c = excluded.c, a = excluded.a, m = excluded.m,
    z = excluded.z, zn = excluded.zn, x = excluded.x, xd = excluded.xd, cv = excluded.cv, t = now();
  return true;
end $$;

-- アカウントを消す（合言葉が必要）
create or replace function public.acc_delete(p_id text, p_ver text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not acc_ok(p_id, p_ver) then return false; end if;
  delete from acc where id = p_id;
  return true;
end $$;

revoke all on function public.acc_ok(text, text) from public, anon, authenticated;
grant execute on function public.acc_name_id(text) to anon, authenticated;
grant execute on function public.acc_salt(text) to anon, authenticated;
grant execute on function public.acc_register(text, text, text) to anon, authenticated;
grant execute on function public.acc_load(text, text, text) to anon, authenticated;
grant execute on function public.acc_save(text, text, text, text, text) to anon, authenticated;
grant execute on function public.rank_set(text, text, text, text, int, int, int, int, int, int, int, text, jsonb, boolean) to anon, authenticated;
grant execute on function public.acc_delete(text, text) to anon, authenticated;
