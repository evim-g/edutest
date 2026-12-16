-- EduTest | EVIM team. YANGI baza uchun: schema.sql + 002 … 012 birlashtirilgan (SQL Editor'da bir marta ishga tushiriladi).
-- Mavjud bazada faqat yangi migratsiya (hozir 012_admin_mashq.sql) ishga tushiriladi.

-- === schema.sql ===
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

-- === 006_my_results.sql ===
-- O'quvchining shaxsiy natijalari. Kalit va ball faqat muddat tugagach qaytadi.
-- Savol bali grade_attempt bilan bir xil hisoblanadi (uni o'zgartirsangiz, buni ham o'zgartiring).
create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.ends_at <= now() then a.score end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case
            when q.kind = 'single' and jsonb_array_length(coalesce(a.answers -> q.id::text, '[]')) > 1 then 0
            when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0
              and coalesce(a.answers -> q.id::text, '[]') ? o.id::text) then 0
            else coalesce((
              select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end
              from options o where o.question_id = q.id and case when q.kind = 'open'
                then lower(trim(o.body)) in (select lower(trim(x))
                  from jsonb_array_elements_text(coalesce(a.answers -> q.id::text, '[]')) e,
                  unnest(string_to_array(e, ';')) x)
                else coalesce(a.answers -> q.id::text, '[]') ? o.id::text end), 0)
            end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by q.ord)
        from questions q where q.test_id = t.id) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;
revoke execute on function my_results() from public, anon;
grant execute on function my_results() to authenticated;

-- === 007_variant.sql ===
-- Bir variantdagi savollar soni + savol va javoblarni aralashtirish
alter table tests add column if not exists per_variant int check (per_variant is null or per_variant > 0);
alter table attempts add column if not exists qids uuid[];

-- Urinish boshlanganda tasodifiy savollar tanlanadi va tartibi saqlanadi
create or replace function start_attempt(p_test uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t tests; a uuid; n int; qs uuid[];
begin
  select * into t from tests where id = p_test;
  if not can_take(p_test) or now() not between t.starts_at and t.ends_at then raise exception 'Test siz uchun ochiq emas'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || p_test::text));
  perform finalize_expired();
  select id into a from attempts where test_id = p_test and user_id = auth.uid() and status <> 'finished';
  if a is not null then return a; end if;
  select count(*) into n from attempts where test_id = p_test and user_id = auth.uid();
  if n >= (case when t.type = 'mashq' then 5 else 1 end) then raise exception 'Urinishlar tugagan'; end if;
  select array_agg(id order by random()) into qs from
    (select id from questions where test_id = p_test order by random() limit coalesce(t.per_variant, 100000)) s;
  insert into attempts(test_id, user_id, attempt_no, deadline, qids)
  values (p_test, auth.uid(), n + 1, least(t.ends_at, now() + make_interval(mins => t.duration_min)), qs) returning id into a;
  return a;
end $$;

-- Savollar urinishdagi tartibda, javoblar har urinish uchun o'zgarmas tasodifiy tartibda
create or replace function get_questions(p_attempt uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'kind', q.kind, 'options',
    case when q.kind = 'open' then '[]'::jsonb else
    (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body) order by md5(a.id::text || o.id::text))
       from options o where o.question_id = q.id) end) order by coalesce(array_position(a.qids, q.id), q.ord))
  from attempts a join questions q on q.test_id = a.test_id and (a.qids is null or q.id = any(a.qids))
  where a.id = p_attempt and a.user_id = auth.uid() and a.status = 'active' $$;

-- Faqat o'quvchiga berilgan savollar baholanadi (ball hisoblash mantig'i o'zgarmagan)
create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id and (r.qids is null or id = any(r.qids)) loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    continue when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and sel ? o.id::text);
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then lower(trim(o.body)) in (select lower(trim(x)) from jsonb_array_elements_text(sel) e, unnest(string_to_array(e,';')) x)
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, status = 'finished' where id = a;
end $$;

-- Mening natijalarim: faqat o'quvchiga berilgan savollar
create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.ends_at <= now() then a.score end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case
            when q.kind = 'single' and jsonb_array_length(coalesce(a.answers -> q.id::text, '[]')) > 1 then 0
            when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0
              and coalesce(a.answers -> q.id::text, '[]') ? o.id::text) then 0
            else coalesce((
              select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end
              from options o where o.question_id = q.id and case when q.kind = 'open'
                then lower(trim(o.body)) in (select lower(trim(x))
                  from jsonb_array_elements_text(coalesce(a.answers -> q.id::text, '[]')) e,
                  unnest(string_to_array(e, ';')) x)
                else coalesce(a.answers -> q.id::text, '[]') ? o.id::text end), 0)
            end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;
revoke execute on function my_results() from public, anon;
grant execute on function my_results() to authenticated;

-- === 008_tuzatish.sql ===
-- Tuzatish: ochiq savolda o'quvchi javobini ';' bilan bo'lib ko'p variant yozib ball olish yopildi.
-- Qabul qilinadigan javoblar (o'qituvchi "qabul: a; b" yozadi) alohida variant sifatida saqlanadi, shuning uchun ular ishlashda davom etadi.
create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id and (r.qids is null or id = any(r.qids)) loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    continue when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and sel ? o.id::text);
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then lower(trim(o.body)) in (select lower(trim(e)) from jsonb_array_elements_text(sel) e)
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, status = 'finished' where id = a;
end $$;

create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.ends_at <= now() then a.score end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case
            when q.kind = 'single' and jsonb_array_length(coalesce(a.answers -> q.id::text, '[]')) > 1 then 0
            when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0
              and coalesce(a.answers -> q.id::text, '[]') ? o.id::text) then 0
            else coalesce((
              select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end
              from options o where o.question_id = q.id and case when q.kind = 'open'
                then lower(trim(o.body)) in (select lower(trim(e))
                  from jsonb_array_elements_text(coalesce(a.answers -> q.id::text, '[]')) e)
                else coalesce(a.answers -> q.id::text, '[]') ? o.id::text end), 0)
            end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;

