-- TOL migration 007: award TOL Coins for social-feed participation.
-- Run after migration 006.

alter table public.token_ledger
  add column social_reward_type text,
  add column social_reward_id uuid;

alter table public.token_ledger
  drop constraint if exists token_ledger_earn_source_check;
alter table public.token_ledger
  add constraint token_ledger_earn_source_check
  check (
    (entry_type = 'earn' and amount > 0
      and num_nonnulls(minute_bucket, daily_reward_date, social_reward_type) = 1
      and (
        (social_reward_type is null and social_reward_id is null)
        or (social_reward_type in ('post', 'like', 'comment', 'share') and social_reward_id is not null)
      ))
    or (entry_type <> 'earn' and daily_reward_date is null
      and social_reward_type is null and social_reward_id is null)
  );

create unique index token_social_reward_once
  on public.token_ledger (user_id, social_reward_type, social_reward_id)
  where social_reward_type is not null;

insert into public.platform_settings (key, value, note) values
  ('social_post_reward', 1, 'TOL Coins earned for creating a social post'),
  ('social_like_reward', 0.1, 'TOL Coins earned for liking a social post'),
  ('social_comment_reward', 0.2, 'TOL Coins earned for commenting on a social post'),
  ('social_share_reward', 0.1, 'TOL Coins earned for sharing a social post')
on conflict (key) do nothing;

create or replace function public.award_social_token_reward()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  row_data jsonb;
  reward_user uuid;
  reward_id uuid;
  post_id uuid;
  post_author uuid;
  reward_type text;
  reward_amount numeric;
begin
  row_data := to_jsonb(new);

  if tg_table_name = 'social_feed_posts' then
    reward_type := 'post';
    reward_user := nullif(row_data->>'author_id', '')::uuid;
    reward_id := nullif(row_data->>'id', '')::uuid;
  elsif tg_table_name = 'social_feed_comments' then
    reward_type := 'comment';
    reward_user := nullif(row_data->>'author_id', '')::uuid;
    reward_id := nullif(row_data->>'id', '')::uuid;
    post_id := nullif(row_data->>'post_id', '')::uuid;
  elsif tg_table_name = 'social_feed_likes' then
    reward_type := 'like';
    reward_user := nullif(row_data->>'user_id', '')::uuid;
    reward_id := nullif(row_data->>'post_id', '')::uuid;
    post_id := reward_id;
  elsif tg_table_name = 'social_feed_shares' then
    reward_type := 'share';
    reward_user := nullif(row_data->>'user_id', '')::uuid;
    reward_id := nullif(row_data->>'post_id', '')::uuid;
    post_id := reward_id;
  else
    raise exception 'Unsupported social reward source';
  end if;

  if reward_user is null or reward_id is null
     or not exists (select 1 from public.profiles where id = reward_user and status = 'active') then
    return new;
  end if;

  if post_id is not null then
    select p.author_id into post_author
      from public.social_feed_posts p
     where p.id = post_id and p.removed_at is null;
    if post_author is null or post_author = reward_user
       or public.is_blocked(reward_user, post_author) then
      return new;
    end if;
  end if;

  reward_amount := public.setting('social_' || reward_type || '_reward');
  if reward_amount is null or reward_amount <= 0 then
    raise exception 'Social reward setting is missing or invalid';
  end if;

  insert into public.token_ledger (
    user_id, entry_type, amount, social_reward_type, social_reward_id, reason
  ) values (
    reward_user, 'earn', reward_amount, reward_type, reward_id,
    'Social ' || reward_type || ' reward'
  )
  on conflict (user_id, social_reward_type, social_reward_id)
    where social_reward_type is not null do nothing;

  return new;
end $$;

create trigger social_feed_post_reward
  after insert on public.social_feed_posts
  for each row execute function public.award_social_token_reward();
create trigger social_feed_comment_reward
  after insert on public.social_feed_comments
  for each row execute function public.award_social_token_reward();
create trigger social_feed_like_reward
  after insert on public.social_feed_likes
  for each row execute function public.award_social_token_reward();
create trigger social_feed_share_reward
  after insert on public.social_feed_shares
  for each row execute function public.award_social_token_reward();

revoke all on function public.award_social_token_reward() from public, anon, authenticated;

drop function if exists public.my_token_summary();
create function public.my_token_summary()
returns table (
  balance numeric, earned_today_minutes int, per_minute numeric,
  naira_per_token numeric, daily_cap_minutes int, social_earnings_today numeric,
  social_post_reward numeric, social_like_reward numeric,
  social_comment_reward numeric, social_share_reward numeric,
  redemption_status text
)
language sql stable security definer set search_path = public as $$
  select p.token_balance,
         (select count(*)::int from public.token_ledger l
           where l.user_id = p.id and l.entry_type = 'earn' and l.minute_bucket is not null
             and (l.minute_bucket at time zone 'Africa/Lagos')::date =
                 (now() at time zone 'Africa/Lagos')::date),
         public.setting('token_per_minute'), public.setting('naira_per_token'),
         public.setting('token_daily_minute_cap')::int,
         coalesce((select sum(l.amount) from public.token_ledger l
                    where l.user_id = p.id and l.social_reward_type is not null
                      and (l.created_at at time zone 'Africa/Lagos')::date =
                          (now() at time zone 'Africa/Lagos')::date), 0),
         public.setting('social_post_reward'), public.setting('social_like_reward'),
         public.setting('social_comment_reward'), public.setting('social_share_reward'),
         'coming_soon'
    from public.profiles p where p.id = auth.uid();
$$;
revoke all on function public.my_token_summary() from public, anon;
grant execute on function public.my_token_summary() to authenticated;
