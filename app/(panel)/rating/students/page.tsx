"use client";
import { useEffect, useState } from "react";
import RankRow from "../../../../components/RankRow";
import { supabase } from "../../../../lib/auth";

export default function Students() {
  const [rows, setRows] = useState<any[]>();
  useEffect(() => {
    (async () => {
      const r = await supabase.rpc("student_rating");
      const t = await supabase.rpc("rating_totals");
      const totals = new Map((t.data ?? []).map((x: any) => [x.user_id, x.total]));
      setRows((r.data ?? []).map((x: any) => ({ ...x, total: Number(totals.get(x.user_id) ?? 0) })));
    })();
  }, []);
  if (!rows) return <p>Yuklanmoqda…</p>;
  return (<>
    <h1 className="mb-4 text-2xl font-bold">O‘quvchilar reytingi</h1>
    {!rows.length && <p className="card">Hozircha o‘quvchi yo‘q.</p>}
    <ol>{rows.map((r) => <RankRow key={r.user_id} place={Number(r.place)} total={rows.length} name={r.full_name} scored={r.points > 0}
      info={`${r.class}. Foiz: ${Number(r.percent)}%. Testlar: ${r.tests_count} ta${r.total ? ` (${Math.min(100, Math.round((r.tests_count / r.total) * 100))}%)` : ""}`}
      value={`${r.points} ball`} />)}</ol>
  </>);
}