-- Tezlik uchun indekslar
create index if not exists attempts_unfinished on attempts(test_id) where status <> 'finished';
create index if not exists attempts_user on attempts(user_id);

-- === 009_javob_tozalash.sql ===
-- Ochiq savol javoblarini solishtirishdan oldin tozalash:
-- kichik harfga o'tkaziladi; bo'shliq, tirnoq/apostrof (' " ` ‘ ’ ʻ), teskari chiziq va boshqa tinish belgilari olib tashlanadi.
-- Vergul ortiqcha hisoblanmaydi (qoladi). Raqamlar orasidagi nuqta (3.5) va son boshidagi minus (-5) saqlanadi.
-- O'quvchi javobi bitta javob sifatida qabul qilinadi.
create or replace function norm_answer(t text) returns text language sql immutable as $$
  select case when s ~ '^-[0-9]' then '-' || replace(substr(s, 2), '-', '') else replace(s, '-', '') end
  from (
    select regexp_replace(
      translate(translate(lower(coalesce(t, '')), '−', '-'),
        ' ' || chr(9) || chr(10) || chr(13) || chr(160) || chr(39) || chr(34) || chr(96) || chr(92) || '´‘’ʻʼʹ′“”«»„/;:!?_()[]{}<>*+=~^|#@$%&№•…–—', ''),
      '(?<![0-9])\.|\.(?![0-9])', '', 'g') as s
  ) x $$;

-- Tuzatish: ochiq savolda o'quvchi javobini ';' bilan bo'lib ko'p variant yozib ball olish yopildi.
-- Qabul qilinadigan javoblar (o'qituvchi "qabul: a; b" yozadi) alohida variant sifatida saqlanadi, shuning uchun ular ishlashda davom etadi.
create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id and (r.qids is null or id = any(r.qids)) loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    continue when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and sel ? o.id::text);
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then norm_answer(o.body) in (select norm_answer(e) from jsonb_array_elements_text(sel) e where norm_answer(e) <> '')
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, status = 'finished' where id = a;
end $$;

create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.ends_at <= now() then a.score end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case
            when q.kind = 'single' and jsonb_array_length(coalesce(a.answers -> q.id::text, '[]')) > 1 then 0
            when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0
              and coalesce(a.answers -> q.id::text, '[]') ? o.id::text) then 0
            else coalesce((
              select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end
              from options o where o.question_id = q.id and case when q.kind = 'open'
                then norm_answer(o.body) in (select norm_answer(e)
                  from jsonb_array_elements_text(coalesce(a.answers -> q.id::text, '[]')) e where norm_answer(e) <> '')
                else coalesce(a.answers -> q.id::text, '[]') ? o.id::text end), 0)
            end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;

-- === 010_foiz_reyting.sql ===
-- 009 o'rniga ham ishlatiladi (norm_answer shu yerda ham bor).
-- Foiz hisobi: urinishning maksimal bali saqlanadi, reyting = foiz + testlar soni / 10.
-- Ochiq savol javoblarini solishtirishdan oldin tozalash:
-- kichik harfga o'tkaziladi; bo'shliq, tirnoq/apostrof (' " ` ‘ ’ ʻ), teskari chiziq va boshqa tinish belgilari olib tashlanadi.
-- Vergul ortiqcha hisoblanmaydi (qoladi). Raqamlar orasidagi nuqta (3.5) va son boshidagi minus (-5) saqlanadi.
-- O'quvchi javobi bitta javob sifatida qabul qilinadi.
create or replace function norm_answer(t text) returns text language sql immutable as $$
  select case when s ~ '^-[0-9]' then '-' || replace(substr(s, 2), '-', '') else replace(s, '-', '') end
  from (
    select regexp_replace(
      translate(translate(lower(coalesce(t, '')), '−', '-'),
        ' ' || chr(9) || chr(10) || chr(13) || chr(160) || chr(39) || chr(34) || chr(96) || chr(92) || '´‘’ʻʼʹ′“”«»„/;:!?_()[]{}<>*+=~^|#@$%&№•…–—', ''),
      '(?<![0-9])\.|\.(?![0-9])', '', 'g') as s
  ) x $$;

-- Tuzatish: ochiq savolda o'quvchi javobini ';' bilan bo'lib ko'p variant yozib ball olish yopildi.
-- Qabul qilinadigan javoblar (o'qituvchi "qabul: a; b" yozadi) alohida variant sifatida saqlanadi, shuning uchun ular ishlashda davom etadi.
alter table attempts add column if not exists max_score numeric;

create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; q questions; sel jsonb; s numeric; total numeric := 0; mx numeric := 0; qm numeric;
begin
  select * into r from attempts where id = a;
  for q in select * from questions where test_id = r.test_id and (r.qids is null or id = any(r.qids)) loop
    sel := coalesce(r.answers -> q.id::text, '[]');
    select case when q.kind = 'survey' then 0
      when q.kind = 'multi' and q.score_mode = 'sum' then coalesce(sum(o.points) filter (where o.points > 0), 0)
      else greatest(coalesce(max(o.points), 0), 0) end into qm from options o where o.question_id = q.id;
    mx := mx + qm;
    continue when q.kind = 'single' and jsonb_array_length(sel) > 1;
    continue when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and sel ? o.id::text);
    select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
    from options o where o.question_id = q.id and case when q.kind = 'open'
      then norm_answer(o.body) in (select norm_answer(e) from jsonb_array_elements_text(sel) e where norm_answer(e) <> '')
      else sel ? o.id::text end;
    total := total + coalesce(s, 0);
  end loop;
  update attempts set score = total, max_score = mx, status = 'finished' where id = a;
end $$;

create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.ends_at <= now() then a.score end,
      'max', case when t.ends_at <= now() then a.max_score end,
      'percent', case when t.ends_at <= now() and a.max_score > 0 then round(a.score / a.max_score * 100, 1) end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case
            when q.kind = 'single' and jsonb_array_length(coalesce(a.answers -> q.id::text, '[]')) > 1 then 0
            when q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0
              and coalesce(a.answers -> q.id::text, '[]') ? o.id::text) then 0
            else coalesce((
              select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end
              from options o where o.question_id = q.id and case when q.kind = 'open'
                then norm_answer(o.body) in (select norm_answer(e)
                  from jsonb_array_elements_text(coalesce(a.answers -> q.id::text, '[]')) e where norm_answer(e) <> '')
                else coalesce(a.answers -> q.id::text, '[]') ? o.id::text end), 0)
            end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;

