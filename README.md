# EduTest (EVIM team)

## Tuzilma
```
app/
  login, register                 kirish, 2 bosqichli ro'yxatdan o'tish
  (panel)/layout.tsx              sidebar, header, soat (Toshkent vaqti), medal
  (panel)/dashboard, profile
  (panel)/tests, tests/[id]       o'quvchi: ro'yxat (kelajakdagilari ham), imtihon va anti-cheat
  (panel)/my-tests, my-tests/[id] muharrir, "Test sozlamalari" oynasi, natijalar, Excel
  (panel)/rating/*, admin, my-results
lib/parser.ts, serializer.ts      matndan savol: [B]/[Q]/[M] daraja belgisi
lib/time.ts                       barcha vaqtlar Asia/Tashkent (UTC+5)
lib/surveyExport.ts               so'rovnoma Excel hisoboti
supabase/schema.sql + 002…012     SQL (tartib bilan)
```

## Savol formati
```
1. Poytaxt qaysi? [B]          <- [B] Bilish, [Q] Qo'llash, [M] Mulohaza (so'rovnomada kerak emas)
A) Samarqand
*B) Toshkent                   <- * = to'g'ri javob
2. Mustaqillik kuni? [Q]
Qabul: 1-sentabr; 1 sentabr    <- ochiq savol: qabul qilinadigan javoblar
```

## Sozlash
1. Supabase loyihasini oching va `supabase/schema.sql` ni SQL Editor'da ishga tushiring.
2. Authentication sozlamalarida **Confirm email** ni o'chiring (`@edutest.uz` virtual manzillarga xat bormaydi).
3. `.env.local` ga `NEXT_PUBLIC_SUPABASE_URL` va `NEXT_PUBLIC_SUPABASE_ANON_KEY` yozing.
4. Admin: ro'yxatdan o'ting, so'ng SQL Editor'da:
   `update profiles set role = 'admin' where login = 'sizning_login';`

5. Mavjud bazada faqat `supabase/012_admin_mashq.sql` ni ishga tushiring (001–011 qo'llangan bo'lishi kerak). Yangi bazada: `supabase/edutest_supabase_all.sql` (schema + 002 … 012) bir marta.
