"use client";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { supabase } from "../../lib/auth";
import { Logo, PartnerLogos } from "../../components/Brand";
import { BRAND } from "../../lib/brand";

const MEDALS = ["🥇", "🥈", "🥉"];

function Clock() {
  const [now, setNow] = useState<Date>();
  useEffect(() => {
    setNow(new Date());
    const t = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(t);
  }, []);
  const f = (o: Intl.DateTimeFormatOptions) => now?.toLocaleString("ru-RU", { timeZone: "Asia/Tashkent", ...o });
  return (
    <div className="text-right leading-tight">
      <time className="block text-sm font-semibold tabular-nums text-slate-900">{f({ hour: "2-digit", minute: "2-digit", second: "2-digit" })}</time>
      <span className="text-xs text-slate-500">{f({ day: "2-digit", month: "2-digit", year: "numeric" })} · Toshkent</span>
    </div>
  );
}

const ROLE = { student: "O‘quvchi", teacher: "O‘qituvchi", admin: "Administrator" } as const;
const TITLES: [string, string][] = [["/rating/students", "O‘quvchilar reytingi"], ["/rating/teachers", "O‘qituvchilar reytingi"], ["/my-results", "Mening natijalarim"],
  ["/my-tests", "Mening testlarim"], ["/tests", "Testlar"], ["/profile", "Profil"], ["/admin", "Boshqaruv"], ["/dashboard", "Dashboard"]];
const initials = (me: any) => `${me.first_name?.[0] ?? ""}${me.last_name?.[0] ?? ""}`.toUpperCase() || "?";

export default function Panel({ children }: { children: React.ReactNode }) {
  const path = usePathname();
  const router = useRouter();
  const [me, setMe] = useState<any>();
  const [medal, setMedal] = useState("");

  useEffect(() => {
    (async () => {
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) return router.replace("/login");
      const { data } = await supabase.from("profiles").select("*").eq("id", user.id).single();
      setMe(data);
      const { data: medals } = await supabase.from("medals").select("place").eq("user_id", user.id);
      if (data?.role === "student" && medals?.length) {
        const best = Math.min(...medals.map((m) => m.place));
        setMedal(`${MEDALS[best - 1]} ${best}-o‘rin medali × ${medals.filter((m) => m.place === best).length}`);
      }
    })();
  }, [router]);

  if (!me) return <p className="p-6">Yuklanmoqda…</p>;

  const menu = [
    ["/dashboard", "Dashboard"],
    me.role === "student" ? ["/tests", "Testlar"] : me.role === "teacher" ? ["/my-tests", "Mening testlarim"] : ["/admin", "Boshqaruv"],
    ...(me.role !== "student" ? [["/tests", "Testlar"]] : []),
    ...(me.role === "student" ? [["/my-results", "Mening natijalarim"]] : []),
    ["/rating/students", "O‘quvchilar reytingi"],
    ...(me.role !== "student" ? [["/rating/teachers", "O‘qituvchilar reytingi"]] : []),
  ];

  const title = TITLES.find(([h]) => path.startsWith(h))?.[1] ?? "EduTest";

  return (
    <div className="min-h-dvh md:grid md:grid-cols-[264px_1fr]">
      <aside className="bg-gradient-to-b from-slate-900 to-indigo-950 text-slate-300 md:sticky md:top-0 md:flex md:h-dvh md:flex-col">
        <div className="flex items-center gap-3 px-4 py-4 md:px-5 md:py-6">
          <Logo size={36} />
          <div className="min-w-0"><p className="text-lg font-semibold leading-tight text-white">EduTest</p>
            <p className="hidden text-xs leading-tight text-indigo-200 md:block">{BRAND.short} · {BRAND.schoolName}</p></div>
        </div>
        <nav className="flex gap-1 overflow-x-auto px-3 pb-3 md:flex-1 md:flex-col md:overflow-visible md:pb-0">
          {menu.map(([href, label]) => {
            const on = path.startsWith(href);
            return <Link key={href + label} href={href} aria-current={on ? "page" : undefined}
              className="whitespace-nowrap rounded-lg px-3 py-2 text-sm font-medium text-slate-300 transition hover:bg-white/5 hover:text-white aria-[current=page]:bg-indigo-500/20 aria-[current=page]:text-white aria-[current=page]:ring-1 aria-[current=page]:ring-indigo-400/40">{label}</Link>;
          })}
        </nav>
        <div className="mx-3 mb-3 hidden items-center gap-3 rounded-xl bg-white/5 p-3 md:flex">
          <span className="grid h-10 w-10 shrink-0 place-items-center rounded-full bg-indigo-500 text-sm font-semibold text-white">{initials(me)}</span>
          <div className="min-w-0"><p className="truncate text-sm font-medium text-white">{me.first_name} {me.last_name}</p>
            <p className="truncate text-xs text-indigo-200">{ROLE[me.role as keyof typeof ROLE] ?? me.role}</p></div>
        </div>
      </aside>
      <div className="flex min-w-0 flex-col">
        <header className="sticky top-0 z-10 flex flex-wrap items-center gap-3 border-b border-slate-200 bg-white/90 px-4 py-3 backdrop-blur md:px-6">
          <div className="mr-auto min-w-0"><h1 className="truncate text-lg">{title}</h1>
            <p className="truncate text-xs text-slate-500">{me.first_name} {me.last_name} · {me.login}</p></div>
          {medal && <span className="badge badge-amber hidden sm:inline-flex">{medal}</span>}
          <Clock />
          <Link href="/profile" className="btn-ghost">Profil</Link>
          <button className="btn-ghost" onClick={async () => { await supabase.auth.signOut(); router.replace("/login"); }}>Chiqish</button>
        </header>
        <main className="flex-1 p-4 md:p-6">{children}</main>
        <footer className="flex flex-wrap items-center justify-between gap-3 border-t border-slate-200 bg-white px-4 py-4 text-sm text-slate-500 md:px-6">
          <span>EduTest · {BRAND.short} ({BRAND.schoolName}) jamoasi</span>
          <PartnerLogos size={28} />
        </footer>
      </div>
    </div>
  );
}