-- Avval tugagan urinishlar uchun maksimal ballni hisoblash
update attempts a set max_score = coalesce((
  select sum(z.qm) from (
    select case when q.kind = 'survey' then 0
      when q.kind = 'multi' and q.score_mode = 'sum' then coalesce(sum(o.points) filter (where o.points > 0), 0)
      else greatest(coalesce(max(o.points), 0), 0) end as qm
    from questions q left join options o on o.question_id = q.id
    where q.test_id = a.test_id and (a.qids is null or q.id = any(a.qids)) group by q.id, q.kind, q.score_mode) z), 0)
where a.status = 'finished' and a.max_score is null;

-- Reyting: asosiy ko'rsatkich foiz (olingan ball / maksimal ball), keyin testlar soni / 10
drop function if exists student_rating();
create function student_rating() returns table(user_id uuid, full_name text, class text, points numeric, tests_count bigint, place bigint, percent numeric)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query
  with s as (
    select p.id as uid, p.first_name || ' ' || p.last_name as nm, p.grade || '-' || p.letter as cl,
      coalesce(round(sum(x.score) / nullif(sum(x.max_score), 0) * 100, 2), 0) as pct, count(x.score) as n
    from profiles p left join (
      select a.user_id as uid, a.score, a.max_score from attempts a join tests t on t.id = a.test_id
      where a.attempt_no = 1 and t.type <> 'sorov' and t.ends_at <= now() and a.max_score > 0
        and t.ends_at > (select started_at from seasons where ended_at is null)
    ) x on x.uid = p.id
    where p.role = 'student' group by p.id)
  select s.uid, s.nm, s.cl, round(s.pct + s.n / 10.0, 2), s.n,
    rank() over (order by round(s.pct + s.n / 10.0, 2) desc), s.pct from s order by 6;
end $$;
revoke execute on function student_rating() from public, anon;

-- Test natijalari: ball, maksimal ball va foiz
drop function if exists test_results(uuid);
create function test_results(p_test uuid) returns table(class text, full_name text, attempt_no int, score numeric, answers jsonb, max_score numeric, percent numeric)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select p.grade || '-' || p.letter, p.first_name || ' ' || p.last_name, a.attempt_no, a.score,
    case when owns_test(t.id) or my_role() = 'admin' or a.user_id = auth.uid() then a.answers end,
    a.max_score, case when a.max_score > 0 then round(a.score / a.max_score * 100, 1) end
  from attempts a join tests t on t.id = a.test_id join profiles p on p.id = a.user_id
  where t.id = p_test and (owns_test(t.id) or my_role() = 'admin'
    or (t.ends_at <= now() and (a.user_id = auth.uid() or (t.type <> 'sorov' and can_take(t.id)))))
  order by p.grade, p.letter, a.score desc nulls last;
end $$;

-- === 011_daraja_sorovnoma_vaqt.sql ===
-- 011: Qiyinchilik darajalari (B/Q/M), so'rovnoma, test sozlamalari va vaqt xatosini tuzatish.
-- 001–010 dan keyin SQL Editor'da bir marta ishga tushiriladi. Mavjud ma'lumotlar o'chmaydi:
-- eski testlar (level_mode = false) avvalgi usulda baholanaveradi, yangi testlar daraja bo'yicha.

------------------------------------------------------------------ 1. Ustunlar
alter table questions add column if not exists level text check (level in ('B','Q','M'));
alter table tests add column if not exists level_mode boolean not null default false;
alter table tests add column if not exists n_b int not null default 0 check (n_b >= 0);
alter table tests add column if not exists n_q int not null default 0 check (n_q >= 0);
alter table tests add column if not exists n_m int not null default 0 check (n_m >= 0);
alter table tests add column if not exists pts_b numeric(6,2) not null default 0 check (pts_b >= 0);
alter table tests add column if not exists pts_q numeric(6,2) not null default 0 check (pts_q >= 0);
alter table tests add column if not exists pts_m numeric(6,2) not null default 0 check (pts_m >= 0);

-- (007 va 010 dan: ular qo'llanmagan bo'lsa ham xato bermasligi uchun)
alter table tests add column if not exists per_variant int check (per_variant is null or per_variant > 0);
alter table attempts add column if not exists qids uuid[];
alter table attempts add column if not exists max_score numeric;
create or replace function norm_answer(t text) returns text language sql immutable as $$
  select case when s ~ '^-[0-9]' then '-' || replace(substr(s, 2), '-', '') else replace(s, '-', '') end
  from (
    select regexp_replace(
      translate(translate(lower(coalesce(t, '')), '−', '-'),
        ' ' || chr(9) || chr(10) || chr(13) || chr(160) || chr(39) || chr(34) || chr(96) || chr(92) || '´‘’ʻʼʹ′“”«»„/;:!?_()[]{}<>*+=~^|#@$%&№•…–—', ''),
      '(?<![0-9])\.|\.(?![0-9])', '', 'g') as s
  ) x $$;

------------------------------------------------------------------ 2. Sinfni solishtirish
-- "8-A", "8A", "8 a", "8-А" (kirill) — hammasi bir xil sinf hisoblanadi
create or replace function norm_class(t text) returns text language sql immutable as $$
  select upper(translate(regexp_replace(coalesce(t, ''), '[\s\-–—−]', '', 'g'),
    'АВСЕНКМОРТХавсекмнортх', 'ABCEHKMOPTXabcekmnortx')) $$;

