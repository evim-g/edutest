"use client";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { supabase } from "../../lib/auth";

const MEDALS = ["🥇", "🥈", "🥉"];

function Clock() {
  const [now, setNow] = useState<Date>();
  useEffect(() => {
    setNow(new Date());
    const t = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(t);
  }, []);
  return <time className="tabular-nums">{now?.toLocaleString("ru-RU", { timeZone: "Asia/Tashkent" })}</time>;
}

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

  return (
    <div className="min-h-dvh md:grid md:grid-cols-[240px_1fr]">
      <nav className="flex overflow-x-auto bg-blue-950 text-white md:block">
        <p className="p-4 text-xl font-bold">EduTest</p>
        {menu.map(([href, label]) => (
          <Link key={href} href={href} aria-current={path.startsWith(href) ? "page" : undefined}
            className="block whitespace-nowrap border-b-4 border-transparent px-4 py-3 aria-[current=page]:border-amber-400 aria-[current=page]:bg-white/15 md:border-b-0 md:border-l-4">
            {label}
          </Link>
        ))}
      </nav>
      <div className="flex min-w-0 flex-col">
        <header className="flex flex-wrap items-center justify-end gap-3 border-b border-slate-300 bg-white px-4 py-3 text-sm">
          <span className="mr-auto">{me.login} ({me.first_name} {me.last_name})</span>
          {medal && <span className="rounded border border-amber-400 bg-amber-50 px-2 py-1">{medal}</span>}
          <Clock />
          <Link href="/profile">Profil</Link>
          <button className="btn" onClick={async () => { await supabase.auth.signOut(); router.replace("/login"); }}>Chiqish</button>
        </header>
        <main className="flex-1 p-4 md:p-6">{children}</main>
        <footer className="p-4 text-sm text-slate-500">EduTest. EVIM (Erkin Vohidov ijod maktabi) team</footer>
      </div>
    </div>
  );
}
