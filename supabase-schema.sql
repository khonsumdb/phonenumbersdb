-- ============================================================
-- Phone Numbers DB v2 - Supabase schema
-- Supabase > SQL Editor > New query > paste all > Run
-- Already applied to project ydxkjfupygwaxobnwfdf on 2026-12-30.
-- Safe to run more than once. It does not touch the old
-- comments / ratings tables (they just stay unused).
-- ============================================================

-- 1. TABLES --------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.numbers (
  id uuid primary key default gen_random_uuid(),
  raw text not null unique,                 -- digits only, e.g. 8005551234
  display text not null,                    -- pretty format, e.g. (800) 555-1234
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
alter table public.numbers add column if not exists created_by uuid default auth.uid();
alter table public.numbers drop constraint if exists numbers_raw_format;
alter table public.numbers add constraint numbers_raw_format
  check (raw ~ '^[0-9]{7,15}$') not valid;   -- applies to new rows only
alter table public.numbers drop constraint if exists numbers_display_len;
alter table public.numbers add constraint numbers_display_len
  check (char_length(display) <= 30) not valid;
alter table public.numbers drop constraint if exists numbers_display_matches;
alter table public.numbers add constraint numbers_display_matches
  check (regexp_replace(display, '[^0-9]', '', 'g') = raw and display ~ '^[0-9() +.-]+$') not valid;

-- A review = one user's description of a number (max 280 chars, like a tweet).
-- One review per user per number. up_count / down_count are kept in sync
-- by a trigger, so nobody can set them from the browser.
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  number_id uuid not null references public.numbers(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  description text not null check (char_length(btrim(description)) between 1 and 280),
  up_count integer not null default 0 check (up_count >= 0),
  down_count integer not null default 0 check (down_count >= 0),
  score integer generated always as (up_count - down_count) stored,
  created_at timestamptz not null default now(),
  unique (number_id, user_id)
);
create index if not exists reviews_number_score_idx on public.reviews (number_id, score desc, created_at desc);
create index if not exists reviews_user_idx on public.reviews (user_id);

-- One vote per user per review (primary key). value: 1 = thumbs up, -1 = thumbs down.
-- Retracting a vote = deleting the row. Switching = updating the row.
create table if not exists public.review_votes (
  review_id uuid not null references public.reviews(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  value smallint not null check (value in (1, -1)),
  created_at timestamptz not null default now(),
  primary key (review_id, user_id)
);
create index if not exists review_votes_user_idx on public.review_votes (user_id);

-- 2. FUNCTIONS + TRIGGERS ------------------------------------

-- Create a profile automatically when someone signs up
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, name)
  values (new.id, coalesce(nullif(left(btrim(new.raw_user_meta_data->>'name'), 40), ''), 'Member'))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Profiles for anyone who signed up before this script
insert into public.profiles (id, name)
select u.id, coalesce(nullif(left(btrim(u.raw_user_meta_data->>'name'), 40), ''), 'Member')
from auth.users u
on conflict (id) do nothing;

-- Keep reviews.up_count / down_count correct on vote insert, switch, or retract
create or replace function public.apply_vote()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('DELETE', 'UPDATE') then
    update public.reviews
       set up_count   = greatest(up_count   - (old.value = 1)::int, 0),
           down_count = greatest(down_count - (old.value = -1)::int, 0)
     where id = old.review_id;
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    update public.reviews
       set up_count   = up_count   + (new.value = 1)::int,
           down_count = down_count + (new.value = -1)::int
     where id = new.review_id;
  end if;
  return null;
end;
$$;

drop trigger if exists review_votes_apply on public.review_votes;
create trigger review_votes_apply
  after insert or update or delete on public.review_votes
  for each row execute function public.apply_vote();

-- These run only as triggers; nobody should call them through the API
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.apply_vote() from public, anon, authenticated;

-- 3. HOME PAGE VIEW (top reported numbers + vote totals) ------

drop view if exists public.number_stats;
create view public.number_stats with (security_invoker = true) as
select
  n.id,
  n.raw,
  n.display,
  n.created_at,
  count(r.id)::int                                   as review_count,
  coalesce(sum(r.up_count), 0)::int                  as up_total,
  coalesce(sum(r.down_count), 0)::int                as down_total,
  (array_agg(r.description order by r.score desc, r.created_at desc)
     filter (where r.id is not null))[1]             as top_description
from public.numbers n
left join public.reviews r on r.number_id = n.id
group by n.id;

-- 4. SECURITY (Row Level Security) ---------------------------

alter table public.profiles     enable row level security;
alter table public.numbers      enable row level security;
alter table public.reviews      enable row level security;
alter table public.review_votes enable row level security;

-- Start clean (removes the v1 policies too)
drop policy if exists "profiles_select"       on public.profiles;
drop policy if exists "profiles_update"       on public.profiles;
drop policy if exists "numbers_select"        on public.numbers;
drop policy if exists "numbers_insert"        on public.numbers;
drop policy if exists "reviews_select"        on public.reviews;
drop policy if exists "reviews_insert"        on public.reviews;
drop policy if exists "reviews_delete"        on public.reviews;
drop policy if exists "review_votes_select"   on public.review_votes;
drop policy if exists "review_votes_insert"   on public.review_votes;
drop policy if exists "review_votes_update"   on public.review_votes;
drop policy if exists "review_votes_delete"   on public.review_votes;

-- Anyone can read. Only logged-in members can add numbers or reviews.
create policy "profiles_select" on public.profiles for select using (true);
create policy "numbers_select"  on public.numbers  for select using (true);
create policy "reviews_select"  on public.reviews  for select using (true);

create policy "numbers_insert" on public.numbers
  for insert to authenticated
  with check (created_by = (select auth.uid()));

create policy "reviews_insert" on public.reviews
  for insert to authenticated
  with check (user_id = (select auth.uid()) and up_count = 0 and down_count = 0);

create policy "reviews_delete" on public.reviews
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- Votes: members only, each person sees only their own vote rows,
-- and you cannot vote on your own review.
create policy "review_votes_select" on public.review_votes
  for select to authenticated
  using (user_id = (select auth.uid()));

create policy "review_votes_insert" on public.review_votes
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and not exists (select 1 from public.reviews r where r.id = review_id and r.user_id = (select auth.uid()))
  );

create policy "review_votes_update" on public.review_votes
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and not exists (select 1 from public.reviews r where r.id = review_id and r.user_id = (select auth.uid()))
  );

create policy "review_votes_delete" on public.review_votes
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- 5. PERMISSIONS (minimum needed) ----------------------------

revoke all on public.profiles, public.numbers, public.reviews, public.review_votes, public.number_stats
  from anon, authenticated;

grant usage on schema public to anon, authenticated;
grant select on public.profiles, public.numbers, public.reviews, public.number_stats to anon, authenticated;
grant insert (raw, display) on public.numbers to authenticated;
grant insert (number_id, user_id, description) on public.reviews to authenticated;
grant delete on public.reviews to authenticated;
grant select, delete on public.review_votes to authenticated;
grant insert (review_id, user_id, value) on public.review_votes to authenticated;
grant update (value) on public.review_votes to authenticated;

-- Done.
