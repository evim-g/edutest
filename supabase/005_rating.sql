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
