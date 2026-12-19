create table if not exists public.wishes (
    id uuid primary key default gen_random_uuid(),
    author text not null default '' check (char_length(author) <= 24),
    category text not null check (category in ('self', 'work', 'life', 'love')),
    content text not null check (char_length(btrim(content)) between 1 and 240),
    created_at timestamptz not null default now()
);

create table if not exists public.wish_reactions (
    wish_id uuid not null references public.wishes(id) on delete cascade,
    visitor_id text not null check (char_length(visitor_id) between 1 and 80),
    created_at timestamptz not null default now(),
    primary key (wish_id, visitor_id)
);

alter table public.wishes enable row level security;
alter table public.wish_reactions enable row level security;

drop policy if exists "Public can read wishes" on public.wishes;
create policy "Public can read wishes"
    on public.wishes for select
    to anon, authenticated
    using (true);

drop policy if exists "Anyone can post wishes" on public.wishes;
create policy "Anyone can post wishes"
    on public.wishes for insert
    to anon, authenticated
    with check (true);

drop policy if exists "Public can read wish reactions" on public.wish_reactions;
create policy "Public can read wish reactions"
    on public.wish_reactions for select
    to anon, authenticated
    using (true);

drop policy if exists "Anyone can add a wish reaction" on public.wish_reactions;
create policy "Anyone can add a wish reaction"
    on public.wish_reactions for insert
    to anon, authenticated
    with check (true);

drop policy if exists "Anyone can remove a wish reaction" on public.wish_reactions;
create policy "Anyone can remove a wish reaction"
    on public.wish_reactions for delete
    to anon, authenticated
    using (true);

grant select, insert on public.wishes to anon, authenticated;
grant select, insert, delete on public.wish_reactions to anon, authenticated;

create or replace function public.get_wish_reaction_counts(p_visitor_id text)
returns table (
    wish_id uuid,
    reaction_count bigint,
    reacted_by_visitor boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
    select
        w.id,
        count(r.wish_id),
        coalesce(bool_or(r.visitor_id = p_visitor_id), false)
    from public.wishes as w
    left join public.wish_reactions as r on r.wish_id = w.id
    group by w.id
$$;

grant execute on function public.get_wish_reaction_counts(text) to anon, authenticated;

create table if not exists public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    role text not null default 'member' check (role in ('member', 'admin')),
    created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own profile"
    on public.profiles for select
    to authenticated
    using (auth.uid() = id);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.profiles
        where id = auth.uid() and role = 'admin'
    );
$$;

grant execute on function public.is_admin() to authenticated;
grant select on public.profiles to authenticated;
grant delete on public.wishes to authenticated;

drop policy if exists "Only admins can delete wishes" on public.wishes;
create policy "Only admins can delete wishes"
    on public.wishes for delete
    to authenticated
    using (public.is_admin());

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, role)
    values (new.id, 'member')
    on conflict (id) do nothing;
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_auth_user();

insert into public.profiles (id, role)
select id, 'member'
from auth.users
on conflict (id) do nothing;

-- Set an authenticated account as admin after creating it:
-- update public.profiles
-- set role = 'admin'
-- where id = (
--     select id from auth.users
--     where email = 'admin@example.com'
-- );

do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'wishes'
    ) then
        alter publication supabase_realtime add table public.wishes;
    end if;

    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'wish_reactions'
    ) then
        alter publication supabase_realtime add table public.wish_reactions;
    end if;
end
$$;
update public.profiles
set role = 'admin'
where id = (
    select id
    from auth.users
    where email = 'lou812169@gmail.com'
);
select u.email, p.role
from auth.users u
join public.profiles p on p.id = u.id;