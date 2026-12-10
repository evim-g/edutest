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
