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
