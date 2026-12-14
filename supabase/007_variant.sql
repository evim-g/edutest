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
