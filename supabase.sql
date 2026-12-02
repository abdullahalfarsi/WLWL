-- ===========================================================
-- WLWL — قاعدة البيانات في Supabase
-- انسخ الملف كامل والصقه في: Supabase ← SQL Editor ← New query ← Run
-- تقدر تشغله أكثر من مرة بدون مشاكل
-- ===========================================================

-- 1) الملفات الشخصية
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  username    text not null check (username ~ '^[A-Za-z0-9._-]{1,30}$'),
  name        text not null default '',
  bio         text not null default '',
  photo       text not null default '' check (length(photo) < 100000),
  xp          bigint not null default 0,
  lvl         int    not null default 1,
  coins       bigint not null default 0,
  diamonds    bigint not null default 0,
  followers   int    not null default 0,
  following   int    not null default 0,
  verified    boolean not null default false,
  is_admin    boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists profiles_username_uq on public.profiles (lower(username));
create index if not exists profiles_xp_idx on public.profiles (xp desc);

alter table public.profiles enable row level security;
drop policy if exists "profiles read"   on public.profiles;
drop policy if exists "profiles insert" on public.profiles;
drop policy if exists "profiles update" on public.profiles;
create policy "profiles read"   on public.profiles for select using (true);
create policy "profiles insert" on public.profiles for insert with check (auth.uid() = id);
create policy "profiles update" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

-- ما يقدر المستخدم يغير التوثيق وعدد المتابعين بنفسه
create or replace function public.protect_profile() returns trigger language plpgsql as $$
begin
  -- المستخدم العادي (مو دوال السيرفر) ما يقدر يغير هالحقول
  if current_user in ('authenticated','anon') then
    if tg_op = 'INSERT' then
      new.verified := false; new.is_admin := false; new.followers := 0; new.following := 0;
    else
      new.verified := old.verified; new.is_admin := old.is_admin; new.followers := old.followers; new.following := old.following;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists protect_profile on public.profiles;
create trigger protect_profile before insert or update on public.profiles
  for each row execute function public.protect_profile();

-- للتحديث من نسخة قديمة
alter table public.profiles add column if not exists is_admin boolean not null default false;

-- 2) المتابعة
create table if not exists public.follows (
  follower   uuid not null references public.profiles(id) on delete cascade,
  followee   uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower, followee),
  check (follower <> followee)
);
alter table public.follows enable row level security;
drop policy if exists "follows read"   on public.follows;
drop policy if exists "follows insert" on public.follows;
drop policy if exists "follows delete" on public.follows;
create policy "follows read"   on public.follows for select using (true);
create policy "follows insert" on public.follows for insert with check (auth.uid() = follower);
create policy "follows delete" on public.follows for delete using (auth.uid() = follower);

create or replace function public.follow_counts() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    update profiles set followers = followers + 1 where id = new.followee;
    update profiles set following = following + 1 where id = new.follower;
  else
    update profiles set followers = greatest(followers - 1, 0) where id = old.followee;
    update profiles set following = greatest(following - 1, 0) where id = old.follower;
  end if;
  return null;
end $$;
drop trigger if exists follow_counts on public.follows;
create trigger follow_counts after insert or delete on public.follows
  for each row execute function public.follow_counts();

-- 3) البثوث المباشرة
create table if not exists public.lives (
  id         uuid primary key default gen_random_uuid(),
  host       uuid not null references public.profiles(id) on delete cascade,
  title      text not null default 'بث مباشر' check (length(title) <= 80),
  cat        text not null default 'دردشة',
  layout     text not null default 'seats' check (layout in ('seats','solo')),
  seat_n     int  not null default 8 check (seat_n between 1 and 12),
  started_at timestamptz not null default now(),
  alive_at   timestamptz not null default now(),
  ended_at   timestamptz
);
create index if not exists lives_active_idx on public.lives (alive_at desc) where ended_at is null;
alter table public.lives enable row level security;
drop policy if exists "lives read"   on public.lives;
drop policy if exists "lives insert" on public.lives;
drop policy if exists "lives update" on public.lives;
create policy "lives read"   on public.lives for select using (true);
create policy "lives insert" on public.lives for insert with check (auth.uid() = host);
create policy "lives update" on public.lives for update using (auth.uid() = host) with check (auth.uid() = host);

-- 4) الرسائل الخاصة
create table if not exists public.messages (
  id         bigint generated always as identity primary key,
  sender     uuid not null references public.profiles(id) on delete cascade,
  receiver   uuid not null references public.profiles(id) on delete cascade,
  body       text not null check (length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists messages_receiver_idx on public.messages (receiver, created_at);
alter table public.messages enable row level security;
drop policy if exists "messages read"   on public.messages;
drop policy if exists "messages insert" on public.messages;
create policy "messages read"   on public.messages for select using (auth.uid() in (sender, receiver));
create policy "messages insert" on public.messages for insert with check (auth.uid() = sender);

-- 5) حذف الحساب نهائياً (يحذف كل بياناته)
create or replace function public.delete_me() returns void language plpgsql security definer set search_path = public, auth as $$
begin
  delete from auth.users where id = auth.uid();
end $$;
revoke all on function public.delete_me() from public, anon;
grant execute on function public.delete_me() to authenticated;

-- 6) تفعيل التحديث المباشر للرسائل والمتابعات
do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.follows;
exception when duplicate_object then null; end $$;

-- 7) صلاحيات الوصول للجداول (الحماية الفعلية من سياسات RLS فوق)
grant usage on schema public to anon, authenticated;
grant select on public.profiles, public.follows, public.lives to anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, delete on public.follows to authenticated;
grant select, insert, update on public.lives to authenticated;
grant select, insert on public.messages to authenticated;
