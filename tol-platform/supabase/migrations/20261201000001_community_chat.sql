create table if not exists public.community_chat_messages (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.builtin_groups(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists community_chat_messages_group_created_idx
  on public.community_chat_messages (group_id, created_at desc);

alter table public.community_chat_messages enable row level security;

drop policy if exists "Community members can read chat messages" on public.community_chat_messages;
create policy "Community members can read chat messages"
  on public.community_chat_messages for select to authenticated
  using (
    exists (
      select 1
        from public.builtin_group_memberships membership
       where membership.group_id = community_chat_messages.group_id
         and membership.user_id = auth.uid()
    )
  );

grant select on public.community_chat_messages to authenticated;
revoke insert, update, delete on public.community_chat_messages from anon, authenticated;

create or replace function public.list_community_chat_messages(
  target_group_id uuid,
  result_limit int default 100
)
returns table (
  id uuid,
  group_id uuid,
  sender_id uuid,
  sender_name text,
  body text,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'You must be signed in to view community chat.';
  end if;

  if not exists (
    select 1
      from public.builtin_group_memberships membership
     where membership.group_id = target_group_id
       and membership.user_id = auth.uid()
  ) then
    raise exception 'Join this community to view its chat.';
  end if;

  return query
  with recent_messages as (
    select message.id,
           message.group_id,
           message.sender_id,
           coalesce(profile.full_name, 'TOL member')::text as sender_name,
           message.body,
           message.created_at
      from public.community_chat_messages message
      join public.profiles profile on profile.id = message.sender_id
     where message.group_id = target_group_id
     order by message.created_at desc, message.id desc
     limit least(greatest(coalesce(result_limit, 100), 1), 200)
  )
  select recent_messages.id,
         recent_messages.group_id,
         recent_messages.sender_id,
         recent_messages.sender_name,
         recent_messages.body,
         recent_messages.created_at
    from recent_messages
   order by recent_messages.created_at, recent_messages.id;
end;
$$;

create or replace function public.send_community_chat_message(
  target_group_id uuid,
  message_body text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
  message_id uuid;
begin
  if current_user_id is null then
    raise exception 'You must be signed in to send a community message.';
  end if;

  if nullif(btrim(message_body), '') is null
     or char_length(btrim(message_body)) > 2000 then
    raise exception 'Community messages must be between 1 and 2000 characters.';
  end if;

  if not exists (
    select 1
      from public.builtin_group_memberships membership
      join public.profiles profile on profile.id = membership.user_id
     where membership.group_id = target_group_id
       and membership.user_id = current_user_id
       and profile.status = 'active'
  ) then
    raise exception 'Join this community to send messages.';
  end if;

  insert into public.community_chat_messages (group_id, sender_id, body)
  values (target_group_id, current_user_id, btrim(message_body))
  returning id into message_id;

  return message_id;
end;
$$;

revoke all on function public.list_community_chat_messages(uuid, int) from public, anon;
revoke all on function public.send_community_chat_message(uuid, text) from public, anon;
grant execute on function public.list_community_chat_messages(uuid, int) to authenticated;
grant execute on function public.send_community_chat_message(uuid, text) to authenticated;

do $$
begin
  if not exists (
    select 1
      from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'community_chat_messages'
  ) then
    alter publication supabase_realtime add table public.community_chat_messages;
  end if;
end;
$$;
