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