create or replace function can_take(t uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from tests x, profiles p where x.id = t and p.id = auth.uid() and x.published and
    case p.role when 'student' then x.all_classes
        or norm_class(p.grade::text || p.letter) in (select norm_class(c) from unnest(x.classes) c)
    when 'teacher' then x.allow_teachers or x.type = 'sorov' else x.type = 'sorov' end) $$;

create or replace function rating_totals() returns table(user_id uuid, total bigint)
language sql stable security definer set search_path = public as $$
  select p.id, count(t.id) from profiles p left join tests t on t.published and t.type <> 'sorov'
    and (t.all_classes or norm_class(p.grade::text || p.letter) in (select norm_class(c) from unnest(t.classes) c))
    and t.ends_at <= now() and t.ends_at > (select started_at from seasons where ended_at is null)
  where p.role = 'student' and auth.uid() is not null group by p.id $$;

-- Ustoz sinf tanlashi uchun: bazadagi mavjud sinflar
create or replace function available_classes() returns table(class text, grade int, letter text)
language sql stable security definer set search_path = public as $$
  select p.grade || '-' || p.letter, p.grade, p.letter from profiles p
  where p.role = 'student' and p.grade is not null and p.letter is not null and my_role() in ('teacher', 'admin')
  group by p.grade, p.letter order by p.grade, p.letter $$;

------------------------------------------------------------------ 3. Baholash
-- Bitta savolning balli. Faqat ichki: mijozga ochiq bo'lsa, to'g'ri javobni topish mumkin bo'lib qoladi.
create or replace function question_score(p_q uuid, p_sel jsonb, p_lm boolean) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare q questions; lp numeric; s numeric;
begin
  select * into q from questions where id = p_q;
  if p_lm then
    -- Yangi usul: to'g'ri javob = savol darajasining bali, aks holda 0
    select case q.level when 'B' then pts_b when 'Q' then pts_q when 'M' then pts_m end into lp from tests where id = q.test_id;
    lp := coalesce(lp, 0);
    if jsonb_typeof(p_sel) is distinct from 'array' or jsonb_array_length(p_sel) <> 1 then return 0; end if;
    if q.kind = 'open' then
      if norm_answer(p_sel ->> 0) <> '' and exists(select 1 from options o
        where o.question_id = q.id and o.points > 0 and norm_answer(o.body) = norm_answer(p_sel ->> 0)) then return lp; end if;
    elsif exists(select 1 from options o where o.question_id = q.id and o.points > 0 and p_sel ? o.id::text) then return lp;
    end if;
    return 0;
  end if;
  -- Eski testlar: avvalgi mantiq
  if jsonb_typeof(p_sel) is distinct from 'array' then return 0; end if;
  if q.kind = 'single' and jsonb_array_length(p_sel) > 1 then return 0; end if;
  if q.kind = 'multi' and exists(select 1 from options o where o.question_id = q.id and o.points <= 0 and p_sel ? o.id::text) then return 0; end if;
  select case when q.score_mode = 'max' then max(o.points) else sum(o.points) end into s
  from options o where o.question_id = q.id and case when q.kind = 'open'
    then norm_answer(o.body) in (select norm_answer(e) from jsonb_array_elements_text(p_sel) e where norm_answer(e) <> '')
    else p_sel ? o.id::text end;
  return coalesce(s, 0);
end $$;

create or replace function question_max(p_q uuid, p_lm boolean) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare q questions; r numeric;
begin
  select * into q from questions where id = p_q;
  if p_lm then
    select case q.level when 'B' then pts_b when 'Q' then pts_q when 'M' then pts_m end into r from tests where id = q.test_id;
    return coalesce(r, 0);
  end if;
  select case when q.kind = 'survey' then 0
    when q.kind = 'multi' and q.score_mode = 'sum' then coalesce(sum(o.points) filter (where o.points > 0), 0)
    else greatest(coalesce(max(o.points), 0), 0) end into r from options o where o.question_id = q.id;
  return coalesce(r, 0);
end $$;
revoke execute on function question_score(uuid, jsonb, boolean), question_max(uuid, boolean) from public, anon, authenticated;

create or replace function grade_attempt(a uuid) returns void language plpgsql security definer set search_path = public as $$
declare r attempts; t tests; q questions; total numeric := 0; mx numeric := 0;
begin
  select * into r from attempts where id = a;
  if r.id is null then return; end if;
  select * into t from tests where id = r.test_id;
  -- So'rovnomada ball ham, baho ham yo'q
  if t.type = 'sorov' then
    update attempts set score = 0, max_score = 0, status = 'finished' where id = a;
    return;
  end if;
  for q in select * from questions where test_id = r.test_id and (r.qids is null or id = any(r.qids)) loop
    mx := mx + question_max(q.id, t.level_mode);
    total := total + question_score(q.id, coalesce(r.answers -> q.id::text, '[]'::jsonb), t.level_mode);
  end loop;
  update attempts set score = total, max_score = mx, status = 'finished' where id = a;
end $$;
revoke execute on function grade_attempt(uuid) from public, anon, authenticated;

