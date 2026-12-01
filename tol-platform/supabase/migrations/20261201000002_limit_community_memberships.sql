with ranked_niche_memberships as (
  select membership.user_id,
         membership.group_id,
         row_number() over (
           partition by membership.user_id
           order by
             case when builtin_group.group_value = profile.niche then 0 else 1 end,
             membership.joined_at,
             membership.group_id
         ) as membership_rank
    from public.builtin_group_memberships membership
    join public.builtin_groups builtin_group on builtin_group.id = membership.group_id
    join public.profiles profile on profile.id = membership.user_id
   where builtin_group.group_type = 'niche'
)
delete from public.builtin_group_memberships membership
 using ranked_niche_memberships ranked
 where membership.user_id = ranked.user_id
   and membership.group_id = ranked.group_id
   and ranked.membership_rank > 1;

insert into public.builtin_group_memberships (group_id, user_id)
select builtin_group.id, profile.id
  from public.builtin_groups builtin_group
 cross join public.profiles profile
 where builtin_group.group_type = 'general'
   and builtin_group.group_value = 'General'
on conflict do nothing;

insert into public.builtin_group_memberships (group_id, user_id)
select builtin_group.id, profile.id
  from public.builtin_groups builtin_group
 cross join public.profiles profile
 where builtin_group.group_type = 'niche'
   and builtin_group.group_value = profile.niche
   and not exists (
     select 1
       from public.builtin_group_memberships membership
       join public.builtin_groups joined_group on joined_group.id = membership.group_id
      where membership.user_id = profile.id
        and joined_group.group_type = 'niche'
   )
on conflict do nothing;

create or replace function public.add_default_builtin_groups()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.builtin_group_memberships (group_id, user_id)
  select builtin_group.id, new.id
    from public.builtin_groups builtin_group
   where (builtin_group.group_type = 'general' and builtin_group.group_value = 'General')
      or (builtin_group.group_type = 'niche' and builtin_group.group_value = new.niche)
  on conflict do nothing;
  return new;
end;
$$;

drop trigger if exists profiles_add_default_builtin_groups on public.profiles;
create trigger profiles_add_default_builtin_groups
  after insert on public.profiles
  for each row execute function public.add_default_builtin_groups();

create or replace function public.join_builtin_group(target_group_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
  group_record public.builtin_groups%rowtype;
begin
  if current_user_id is null then
    raise exception 'You must be signed in to join a community.';
  end if;

  select *
    into group_record
    from public.builtin_groups
   where id = target_group_id;

  if not found then
    raise exception 'That community could not be found.';
  end if;

  perform 1
    from public.profiles
   where id = current_user_id
     and status = 'active'
   for update;

  if not found then
    raise exception 'An active profile is required to join a community.';
  end if;

  if exists (
    select 1
      from public.builtin_group_memberships membership
     where membership.group_id = target_group_id
       and membership.user_id = current_user_id
  ) then
    return;
  end if;

  if group_record.group_type = 'general' then
    insert into public.builtin_group_memberships (group_id, user_id)
    values (target_group_id, current_user_id)
    on conflict do nothing;
    return;
  end if;

  if group_record.group_type <> 'niche' then
    raise exception 'This community type is not available for membership.';
  end if;

  if exists (
    select 1
      from public.builtin_group_memberships membership
      join public.builtin_groups joined_group on joined_group.id = membership.group_id
     where membership.user_id = current_user_id
       and joined_group.group_type = 'niche'
  ) then
    raise exception 'You can belong to General and one other community. Leave your current community before joining another.';
  end if;

  insert into public.builtin_group_memberships (group_id, user_id)
  values (target_group_id, current_user_id)
  on conflict do nothing;
end;
$$;

revoke all on function public.add_default_builtin_groups() from public, anon, authenticated;
revoke all on function public.join_builtin_group(uuid) from public, anon;
grant execute on function public.join_builtin_group(uuid) to authenticated;
