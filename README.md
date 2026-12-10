# EduTest (EVIM team)

## Tuzilma
```
app/
  (auth)/login, register          kirish, 2 bosqichli ro'yxatdan o'tish
  (panel)/layout.tsx              sidebar, header, soat, medal
  (panel)/dashboard, profile
  (panel)/tests                   o'quvchi uchun
  (panel)/my-tests, my-tests/[id] muharrir, e'lon qilish, natijalar, bloklanganlar
  (panel)/rating/students, teachers
  (panel)/admin                   tasdiqlash, yangi reyting
  exam/[attemptId]                fullscreen va anti-cheat
components/                       Sidebar, Header, QuestionEditor, ExamRunner, RankRow
lib/auth.ts, lib/parser.ts        (tayyor)
supabase/schema.sql               (tayyor)
```

## Sozlash
1. Supabase loyihasini oching va `supabase/schema.sql` ni SQL Editor'da ishga tushiring.
2. Authentication sozlamalarida **Confirm email** ni o'chiring (`@edutest.uz` virtual manzillarga xat bormaydi).
3. `.env.local` ga `NEXT_PUBLIC_SUPABASE_URL` va `NEXT_PUBLIC_SUPABASE_ANON_KEY` yozing.
4. Admin: ro'yxatdan o'ting, so'ng SQL Editor'da:
   `update profiles set role = 'admin' where login = 'sizning_login';`