------------------------------------------------------------------ 4. Urinishni boshlash (vaqt tekshiruvi server vaqti bilan)
create or replace function start_attempt(p_test uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t tests; a uuid; n int; qs uuid[];
begin
  select * into t from tests where id = p_test;
  if t.id is null or not can_take(p_test) then raise exception 'Test siz uchun ochiq emas'; end if;
  if now() < t.starts_at then
    raise exception 'Test hali boshlanmagan. Boshlanish vaqti: % (Toshkent vaqti)', to_char(t.starts_at at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI');
  end if;
  if now() > t.ends_at then raise exception 'Test vaqti tugagan'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || p_test::text));
  perform finalize_expired();
  select id into a from attempts where test_id = p_test and user_id = auth.uid() and status <> 'finished';
  if a is not null then return a; end if;
  select count(*) into n from attempts where test_id = p_test and user_id = auth.uid();
  if n >= (case when t.type = 'mashq' then 5 else 1 end) then raise exception 'Urinishlar tugagan'; end if;

  if t.type = 'sorov' then
    qs := null; -- so'rovnomada hamma savollar, tartib bo'yicha
  elsif t.level_mode then
    -- Har darajadan sozlamada belgilangan sondagi tasodifiy savol; hammaga bir xil balans
    select array_agg(id order by random()) into qs from (
      select id from (select id, level, row_number() over (partition by level order by random()) rn
        from questions where test_id = p_test and level is not null) x
      where rn <= case level when 'B' then t.n_b when 'Q' then t.n_q else t.n_m end) s;
    if coalesce(cardinality(qs), 0) < t.n_b + t.n_q + t.n_m or coalesce(cardinality(qs), 0) = 0 then
      raise exception 'Test sozlamalari to''liq emas: savollar yetarli emas';
    end if;
  else
    select array_agg(id order by random()) into qs from
      (select id from questions where test_id = p_test order by random() limit coalesce(t.per_variant, 100000)) s;
  end if;

  insert into attempts(test_id, user_id, attempt_no, deadline, qids)
  values (p_test, auth.uid(), n + 1, least(t.ends_at, now() + make_interval(mins => t.duration_min)), qs) returning id into a;
  return a;
end $$;

------------------------------------------------------------------ 5. O'quvchiga ko'rinadigan testlar (kelajakdagilari ham)
drop function if exists available_tests();
create function available_tests() returns table(id uuid, title text, type text, starts_at timestamptz, ends_at timestamptz,
  is_open boolean, upcoming boolean, used bigint, max_used int, pending boolean, server_now timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select t.id, t.title, t.type, t.starts_at, t.ends_at,
    now() between t.starts_at and t.ends_at, now() < t.starts_at, count(a.id),
    case when t.type = 'mashq' then 5 else 1 end, coalesce(bool_or(a.status <> 'finished'), false), now()
  from tests t left join attempts a on a.test_id = t.id and a.user_id = auth.uid()
  where can_take(t.id) group by t.id order by t.ends_at desc;
end $$;

------------------------------------------------------------------ 6. Testni saqlash / taqdim etish (savollar + sozlamalar bitta tranzaksiyada)
drop function if exists save_test(uuid, text, text, jsonb);
create or replace function save_test_full(p_id uuid, p_title text, p_type text, p_questions jsonb, p_settings jsonb, p_publish boolean default false)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  t uuid := p_id; tr tests; q jsonb; n bigint; qid uuid; locked boolean := false; s jsonb := coalesce(p_settings, '{}'::jsonb);
  s_start timestamptz := nullif(s ->> 'starts_at', '')::timestamptz; s_end timestamptz := nullif(s ->> 'ends_at', '')::timestamptz;
  dur int := nullif(s ->> 'duration_min', '')::int;
  cls text[] := coalesce(array(select jsonb_array_elements_text(coalesce(s -> 'classes', '[]'::jsonb))), '{}');
  allc boolean := coalesce((s ->> 'all_classes')::boolean, false); tch boolean := coalesce((s ->> 'allow_teachers')::boolean, false);
  nb int := coalesce(nullif(s ->> 'n_b', '')::int, 0); nq int := coalesce(nullif(s ->> 'n_q', '')::int, 0); nm int := coalesce(nullif(s ->> 'n_m', '')::int, 0);
  pb numeric := coalesce(nullif(s ->> 'pts_b', '')::numeric, 0); pq numeric := coalesce(nullif(s ->> 'pts_q', '')::numeric, 0); pm numeric := coalesce(nullif(s ->> 'pts_m', '')::numeric, 0);
  survey boolean := p_type = 'sorov'; v_pub boolean; cb int; cq int; cm int; o jsonb; npos int; nopt int;
begin
  if not exists(select 1 from profiles where id = auth.uid() and role = 'teacher' and is_approved) then raise exception 'Admin tasdiqlashi kerak'; end if;
  if p_type not in ('nazorat', 'mashq', 'sorov') then raise exception 'Noto''g''ri test turi'; end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'Test nomini kiriting'; end if;
  if s_start is not null and s_end is not null and s_end <= s_start then raise exception 'Tugash vaqti boshlanishdan keyin bo''lsin'; end if;
  if dur is not null and dur < 1 then raise exception 'Davomiylik kamida 1 daqiqa'; end if;

  if t is null then
    insert into tests(title, type) values (p_title, p_type) returning id into t;
  else
    if not owns_test(t) then raise exception 'Ruxsat yo''q'; end if;
    select * into tr from tests where id = t for update;
    locked := exists(select 1 from attempts where test_id = t);
  end if;

  -- Urinishlar boshlangan: faqat nom, tugash vaqti (uzaytirish), davomiylik va sinflar o'zgaradi
  if locked then
    if s_end is not null and s_end is distinct from tr.ends_at then
      if tr.ends_at <= now() then raise exception 'Tugagan testning vaqtini o''zgartirib bo''lmaydi'; end if;
      if s_end < tr.ends_at then raise exception 'Test boshlangach tugash vaqtini faqat kechiktirish mumkin'; end if;
    end if;
    update tests set title = p_title, ends_at = coalesce(s_end, ends_at), duration_min = coalesce(dur, duration_min),
      classes = cls, all_classes = allc, allow_teachers = tch where id = t;
    return t;
  end if;

  -- Savollarni tekshirish va yozish
  delete from questions where test_id = t;
  for q, n in select * from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) with ordinality loop
    if coalesce(q ->> 'kind', '') not in ('single', 'open') then raise exception '%-savol: faqat bitta javobli yoki ochiq savol bo''lishi mumkin', n; end if;
    if coalesce(trim(q ->> 'body'), '') = '' then raise exception '%-savol matni bo''sh', n; end if;
    if not survey and coalesce(q ->> 'level', '') not in ('B', 'Q', 'M') then raise exception '%-savolga daraja (B, Q yoki M) belgilang', n; end if;
    select count(*), count(*) filter (where coalesce((e ->> 'points')::numeric, 0) > 0) into nopt, npos from jsonb_array_elements(coalesce(q -> 'options', '[]'::jsonb)) e;
    if exists(select 1 from jsonb_array_elements(coalesce(q -> 'options', '[]'::jsonb)) e where coalesce(trim(e ->> 'body'), '') = '') then raise exception '%-savolda bo''sh variant bor', n; end if;
    if q ->> 'kind' = 'single' then
      if nopt < 2 then raise exception '%-savolda kamida 2 ta variant bo''lsin', n; end if;
      if not survey and npos <> 1 then raise exception '%-savolda aynan bitta to''g''ri javob belgilang', n; end if;
    elsif not survey and nopt < 1 then raise exception '%-ochiq savolga kamida bitta qabul qilinadigan javob yozing', n;
    end if;
    insert into questions(test_id, ord, body, kind, score_mode, level)
    values (t, n, trim(q ->> 'body'), q ->> 'kind', 'max', case when survey then null else q ->> 'level' end) returning id into qid;
    insert into options(question_id, body, points)
    select qid, trim(e ->> 'body'), case when survey then 0 when q ->> 'kind' = 'open' then 1 when coalesce((e ->> 'points')::numeric, 0) > 0 then 1 else 0 end
    from jsonb_array_elements(coalesce(q -> 'options', '[]'::jsonb)) with ordinality x(e, i) order by i;
  end loop;

  select * into tr from tests where id = t;
  v_pub := coalesce(p_publish, false) or tr.published;
  select count(*) filter (where level = 'B'), count(*) filter (where level = 'Q'), count(*) filter (where level = 'M')
    into cb, cq, cm from questions where test_id = t;

  if v_pub then
    if not exists(select 1 from questions where test_id = t) then raise exception 'Kamida bitta savol kiriting'; end if;
    if s_start is null or s_end is null then raise exception 'Boshlanish va tugash vaqtini kiriting'; end if;
    if coalesce(p_publish, false) and s_end <= now() then raise exception 'Tugash vaqti o''tib ketgan'; end if;
    if dur is null then raise exception 'Davomiylikni kiriting'; end if;
    if not allc and not tch and cardinality(cls) = 0 then raise exception 'Kimlar yechishini tanlang'; end if;
    if not survey then
      if nb + nq + nm < 1 then raise exception '«Bir variantda» savollar sonini kiriting'; end if;
      if nb > cb then raise exception 'Bilish: variantda % ta so''ralgan, bankda atigi % ta', nb, cb; end if;
      if nq > cq then raise exception 'Qo''llash: variantda % ta so''ralgan, bankda atigi % ta', nq, cq; end if;
      if nm > cm then raise exception 'Mulohaza: variantda % ta so''ralgan, bankda atigi % ta', nm, cm; end if;
      if (nb > 0 and pb <= 0) or (nq > 0 and pq <= 0) or (nm > 0 and pm <= 0) then raise exception 'Savol soni kiritilgan har bir daraja uchun ball kiriting'; end if;
    end if;
  end if;

  update tests set title = p_title, type = p_type, starts_at = s_start, ends_at = s_end, duration_min = dur,
    classes = cls, all_classes = allc, allow_teachers = tch, per_variant = null,
    level_mode = not survey, n_b = nb, n_q = nq, n_m = nm, pts_b = pb, pts_q = pq, pts_m = pm, published = v_pub
  where id = t;
  return t;
