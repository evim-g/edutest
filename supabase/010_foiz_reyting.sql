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
