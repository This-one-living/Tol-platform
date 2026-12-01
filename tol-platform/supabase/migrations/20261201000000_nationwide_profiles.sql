alter table public.profiles
  add column if not exists country text not null default 'Nigeria';

alter table public.profiles
  alter column state drop not null,
  alter column state drop default,
  alter column lga drop not null,
  alter column community drop not null,
  drop constraint if exists profiles_lga_fkey;

update public.profiles
   set country = 'Nigeria'
 where country is distinct from 'Nigeria';

drop function if exists public.get_my_profile();
create function public.get_my_profile()
returns table (
  full_name text,
  phone text,
  state text,
  lga text,
  community text,
  niche text,
  category text,
  other_niche text,
  interests jsonb,
  skills jsonb,
  avatar_url text
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select profile.full_name::text,
         profile.phone::text,
         profile.state::text,
         profile.lga::text,
         profile.community::text,
         profile.niche::text,
         profile.category::text,
         profile.other_niche::text,
         to_jsonb(profile.interests),
         to_jsonb(profile.skills),
         profile.avatar_url::text
    from public.profiles profile
   where profile.id = auth.uid();
$$;

create or replace function public.update_my_profile(profile_data jsonb)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
begin
  if current_user_id is null then
    raise exception 'You must be signed in to update your profile.';
  end if;

  if jsonb_typeof(profile_data) <> 'object' then
    raise exception 'Invalid profile data.';
  end if;

  if nullif(btrim(profile_data ->> 'full_name'), '') is null then
    raise exception 'Full name is required.';
  end if;

  if regexp_replace(coalesce(profile_data ->> 'phone', ''), '[[:space:]]', '', 'g')
     !~ '^(\+234|0)[789][0-9]{9}$' then
    raise exception 'Enter a valid Nigerian phone number.';
  end if;

  update public.profiles as profile
     set full_name = fields.full_name,
         phone = fields.phone,
         state = nullif(btrim(fields.state), ''),
         lga = nullif(btrim(fields.lga), ''),
         community = nullif(btrim(fields.community), ''),
         niche = fields.niche,
         category = fields.category,
         other_niche = fields.other_niche,
         interests = fields.interests,
         skills = fields.skills,
         avatar_url = fields.avatar_url
    from jsonb_populate_record(null::public.profiles, profile_data) as fields
   where profile.id = current_user_id;

  if not found then
    raise exception 'Your profile could not be found.';
  end if;
end;
$$;

revoke all on function public.get_my_profile() from public;
revoke all on function public.update_my_profile(jsonb) from public;
grant execute on function public.get_my_profile() to authenticated;
grant execute on function public.update_my_profile(jsonb) to authenticated;

drop function if exists public.search_discover_profiles(text, text, text);
create function public.search_discover_profiles(
  search_text text default '',
  niche_filter text default null,
  state_filter text default null
)
returns table (
  profile_id uuid,
  full_name text,
  niche text,
  category text,
  other_niche text,
  state text,
  lga text,
  community text,
  skills text[],
  network_status text
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with search_input as (
    select lower(btrim(coalesce(search_text, ''))) as term
  )
  select profile.id,
         coalesce(profile.full_name, 'TOL member')::text,
         profile.niche::text,
         profile.category::text,
         profile.other_niche::text,
         profile.state::text,
         profile.lga::text,
         profile.community::text,
         array(
           select jsonb_array_elements_text(coalesce(to_jsonb(profile.skills), '[]'::jsonb))
         ),
         coalesce((
           select case
             when request.status = 'accepted' then 'connected'
             when request.requester_id = auth.uid() then 'request_sent'
             else 'request_received'
           end
             from public.network_requests request
            where request.status in ('pending', 'accepted')
              and (
                (request.requester_id = auth.uid() and request.recipient_id = profile.id)
                or (request.requester_id = profile.id and request.recipient_id = auth.uid())
              )
            limit 1
         ), 'none')::text
    from public.profiles profile
    cross join search_input
   where auth.uid() is not null
     and profile.id <> auth.uid()
     and profile.status = 'active'
     and not public.is_blocked(auth.uid(), profile.id)
     and (niche_filter is null or profile.niche = niche_filter)
     and (state_filter is null or profile.state = state_filter)
     and (
       search_input.term = ''
       or strpos(lower(coalesce(profile.full_name, '')), search_input.term) > 0
       or strpos(lower(coalesce(profile.community, '')), search_input.term) > 0
       or strpos(lower(coalesce(profile.lga, '')), search_input.term) > 0
       or exists (
         select 1
           from jsonb_array_elements_text(coalesce(to_jsonb(profile.skills), '[]'::jsonb)) as skill_value(value)
          where strpos(lower(skill_value.value), search_input.term) > 0
       )
     )
   order by profile.full_name
   limit 100;
$$;

drop function if exists public.get_my_network_requests();
create function public.get_my_network_requests()
returns table (
  request_id uuid,
  requester_id uuid,
  full_name text,
  niche text,
  state text,
  lga text,
  community text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select request.id,
         profile.id,
         profile.full_name::text,
         profile.niche::text,
         profile.state::text,
         profile.lga::text,
         profile.community::text,
         request.created_at
    from public.network_requests request
    join public.profiles profile on profile.id = request.requester_id
   where auth.uid() is not null
     and request.recipient_id = auth.uid()
     and request.status = 'pending'
     and profile.status = 'active'
     and not public.is_blocked(auth.uid(), request.requester_id)
   order by request.created_at;
$$;

drop function if exists public.get_my_connections();
create function public.get_my_connections()
returns table (
  user_id uuid,
  full_name text,
  phone text,
  state text,
  lga text,
  community text,
  niche text,
  skills text[],
  interests text[]
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select profile.id,
         profile.full_name::text,
         nullif(profile.phone, '')::text,
         profile.state::text,
         profile.lga::text,
         profile.community::text,
         profile.niche::text,
         coalesce(profile.skills, array[]::text[]),
         coalesce(profile.interests, array[]::text[])
    from public.network_requests request
    join public.profiles profile
      on profile.id = case
        when request.requester_id = auth.uid() then request.recipient_id
        else request.requester_id
      end
   where auth.uid() is not null
     and request.status = 'accepted'
     and (request.requester_id = auth.uid() or request.recipient_id = auth.uid())
     and profile.status = 'active'
     and not public.is_blocked(auth.uid(), profile.id)
   order by profile.full_name;
$$;

revoke all on function public.search_discover_profiles(text, text, text) from public;
grant execute on function public.search_discover_profiles(text, text, text) to authenticated;
revoke all on function public.get_my_network_requests() from public;
grant execute on function public.get_my_network_requests() to authenticated;
revoke all on function public.get_my_connections() from public;
grant execute on function public.get_my_connections() to authenticated;

delete from public.builtin_groups
 where group_type = 'lga';

alter table public.builtin_groups
  drop constraint if exists builtin_groups_group_type_check;
alter table public.builtin_groups
  add constraint builtin_groups_group_type_check
  check (group_type in ('general', 'niche'));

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
  after insert or update of niche on public.profiles
  for each row execute function public.add_default_builtin_groups();

insert into public.builtin_group_memberships (group_id, user_id)
select builtin_group.id, profile.id
  from public.builtin_groups builtin_group
 cross join public.profiles profile
 where (builtin_group.group_type = 'general' and builtin_group.group_value = 'General')
    or (builtin_group.group_type = 'niche' and builtin_group.group_value = profile.niche)
on conflict do nothing;
