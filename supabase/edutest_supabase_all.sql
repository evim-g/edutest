-- EduTest | EVIM team. Supabase SQL Editor'da bir marta ishga tushiriladi.
create table profiles (
  id uuid primary key references auth.users on delete cascade,
  role text not null check (role in ('admin','teacher','student')),
  login text unique not null, first_name text not null, last_name text not null,
  school text, subject text, grade int check (grade between 1 and 11), letter text,
  is_approved boolean not null default false
);
create table tests (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references profiles,
  title text not null, type text not null check (type in ('nazorat','mashq','sorov')),
  starts_at timestamptz, ends_at timestamptz, duration_min int check (duration_min > 0),
  classes text[] not null default '{}', all_classes boolean not null default false,
  allow_teachers boolean not null default false, published boolean not null default false,
  check (not published or (starts_at is not null and ends_at > starts_at and duration_min is not null))
);
create table questions (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references tests on delete cascade, ord int not null, body text not null,
  kind text not null check (kind in ('single','multi','open','survey')),
  score_mode text not null default 'max' check (score_mode in ('max','sum'))
);
-- Ochiq savolda qabul qilinadigan javoblar ham shu jadvalda saqlanadi
create table options (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references questions on delete cascade,
  body text not null, points numeric(6,2) not null default 0
);
create table attempts (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references tests on delete cascade, user_id uuid not null references profiles,
  attempt_no int not null, status text not null default 'active' check (status in ('active','blocked','finished')),
  violations int not null default 0, answers jsonb not null default '{}', score numeric(8,2),
  deadline timestamptz not null, unique (test_id, user_id, attempt_no)
);
create table notifications (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references profiles, attempt_id uuid not null references attempts on delete cascade,
  message text not null, resolved boolean not null default false, created_at timestamptz default now()
);
create table seasons (id serial primary key, started_at timestamptz not null default now(), ended_at timestamptz);
create table medals (user_id uuid references profiles, season_id int references seasons,
  place int check (place between 1 and 3), primary key (season_id, user_id));
insert into seasons default values;

-- Yangi foydalanuvchi profili (admin roli ro'yxatdan o'tish orqali berilmaydi)
create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
declare m jsonb := new.raw_user_meta_data;
begin
  insert into profiles(id, role, login, first_name, last_name, school, subject, grade, letter)
  values (new.id, case when m->>'role' = 'teacher' then 'teacher' else 'student' end,
    case when m->>'role' = 'teacher' then new.email else split_part(new.email,'@',1) end,
    m->>'first_name', m->>'last_name', m->>'school', m->>'subject', (m->>'grade')::int, upper(m->>'letter'));
  return new;
end $$;
create trigger on_signup after insert on auth.users for each row execute function handle_new_user();

create function my_role() returns text language sql stable security definer set search_path = public as
$$ select role from profiles where id = auth.uid() $$;
create function owns_test(t uuid) returns boolean language sql stable security definer set search_path = public as
$$ select exists(select 1 from tests x join profiles p on p.id = x.owner
   where x.id = t and x.owner = auth.uid() and p.is_approved) $$;
create function can_take(t uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from tests x, profiles p where x.id = t and p.id = auth.uid() and x.published and
    case p.role when 'student' then x.all_classes or p.grade || '-' || p.letter = any(x.classes)
    when 'teacher' then x.allow_teachers or x.type = 'sorov' else x.type = 'sorov' end) $$;

-- RLS. attempts jadvaliga siyosat yo'q: unga faqat quyidagi funksiyalar orqali kiriladi
alter table profiles enable row level security;
alter table tests enable row level security;
alter table questions enable row level security;
alter table options enable row level security;
alter table attempts enable row level security;
alter table notifications enable row level security;
alter table seasons enable row level security;
alter table medals enable row level security;
create policy p_read on profiles for select using (id = auth.uid() or my_role() = 'admin');
create policy p_admin on profiles for update using (my_role() = 'admin');
create policy t_read on tests for select using (owner = auth.uid() or my_role() = 'admin' or can_take(id));
create policy t_add on tests for insert with check (owner = auth.uid() and my_role() = 'teacher'
  and exists(select 1 from profiles where id = auth.uid() and is_approved));
