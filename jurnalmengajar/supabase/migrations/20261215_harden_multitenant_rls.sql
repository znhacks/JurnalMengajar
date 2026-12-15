-- Tenant isolation hardening. Resolve duplicate candidates before re-running.
create schema if not exists private;

create or replace function private.current_user_school_ids()
returns setof uuid language plpgsql security definer stable
set search_path = public, pg_temp
as $$
begin
  if to_regclass('public.user_schools') is not null then
    return query execute 'select school_id from public.user_schools where user_id=$1 and (status is null or lower(status) in (''active'',''approved''))' using (select auth.uid());
  end if;
  if to_regclass('public.school_memberships') is not null then
    return query execute 'select school_id from public.school_memberships where user_id=$1 and (status is null or lower(status) in (''active'',''approved''))' using (select auth.uid());
  end if;
  if to_regclass('public.users') is not null then
    return query execute 'select school_id from public.users where id=$1 and school_id is not null' using (select auth.uid());
  end if;
end;
$$;

create or replace function private.is_school_admin(target_school_id uuid)
returns boolean language plpgsql security definer stable
set search_path = public, pg_temp
as $$
declare allowed boolean := false;
begin
  if target_school_id is null or (select auth.uid()) is null then return false; end if;
  if to_regclass('public.user_schools') is not null then
    execute 'select exists (select 1 from public.user_schools where user_id=$1 and school_id=$2 and lower(coalesce(role,'''')) in (''admin'',''school_admin'',''superadmin'') and (status is null or lower(status) in (''active'',''approved'')))' into allowed using (select auth.uid()), target_school_id;
  elsif to_regclass('public.school_memberships') is not null then
    execute 'select exists (select 1 from public.school_memberships where user_id=$1 and school_id=$2 and lower(coalesce(role,'''')) in (''admin'',''school_admin'',''superadmin'') and (status is null or lower(status) in (''active'',''approved'')))' into allowed using (select auth.uid()), target_school_id;
  elsif to_regclass('public.users') is not null then
    execute 'select exists (select 1 from public.users where id=$1 and school_id=$2 and lower(coalesce(role,'''')) in (''admin'',''school_admin'',''superadmin''))' into allowed using (select auth.uid()), target_school_id;
  end if;
  return coalesce(allowed, false);
end;
$$;

revoke all on function private.current_user_school_ids() from public;
revoke all on function private.is_school_admin(uuid) from public;
grant usage on schema private to authenticated;
grant execute on function private.current_user_school_ids() to authenticated;
grant execute on function private.is_school_admin(uuid) to authenticated;

do $$
declare t text; pol record;
begin
  foreach t in array array['journals','students','classes','schedules','warning_letters','periods','settings','school_holidays','lesson_hours','subjects','student_academic_histories'] loop
    if to_regclass('public.' || t) is not null and exists (select 1 from information_schema.columns where table_schema='public' and table_name=t and column_name='school_id') then
      execute format('alter table public.%I enable row level security', t);
      for pol in select policyname from pg_policies where schemaname='public' and tablename=t loop
        execute format('drop policy if exists %I on public.%I', pol.policyname, t);
      end loop;
      execute format('create policy %I on public.%I for all to authenticated using (school_id in (select private.current_user_school_ids()) or private.is_school_admin(school_id)) with check (school_id in (select private.current_user_school_ids()) or private.is_school_admin(school_id))', 'tenant isolation '||t, t);
    end if;
  end loop;
end $$;

do $$
declare t text; pol record;
begin
  foreach t in array array['user_schools','school_memberships'] loop
    if to_regclass('public.' || t) is not null then
      execute format('alter table public.%I enable row level security', t);
      for pol in select policyname from pg_policies where schemaname='public' and tablename=t loop
        execute format('drop policy if exists %I on public.%I', pol.policyname, t);
      end loop;
      execute format('create policy %I on public.%I for select to authenticated using (user_id = (select auth.uid()) or private.is_school_admin(school_id))', 'membership select '||t, t);
      execute format('create policy %I on public.%I for insert to authenticated with check (private.is_school_admin(school_id) or (user_id = (select auth.uid()) and lower(coalesce(role, ''guru'')) in (''guru'', ''pending_guru'') and lower(coalesce(status, ''pending'')) = ''pending''))', 'membership insert '||t, t);
      execute format('create policy %I on public.%I for update to authenticated using (private.is_school_admin(school_id)) with check (private.is_school_admin(school_id))', 'membership update '||t, t);
      execute format('create policy %I on public.%I for delete to authenticated using (private.is_school_admin(school_id))', 'membership delete '||t, t);
    end if;
  end loop;
end $$;

-- Never trust signup metadata for authorization.
do $$
begin
  if to_regclass('public.users') is not null then
    execute $fn$
      create or replace function public.handle_new_user()
      returns trigger language plpgsql security definer
      set search_path = public, pg_temp as $body$
      begin
        insert into public.users (id, email, full_name, role)
        values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)), 'pending_guru')
        on conflict (id) do update set email = excluded.email, full_name = excluded.full_name;
        return new;
      end;
      $body$;
    $fn$;
  end if;
end $$;

-- Audit duplicates without deleting data. Resolve candidates, then re-run.
create table if not exists public.journal_duplicate_candidates (schedule_id uuid not null, journal_date date not null, row_count bigint not null, detected_at timestamptz not null default now(), primary key (schedule_id, journal_date));
do $$
declare n bigint;
begin
  if to_regclass('public.journals') is null then return; end if;
  insert into public.journal_duplicate_candidates(schedule_id, journal_date, row_count)
  select schedule_id, date, count(*) from public.journals where schedule_id is not null and date is not null group by schedule_id, date having count(*) > 1
  on conflict (schedule_id, journal_date) do update set row_count=excluded.row_count, detected_at=now();
  select count(*) into n from public.journal_duplicate_candidates;
  if n = 0 then execute 'create unique index if not exists journals_schedule_date_unique on public.journals(schedule_id, date)';
  else raise notice 'Unique index skipped: % duplicate groups require manual review', n; end if;
end $$;
