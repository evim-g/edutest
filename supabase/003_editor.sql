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