end $$;

------------------------------------------------------------------ 7. Natijalar, kalit, so'rovnoma statistikasi
create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(),
      'score', case when t.type <> 'sorov' and t.ends_at <= now() then a.score end,
      'max', case when t.type <> 'sorov' and t.ends_at <= now() then a.max_score end,
      'percent', case when t.type <> 'sorov' and t.ends_at <= now() and a.max_score > 0 then round(a.score / a.max_score * 100, 1) end,
      'questions', case when t.ends_at <= now() then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case when t.type = 'sorov' then 0
            else question_score(q.id, coalesce(a.answers -> q.id::text, '[]'::jsonb), t.level_mode) end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body, 'correct', t.type <> 'sorov' and o.points > 0) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    where a.user_id = auth.uid()
  );
end $$;
revoke execute on function my_results() from public, anon;
grant execute on function my_results() to authenticated;

-- To'g'ri javoblar kaliti: daraja va savol balli bilan
create or replace function test_key(p_test uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'kind', q.kind, 'level', q.level,
    'pts', case when t.level_mode then case q.level when 'B' then t.pts_b when 'Q' then t.pts_q when 'M' then t.pts_m end end,
    'options', (select jsonb_agg(jsonb_build_object('body', o.body, 'points', o.points) order by o.ord) from options o where o.question_id = q.id)) order by q.ord)
  from questions q join tests t on t.id = q.test_id
  where t.id = p_test and t.type <> 'sorov' and (owns_test(t.id) or my_role() = 'admin' or (t.ends_at <= now() and
    (can_take(t.id) or exists(select 1 from attempts a where a.test_id = t.id and a.user_id = auth.uid())))) $$;

-- So'rovnoma: faqat egasi/admin uchun; ism-familiyasiz, faqat sinf va javoblar. Faqat tugatganlar.
create or replace function survey_data(p_test uuid) returns table(class text, answers jsonb)
language plpgsql security definer set search_path = public as $$
begin
  if not (owns_test(p_test) or my_role() = 'admin') then raise exception 'Ruxsat yo''q'; end if;
  perform finalize_expired();
  return query select p.grade || '-' || p.letter, a.answers
  from attempts a join tests t on t.id = a.test_id join profiles p on p.id = a.user_id
  where t.id = p_test and t.type = 'sorov' and a.status = 'finished';