create policy t_edit on tests for update using (owns_test(id)) with check (owner = auth.uid());
create policy t_del on tests for delete using (owns_test(id));
create policy q_all on questions for all using (owns_test(test_id)) with check (owns_test(test_id));
create policy o_all on options for all
  using (exists(select 1 from questions q where q.id = question_id and owns_test(q.test_id)))
  with check (exists(select 1 from questions q where q.id = question_id and owns_test(q.test_id)));
create policy n_read on notifications for select using (teacher_id = auth.uid());
create policy s_read on seasons for select using (auth.uid() is not null);
create policy m_read on medals for select using (auth.uid() is not null);

-- Baholash (faqat ichki)
create function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then lower(trim(o.body)) in (select lower(trim(x)) from jsonb_array_elements_text(sel) e, unnest(string_to_array(e,';')) x)
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, status = 'finished' where id = a;
end $$;
create function finalize_expired() returns void language sql security definer set search_path = public as $$
  select grade_attempt(a.id) from attempts a join tests t on t.id = a.test_id
  where a.status <> 'finished' and (t.ends_at <= now() or (a.status = 'active' and a.deadline <= now())) $$;

create function start_attempt(p_test uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t tests; a uuid; n int;
begin
  select * into t from tests where id = p_test;
  if not can_take(p_test) or now() not between t.starts_at and t.ends_at then raise exception 'Test siz uchun ochiq emas'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || p_test::text));
  perform finalize_expired();
  select id into a from attempts where test_id = p_test and user_id = auth.uid() and status <> 'finished';
  if a is not null then return a; end if;
  select count(*) into n from attempts where test_id = p_test and user_id = auth.uid();
  if n >= (case when t.type = 'mashq' then 5 else 1 end) then raise exception 'Urinishlar tugagan'; end if;
  insert into attempts(test_id, user_id, attempt_no, deadline)
  values (p_test, auth.uid(), n + 1, least(t.ends_at, now() + make_interval(mins => t.duration_min))) returning id into a;
  return a;
end $$;

-- Savollar balllarsiz qaytariladi
create function get_questions(p_attempt uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'kind', q.kind, 'options',
    case when q.kind = 'open' then '[]'::jsonb else
    (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body)) from options o where o.question_id = q.id) end) order by q.ord)
  from attempts a join questions q on q.test_id = a.test_id
  where a.id = p_attempt and a.user_id = auth.uid() and a.status = 'active' $$;

