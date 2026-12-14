"use client";
import { useEffect, useState } from "react";
import RankRow from "../../../../components/RankRow";
import { supabase } from "../../../../lib/auth";

export default function Teachers() {
  const [rows, setRows] = useState<any[]>();
  useEffect(() => { supabase.rpc("teacher_rating").then(({ data }) => setRows(data ?? [])); }, []);
  if (!rows) return <p className="muted">Yuklanmoqda…</p>;
  return (<>
    {!rows.length && <p className="card">Ma’lumot yo‘q yoki sizga bu bo‘lim yopiq.</p>}
    <p className="muted mb-4">O‘qituvchilar o‘quvchilar soni (testini yechganlar) bo‘yicha tartiblanadi.</p>
    <ol>{rows.map((r) => <RankRow key={r.user_id} place={Number(r.place)} total={rows.length} name={r.full_name}
      info={r.subject ?? ""} scored={r.solvers > 0} value={`${r.solvers} kishi`} />)}</ol>
  </>);
}