end $$;

-- === 012_admin_mashq.sql ===
-- 012: Admin login/parolni o'zgartirishi + mashg'ulot testi (mashq) o'zgarishlari.
-- 001–011 qo'llangan bazada SQL Editor'da bir marta ishga tushiriladi (faqat shu fayl kerak).
--   1. Admin o'quvchi/o'qituvchining login va parolini o'zgartiradi.
--   2. Mashqda to'liq ekran va bloklash yo'q (faqat nazorat ishida bor).
--   3. Mashqda urinishlar soni cheklanmaydi.
--   4. Mashqda urinish tugashi bilan natija ko'rinadi: javobi va to'g'ri/xatoligi (to'g'ri javob ko'rsatilmaydi).
--   5. Mashq o'quvchilar reytingiga ta'sir qilmaydi (faqat nazorat ishi hisoblanadi).

------------------------------------------------------------------ 1. Admin: login / parol
-- Parol Supabase Auth'da shifrlangan saqlanadi, eskisini ko'rib bo'lmaydi: admin yangisini belgilaydi.
-- Login uch joyda (profiles, auth.users, auth.identities) birga o'zgaradi, aks holda foydalanuvchi kira olmaydi.
create or replace function admin_update_credentials(p_user uuid, p_login text default null, p_password text default null)
returns void language plpgsql security definer set search_path = public, auth, extensions as $$
declare r profiles; v_login text; v_email text;
begin
  if my_role() is distinct from 'admin' then raise exception 'Faqat admin'; end if;
  select * into r from profiles where id = p_user;
  if r.id is null then raise exception 'Foydalanuvchi topilmadi'; end if;
  if r.role not in ('student', 'teacher') then raise exception 'Admin akkauntini bu yerdan o''zgartirib bo''lmaydi'; end if;

  if p_password is not null then
    if length(p_password) < 6 then raise exception 'Parol kamida 6 ta belgidan iborat bo''lsin'; end if;
    update auth.users set encrypted_password = crypt(p_password, gen_salt('bf', 10)), updated_at = now() where id = p_user;
  end if;

  if p_login is not null then
    v_login := lower(trim(p_login));
    if r.role = 'student' then
      if v_login !~ '^[a-z0-9._-]{3,}$' then raise exception 'Login kamida 3 ta lotin harfi yoki raqamdan iborat bo''lsin'; end if;
      v_email := v_login || '@edutest.uz';
    else
      if v_login !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'To''g''ri email kiriting'; end if;
      v_email := v_login;
    end if;
    if v_login <> r.login then
      if exists(select 1 from profiles where lower(login) = v_login and id <> p_user)
        or exists(select 1 from auth.users where lower(email) = v_email and id <> p_user) then
        raise exception 'Bu login band';
      end if;
      update auth.users set email = v_email, email_confirmed_at = coalesce(email_confirmed_at, now()), updated_at = now() where id = p_user;
      update auth.identities set identity_data = jsonb_set(coalesce(identity_data, '{}'::jsonb), '{email}', to_jsonb(v_email))
        where user_id = p_user and provider = 'email';
      update profiles set login = v_login where id = p_user;
    end if;
  end if;
end $$;
revoke execute on function admin_update_credentials(uuid, text, text) from public, anon;
grant execute on function admin_update_credentials(uuid, text, text) to authenticated;

------------------------------------------------------------------ 2. Bloklash faqat nazorat ishida
create or replace function report_violation(p_attempt uuid) returns int language plpgsql security definer set search_path = public as $$
declare r attempts; t tests;
begin
  update attempts set violations = violations + 1
  where id = p_attempt and user_id = auth.uid() and status = 'active' returning * into r;
  if r.id is null then return null; end if;
  select * into t from tests where id = r.test_id;
  if r.violations > 3 and t.type = 'nazorat' then
    update attempts set status = 'blocked' where id = r.id;
    insert into notifications(teacher_id, attempt_id, message)
    select t.owner, r.id, p.first_name || ' ' || p.last_name || ': ' || t.title from profiles p where p.id = r.user_id;
  end if;
  return r.violations;
end $$;

create or replace function open_attempt(p_attempt uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from attempts a join tests t on t.id = a.test_id
    where a.id = p_attempt and a.user_id = auth.uid() and a.opened and t.type = 'nazorat')
  then perform report_violation(p_attempt); end if;
  update attempts set opened = true where id = p_attempt and user_id = auth.uid();
end $$;

------------------------------------------------------------------ 3. Mashqda urinishlar cheklanmaydi
create or replace function start_attempt(p_test uuid) returns uuid language plpgsql security definer set search_path = public as $$
declare t tests; a uuid; n int; qs uuid[];
begin
  select * into t from tests where id = p_test;
  if t.id is null or not can_take(p_test) then raise exception 'Test siz uchun ochiq emas'; end if;
  if now() < t.starts_at then
    raise exception 'Test hali boshlanmagan. Boshlanish vaqti: % (Toshkent vaqti)', to_char(t.starts_at at time zone 'Asia/Tashkent', 'DD.MM.YYYY HH24:MI');
  end if;
  if now() > t.ends_at then raise exception 'Test vaqti tugagan'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text || p_test::text));
  perform finalize_expired();
  select id into a from attempts where test_id = p_test and user_id = auth.uid() and status <> 'finished';
  if a is not null then return a; end if;
  select count(*) into n from attempts where test_id = p_test and user_id = auth.uid();
  if t.type <> 'mashq' and n >= 1 then raise exception 'Urinishlar tugagan'; end if;

  if t.type = 'sorov' then
    qs := null;
  elsif t.level_mode then
    select array_agg(id order by random()) into qs from (
      select id from (select id, level, row_number() over (partition by level order by random()) rn
        from questions where test_id = p_test and level is not null) x
      where rn <= case level when 'B' then t.n_b when 'Q' then t.n_q else t.n_m end) s;
    if coalesce(cardinality(qs), 0) < t.n_b + t.n_q + t.n_m or coalesce(cardinality(qs), 0) = 0 then
      raise exception 'Test sozlamalari to''liq emas: savollar yetarli emas';
    end if;
  else
    select array_agg(id order by random()) into qs from
      (select id from questions where test_id = p_test order by random() limit coalesce(t.per_variant, 100000)) s;
  end if;

  insert into attempts(test_id, user_id, attempt_no, deadline, qids)
  values (p_test, auth.uid(), n + 1, least(t.ends_at, now() + make_interval(mins => t.duration_min)), qs) returning id into a;
  return a;
