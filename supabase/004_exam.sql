alter table attempts add column opened boolean not null default false;
-- Ruxsat berilganda "ochilgan" belgisi tozalanadi
create function reset_opened() returns trigger language plpgsql as $$
begin if old.status = 'blocked' and new.status = 'active' then new.opened := false; end if; return new; end $$;
create trigger on_unblock before update on attempts for each row execute function reset_opened();

-- Sahifani yangilab/yopib qayta ochish ham bitta chiqish hisoblanadi
create function open_attempt(p_attempt uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from attempts a join tests t on t.id = a.test_id
    where a.id = p_attempt and a.user_id = auth.uid() and a.opened and t.type <> 'sorov')
  then perform report_violation(p_attempt); end if;
  update attempts set opened = true where id = p_attempt and user_id = auth.uid();
end $$;

create function attempt_state(p_attempt uuid) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return (select jsonb_build_object('status', status, 'violations', violations, 'answers', answers,
    'left', greatest(0, extract(epoch from deadline - now())::int)) from attempts where id = p_attempt and user_id = auth.uid());
end $$;

create function available_tests() returns table(id uuid, title text, type text, ends_at timestamptz, is_open boolean, used bigint, max_used int, pending boolean)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select t.id, t.title, t.type, t.ends_at, now() <= t.ends_at, count(a.id),
    case when t.type = 'mashq' then 5 else 1 end, coalesce(bool_or(a.status <> 'finished'), false)
  from tests t left join attempts a on a.test_id = t.id and a.user_id = auth.uid()
  where can_take(t.id) and t.starts_at <= now() group by t.id order by t.ends_at desc;
end $$;
