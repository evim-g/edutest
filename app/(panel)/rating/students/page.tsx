"use client";
import { useEffect, useMemo, useState } from "react";
import AdminCredentials from "../../../../components/AdminCredentials";
import RankRow from "../../../../components/RankRow";
import { supabase } from "../../../../lib/auth";

export default function Students() {
  const [rows, setRows] = useState<any[]>();
  const [meId, setMeId] = useState("");
  const [q, setQ] = useState("");
  const [cls, setCls] = useState("");
  const [isAdmin, setIsAdmin] = useState(false);
  const [openId, setOpenId] = useState("");

  useEffect(() => {
    (async () => {
      const { data: { user } } = await supabase.auth.getUser();
      setMeId(user?.id ?? "");
      if (user) setIsAdmin((await supabase.from("profiles").select("role").eq("id", user.id).single()).data?.role === "admin");
      const r = await supabase.rpc("student_rating");
      const t = await supabase.rpc("rating_totals");
      const totals = new Map((t.data ?? []).map((x: any) => [x.user_id, x.total]));
      setRows((r.data ?? []).map((x: any) => ({ ...x, total: Number(totals.get(x.user_id) ?? 0) })));
    })();
  }, []);

  const classes = useMemo(() => [...new Set((rows ?? []).map((r) => r.class))].sort((a, b) => String(a).localeCompare(String(b), "uz", { numeric: true })), [rows]);
  const shown = useMemo(() => (rows ?? []).filter((r) => (!cls || r.class === cls) && r.full_name.toLowerCase().includes(q.trim().toLowerCase())), [rows, q, cls]);

  if (!rows) return <p className="muted">Yuklanmoqda…</p>;
  const active = rows.filter((r) => r.tests_count > 0);
  const avg = active.length ? active.reduce((s, r) => s + Number(r.percent ?? 0), 0) / active.length : 0;
  const stats = [["O‘quvchilar", rows.length], ["Qatnashganlar", active.length], ["O‘rtacha foiz", `${avg.toFixed(1)}%`], ["Eng yuqori ball", rows[0] ? rows[0].points : 0]];
  const row = (r: any, big = false) => <RankRow key={r.user_id} big={big} me={r.user_id === meId} place={Number(r.place)} total={rows.length} name={r.full_name} scored={r.points > 0}
    info={`${r.class} · Foiz: ${Number(r.percent ?? 0)}% · Testlar: ${r.tests_count} ta${r.total ? ` (${Math.min(100, Math.round((r.tests_count / r.total) * 100))}%)` : ""}`}
    value={`${r.points} ball`}
    onClick={isAdmin ? () => setOpenId(openId === r.user_id ? "" : r.user_id) : undefined}>
    {isAdmin && openId === r.user_id && <AdminCredentials userId={r.user_id} />}
  </RankRow>;
  const top = shown.slice(0, 3).filter((r) => r.points > 0);

  return (<>
    <p className="muted mb-4">Reyting bali = foiz + qatnashilgan testlar soni / 10. Joriy oy hisobi.</p>
    <div className="mb-4 grid grid-cols-2 gap-3 lg:grid-cols-4">
      {stats.map(([l, v]) => <div key={l} className="card py-4"><p className="muted">{l}</p><b className="text-2xl text-slate-900">{v}</b></div>)}
    </div>
    <div className="mb-4 flex flex-wrap gap-3">
      <input className="input mb-0 mt-0 max-w-xs flex-1" placeholder="Ism bo‘yicha qidirish" value={q} onChange={(e) => setQ(e.target.value)} />
      <select className="input mb-0 mt-0 w-auto" value={cls} onChange={(e) => setCls(e.target.value)}>
        <option value="">Barcha sinflar</option>{classes.map((c) => <option key={c}>{c}</option>)}
      </select>
    </div>
    {!shown.length ? <p className="card muted">Hech narsa topilmadi.</p> : <>
      {!!top.length && <ol className="mb-4 grid gap-3 sm:grid-cols-3">{top.map((r) => row(r, true))}</ol>}
      <ol>{shown.slice(top.length).map((r) => row(r))}</ol>
    </>}
  </>);
}
