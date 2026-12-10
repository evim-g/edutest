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
