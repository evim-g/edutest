"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";
import { countdown, fmt } from "../../../lib/time";

type Kpi = { label: string; value: React.ReactNode; hint?: string; href: string; tone?: string };
const TYPE: Record<string, string> = { nazorat: "Nazorat", mashq: "Mashq", sorov: "So‘rovnoma" };

export default function Dashboard() {
  const [d, setD] = useState<{ role: string; kpis: Kpi[]; tests: any[]; results: any[] }>();

  useEffect(() => {
    (async () => {
      const { data: { user } } = await supabase.auth.getUser();
      const { data: me } = await supabase.from("profiles").select("role,is_approved").eq("id", user!.id).single();
      const count = async (table: string, col: string, val: any) =>
        (await supabase.from(table).select("*", { count: "exact", head: true }).eq(col, val)).count ?? 0;
      const tests: any[] = ((await supabase.rpc("available_tests")).data ?? []).filter((t: any) => t.is_open || t.upcoming)
        .sort((a: any, b: any) => +new Date(a.ends_at) - +new Date(b.ends_at));
      const activeN = tests.filter((t) => t.is_open && (t.pending || t.max_used == null || t.used < t.max_used)).length;
      const active: Kpi = { label: "Faol testlar", value: activeN, hint: activeN ? "Hozir yechish mumkin" : "Hozircha yo‘q", href: "/tests", tone: "emerald" };
      let kpis: Kpi[] = [], results: any[] = [];
      if (me?.role === "student") {
        const rows: any[] = (await supabase.rpc("student_rating")).data ?? [];
        const mine = rows.find((r) => r.user_id === user!.id);
        kpis = [
          { label: "Joriy oy bali", value: mine?.points ?? 0, hint: mine ? `Foiz: ${Number(mine.percent ?? 0)}% · ${mine.tests_count} ta test` : "Hali test yechilmagan", href: "/rating/students", tone: "indigo" },
          { label: "Reytingdagi o‘rin", value: mine && mine.tests_count > 0 ? mine.place : "yo‘q", hint: `${rows.length} o‘quvchidan`, href: "/rating/students", tone: "amber" }, active];
        results = (((await supabase.rpc("my_results")).data ?? []) as any[]).filter((r) => r.visible && r.type !== "sorov").slice(0, 5);
      } else if (me?.role === "teacher") {
        const mine: any = ((await supabase.rpc("teacher_rating")).data ?? []).find((r: any) => r.user_id === user!.id);
        kpis = [{ label: "Holat", value: me.is_approved ? "Tasdiqlangan" : "Tasdiq kutilmoqda", hint: me.is_approved ? "Test yaratish mumkin" : "Admin tasdiqlashi kerak", href: "/my-tests", tone: me.is_approved ? "emerald" : "amber" },
          { label: "Testlarim", value: await count("tests", "owner", user!.id), href: "/my-tests", tone: "indigo" },
          { label: "Bloklanish xabarlari", value: await count("notifications", "resolved", false), hint: "Ko‘rib chiqilmagan", href: "/my-tests" },
          { label: "Yechganlar", value: mine?.solvers ?? 0, href: "/rating/teachers" },
          { label: "Reytingdagi o‘rin", value: mine?.place ?? "yo‘q", href: "/rating/teachers", tone: "amber" }, active];
      } else {
        const { count: pending } = await supabase.from("profiles").select("*", { count: "exact", head: true }).eq("role", "teacher").eq("is_approved", false).eq("rejected", false);
        kpis = [{ label: "Tasdiq kutayotganlar", value: pending ?? 0, hint: "O‘qituvchi so‘rovlari", href: "/admin", tone: "amber" }, active];
      }
      setD({ role: me?.role ?? "", kpis, tests: tests.slice(0, 6), results });
    })();
  }, []);

  if (!d) return <p className="muted">Yuklanmoqda…</p>;
  const tone = (t?: string) => t === "emerald" ? "text-emerald-600" : t === "amber" ? "text-amber-600" : t === "indigo" ? "text-indigo-700" : "text-slate-900";
  const testsBlock = (
    <section className="card">
      <div className="mb-3 flex items-center justify-between"><h2>Yaqindagi testlar</h2><Link href="/tests" className="text-sm font-medium text-indigo-700 hover:underline">Hammasi</Link></div>
      {!d.tests.length ? <p className="muted">Yaqin orada testlar yo‘q.</p> : (
        <div className="overflow-x-auto"><table><thead><tr><th>Test</th><th>Turi</th><th>Tugaydi</th><th>Holat</th></tr></thead><tbody>
          {d.tests.map((t) => <tr key={t.id}>
            <td className="font-medium text-slate-900">{t.title}</td><td><span className="badge">{TYPE[t.type] ?? t.type}</span></td>
            <td>{fmt(t.ends_at)}<small className="block text-slate-500">{t.upcoming ? `Boshlanishi: ${fmt(t.starts_at)}` : `Qoldi: ${countdown(+new Date(t.ends_at) - Date.now())}`}</small></td>
            <td>{t.upcoming ? <span className="badge badge-amber">Kutilmoqda</span> : t.pending ? <span className="badge badge-indigo">Davom etmoqda</span> : t.max_used != null && t.used >= t.max_used ? <span className="badge">Tugagan</span> : <span className="badge badge-green">Ochiq</span>}</td></tr>)}
        </tbody></table></div>)}
    </section>);
  return (<>
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      {d.kpis.map((k) => <Link key={k.label} href={k.href} className="card transition hover:border-indigo-300 hover:shadow">
        <p className="muted">{k.label}</p><b className={`block text-3xl font-semibold ${tone(k.tone)}`}>{k.value}</b>
        {k.hint && <span className="badge mt-2">{k.hint}</span>}</Link>)}
    </div>
    <div className={`mt-4 grid gap-4 ${d.role === "student" ? "xl:grid-cols-2" : ""}`}>
      {d.role === "student" && (
        <section className="card">
          <div className="mb-3 flex items-center justify-between"><h2>Oxirgi test natijalari</h2><Link href="/my-results" className="text-sm font-medium text-indigo-700 hover:underline">Hammasi</Link></div>
          {!d.results.length ? <p className="muted">Natijalar muddat tugagach shu yerda ko‘rinadi.</p> : (
            <div className="overflow-x-auto"><table><thead><tr><th>Test</th><th>Ball</th><th>Foiz</th></tr></thead><tbody>
              {d.results.map((r) => <tr key={r.id}><td className="font-medium text-slate-900">{r.title}</td>
                <td>{r.score}{r.max > 0 && ` / ${r.max}`}</td>
                <td>{r.percent != null ? <span className={`badge ${r.percent >= 70 ? "badge-green" : r.percent >= 40 ? "badge-amber" : ""}`}>{r.percent}%</span> : "—"}</td></tr>)}
            </tbody></table></div>)}
        </section>)}
      {testsBlock}
    </div>
  </>);
}