create function save_answers(p_attempt uuid, p_answers jsonb, p_finish boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  update attempts set answers = p_answers
  where id = p_attempt and user_id = auth.uid() and status = 'active' and now() <= deadline + interval '10 seconds';
  if found and p_finish then perform grade_attempt(p_attempt); end if;
end $$;

-- 3 marta ruxsat, 4-chiqishda bloklanadi
create function report_violation(p_attempt uuid) returns int language plpgsql security definer set search_path = public as $$
declare r attempts; t tests;
begin
  update attempts set violations = violations + 1
  where id = p_attempt and user_id = auth.uid() and status = 'active' returning * into r;
  if r.id is null then return null; end if;
  select * into t from tests where id = r.test_id;
  if r.violations > 3 and t.type <> 'sorov' then
    update attempts set status = 'blocked' where id = r.id;
    insert into notifications(teacher_id, attempt_id, message)
    select t.owner, r.id, p.first_name || ' ' || p.last_name || ': ' || t.title from profiles p where p.id = r.user_id;
  end if;
  return r.violations;
end $$;

create function resolve_block(p_attempt uuid, p_allow boolean) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; t tests;
begin
  select * into r from attempts where id = p_attempt and status = 'blocked' for update;
  select * into t from tests where id = r.test_id;
  if r.id is null or not owns_test(t.id) then raise exception 'Ruxsat yo''q'; end if;
  if p_allow and now() < t.ends_at then
    update attempts set status = 'active', violations = 0, answers = '{}',
      deadline = least(t.ends_at, now() + make_interval(mins => t.duration_min)) where id = r.id;
  else perform grade_attempt(r.id); end if;
  update notifications set resolved = true where attempt_id = r.id;
end $$;

-- Natijalar faqat tugash vaqtidan keyin, sinflar kesimida
create function test_results(p_test uuid) returns table(class text, full_name text, attempt_no int, score numeric, answers jsonb)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select p.grade || '-' || p.letter, p.first_name || ' ' || p.last_name, a.attempt_no, a.score,
    case when owns_test(t.id) then a.answers end
  from attempts a join tests t on t.id = a.test_id join profiles p on p.id = a.user_id
  where t.id = p_test and t.ends_at <= now() and (owns_test(t.id) or my_role() = 'admin' or a.user_id = auth.uid()
    or (t.type <> 'sorov' and can_take(t.id)))
  order by p.grade, p.letter, a.score desc;
end $$;

-- Reytinglar
create function student_rating() returns table(user_id uuid, full_name text, class text, points numeric, tests_count bigint, place bigint)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query
  select p.id, p.first_name || ' ' || p.last_name, p.grade || '-' || p.letter,
    coalesce(sum(x.score), 0), count(x.score), rank() over (order by coalesce(sum(x.score), 0) desc)
  from profiles p left join (
    select a.user_id, a.score from attempts a join tests t on t.id = a.test_id
    where a.attempt_no = 1 and t.type <> 'sorov' and t.ends_at <= now()
      and t.ends_at > (select started_at from seasons where ended_at is null)
  ) x on x.user_id = p.id
  where p.role = 'student' group by p.id order by 6;
end $$;

create function teacher_rating() returns table(full_name text, subject text, solvers bigint)
language sql security definer set search_path = public as $$
  select p.first_name || ' ' || p.last_name, p.subject, count(distinct a.user_id)
  from profiles p left join tests t on t.owner = p.id
  left join attempts a on a.test_id = t.id and a.status = 'finished'
  where p.role = 'teacher' and my_role() in ('teacher','admin') group by p.id order by 3 desc $$;

create function new_season() returns void language plpgsql security definer set search_path = public as $$
declare s int;
begin
  if my_role() is distinct from 'admin' then raise exception 'Faqat admin'; end if;
  select id into s from seasons where ended_at is null for update;
  insert into medals(user_id, season_id, place)
  select r.user_id, s, r.place from student_rating() r where r.place <= 3 and r.points > 0;
  update seasons set ended_at = now() where id = s;
  insert into seasons default values;
end $$;

revoke execute on function grade_attempt(uuid), finalize_expired() from public, anon, authenticated;

-- === 002_update.sql ===
-- schema.sql dan keyin ishga tushiriladi
create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    -- ko'p javobli: bitta xato variant -> 0 ball
    continue when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and sel ? o.id::text);
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then lower(trim(o.body)) in (select lower(trim(x)) from jsonb_array_elements_text(sel) e, unnest(string_to_array(e,';')) x)
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, status = 'finished' where id = a;
end $$;

-- O'qituvchi va admin darhol, o'quvchilar tugash vaqtidan keyin
create or replace function test_results(p_test uuid) returns table(class text, full_name text, attempt_no int, score numeric, answers jsonb)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select p.grade || '-' || p.letter, p.first_name || ' ' || p.last_name, a.attempt_no, a.score,
    case when owns_test(t.id) or my_role() = 'admin' or a.user_id = auth.uid() then a.answers end
  from attempts a join tests t on t.id = a.test_id join profiles p on p.id = a.user_id
  where t.id = p_test and (owns_test(t.id) or my_role() = 'admin'
    or (t.ends_at <= now() and (a.user_id = auth.uid() or (t.type <> 'sorov' and can_take(t.id)))))
  order by p.grade, p.letter, a.score desc nulls last;