end $$;

-- max_used: mashqda null (cheklanmagan)
create or replace function available_tests() returns table(id uuid, title text, type text, starts_at timestamptz, ends_at timestamptz,
  is_open boolean, upcoming boolean, used bigint, max_used int, pending boolean, server_now timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query select t.id, t.title, t.type, t.starts_at, t.ends_at,
    now() between t.starts_at and t.ends_at, now() < t.starts_at, count(a.id),
    case when t.type = 'mashq' then null else 1 end, coalesce(bool_or(a.status <> 'finished'), false), now()
  from tests t left join attempts a on a.test_id = t.id and a.user_id = auth.uid()
  where can_take(t.id) group by t.id order by t.ends_at desc;
end $$;

-- Urinish raqami ham qaytariladi
create or replace function attempt_state(p_attempt uuid) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return (select jsonb_build_object('status', status, 'violations', violations, 'answers', answers, 'attempt_no', attempt_no,
    'left', greatest(0, extract(epoch from deadline - now())::int)) from attempts where id = p_attempt and user_id = auth.uid());
end $$;

------------------------------------------------------------------ 4. Mashqda natija urinish tugashi bilan
-- visible: natijani ko'rsatish mumkin (muddat tugagan yoki mashq urinishi yakunlangan).
-- Muddat tugamaguncha to'g'ri javob (correct) qaytarilmaydi: faqat o'quvchining javobi va to'g'ri/xatoligi (got).
create or replace function my_results() returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'student' then return '[]'::jsonb; end if;
  perform finalize_expired();
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id, 'title', t.title, 'type', t.type, 'attempt_no', a.attempt_no,
      'ends_at', t.ends_at, 'closed', t.ends_at <= now(), 'visible', v.vis,
      'score', case when t.type <> 'sorov' and v.vis then a.score end,
      'max', case when t.type <> 'sorov' and v.vis then a.max_score end,
      'percent', case when t.type <> 'sorov' and v.vis and a.max_score > 0 then round(a.score / a.max_score * 100, 1) end,
      'questions', case when v.vis then (
        select jsonb_agg(jsonb_build_object(
          'id', q.id, 'body', q.body, 'kind', q.kind,
          'answer', coalesce(a.answers -> q.id::text, '[]'::jsonb),
          'got', case when t.type = 'sorov' then 0
            else question_score(q.id, coalesce(a.answers -> q.id::text, '[]'::jsonb), t.level_mode) end,
          'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'body', o.body,
              'correct', case when t.type <> 'sorov' and t.ends_at <= now() then o.points > 0 end) order by o.ord)
            from options o where o.question_id = q.id)
        ) order by coalesce(array_position(a.qids, q.id), q.ord))
        from questions q where q.test_id = t.id and (a.qids is null or q.id = any(a.qids))) end
    ) order by t.ends_at desc, a.attempt_no), '[]'::jsonb)
    from attempts a join tests t on t.id = a.test_id
    cross join lateral (select (t.ends_at <= now() or (t.type = 'mashq' and a.status = 'finished')) as vis) v
    where a.user_id = auth.uid()
  );
end $$;
revoke execute on function my_results() from public, anon;
grant execute on function my_results() to authenticated;

------------------------------------------------------------------ 5. Mashq o'quvchilar reytingiga ta'sir qilmaydi
create or replace function student_rating() returns table(user_id uuid, full_name text, class text, points numeric, tests_count bigint, place bigint, percent numeric)
language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return query
  with s as (
    select p.id as uid, p.first_name || ' ' || p.last_name as nm, p.grade || '-' || p.letter as cl,
      coalesce(round(sum(x.score) / nullif(sum(x.max_score), 0) * 100, 2), 0) as pct, count(x.score) as n
    from profiles p left join (
      select a.user_id as uid, a.score, a.max_score from attempts a join tests t on t.id = a.test_id
      where a.attempt_no = 1 and t.type = 'nazorat' and t.ends_at <= now() and a.max_score > 0
        and t.ends_at > (select started_at from seasons where ended_at is null)
    ) x on x.uid = p.id
    where p.role = 'student' group by p.id)
  select s.uid, s.nm, s.cl, round(s.pct + s.n / 10.0, 2), s.n,
    rank() over (order by round(s.pct + s.n / 10.0, 2) desc), s.pct from s order by 6;
end $$;

create or replace function rating_totals() returns table(user_id uuid, total bigint)
language sql stable security definer set search_path = public as $$
  select p.id, count(t.id) from profiles p left join tests t on t.published and t.type = 'nazorat'
    and (t.all_classes or norm_class(p.grade::text || p.letter) in (select norm_class(c) from unnest(t.classes) c))
    and t.ends_at <= now() and t.ends_at > (select started_at from seasons where ended_at is null)
  where p.role = 'student' and auth.uid() is not null group by p.id $$;

-- Profildagi "Umumiy ball" ham faqat nazorat ishlaridan
create or replace function my_stats() returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform finalize_expired();
  return (select jsonb_build_object('tests', count(distinct t.id), 'attempts', count(a.id),
      'points', coalesce(sum(a.score) filter (where a.attempt_no = 1 and t.type = 'nazorat'), 0))
    from attempts a join tests t on t.id = a.test_id where a.user_id = auth.uid() and t.ends_at <= now());
end $$;
