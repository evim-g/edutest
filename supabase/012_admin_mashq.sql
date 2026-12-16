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