end $$;

-- To'g'ri javoblar kaliti
create or replace function test_key(p_test uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'options',
    (select jsonb_agg(jsonb_build_object('body', o.body, 'points', o.points)) from options o where o.question_id = q.id)) order by q.ord)
  from questions q join tests t on t.id = q.test_id
  where t.id = p_test and (owns_test(t.id) or my_role() = 'admin' or (t.ends_at <= now() and
    (can_take(t.id) or exists(select 1 from attempts a where a.test_id = t.id and a.user_id = auth.uid())))) $$;

-- === 003_editor.sql ===
alter table profiles add column rejected boolean not null default false;
alter table options add column ord serial;
-- Testni bitta tranzaksiyada saqlash; urinish bo'lgach savollar o'zgarmaydi
create function save_test(p_id uuid, p_title text, p_type text, p_questions jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare t uuid := p_id; q jsonb; n bigint; qid uuid;
begin
  if not exists(select 1 from profiles where id = auth.uid() and role = 'teacher' and is_approved) then raise exception 'Admin tasdiqlashi kerak'; end if;
  if t is null then insert into tests(title, type) values (p_title, p_type) returning id into t;
  else
    if not owns_test(t) then raise exception 'Ruxsat yo''q'; end if;
    if exists(select 1 from attempts where test_id = t) then raise exception 'Test yechilgan, savollarni o''zgartirib bo''lmaydi'; end if;
    update tests set title = p_title, type = p_type where id = t;
    delete from questions where test_id = t;
  end if;
  for q, n in select * from jsonb_array_elements(p_questions) with ordinality loop
    insert into questions(test_id, ord, body, kind, score_mode) values (t, n, q->>'body', q->>'kind', q->>'score_mode') returning id into qid;
    insert into options(question_id, body, points)
    select qid, e->>'body', (e->>'points')::numeric from jsonb_array_elements(q->'options') with ordinality x(e, i) order by i;
  end loop;
  return t;
end $$;
create or replace function get_questions(p_attempt uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'kind', q.kind, 'options',
    case when q.kind = 'open' then '[]'::jsonb else
    (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body) order by o.ord) from options o where o.question_id = q.id) end) order by q.ord)
  from attempts a join questions q on q.test_id = a.test_id
  where a.id = p_attempt and a.user_id = auth.uid() and a.status = 'active' $$;

-- === 004_exam.sql ===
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

-- === 005_rating.sql ===
drop function teacher_rating();
create function teacher_rating() returns table(user_id uuid, full_name text, subject text, solvers bigint, place bigint)
language sql security definer set search_path = public as $$
  select p.id, p.first_name || ' ' || p.last_name, p.subject, count(distinct a.user_id),
    rank() over (order by count(distinct a.user_id) desc)
  from profiles p left join tests t on t.owner = p.id
  left join attempts a on a.test_id = t.id and a.status = 'finished'
  where p.role = 'teacher' and my_role() in ('teacher','admin') group by p.id order by 5 $$;

-- Har bir o'quvchining joriy oyda yechishi mumkin bo'lgan testlari soni
create function rating_totals() returns table(user_id uuid, total bigint)
language sql stable security definer set search_path = public as $$
  select p.id, count(t.id) from profiles p left join tests t on t.published and t.type <> 'sorov'
    and (t.all_classes or p.grade || '-' || p.letter = any(t.classes)) and t.ends_at <= now()
    and t.ends_at > (select started_at from seasons where ended_at is null)
  where p.role = 'student' and auth.uid() is not null group by p.id $$;

-- Shaxsiy statistika (faqat tugash vaqti o'tgan testlar)
create function my_stats() returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return (select jsonb_build_object('tests', count(distinct t.id), 'attempts', count(a.id),
      'points', coalesce(sum(a.score) filter (where a.attempt_no = 1 and t.type <> 'sorov'), 0))
    from attempts a join tests t on t.id = a.test_id where a.user_id = auth.uid() and t.ends_at <= now());
end $$;