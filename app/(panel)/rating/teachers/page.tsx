"use client";
import { useEffect, useState } from "react";
import RankRow from "../../../../components/RankRow";
import { supabase } from "../../../../lib/auth";

export default function Teachers() {
  const [rows, setRows] = useState<any[]>();
  useEffect(() => { supabase.rpc("teacher_rating").then(({ data }) => setRows(data ?? [])); }, []);
  if (!rows) return <p>Yuklanmoqda…</p>;
  return (<>
    <h1 className="mb-4 text-2xl font-bold">O‘qituvchilar reytingi</h1>
    {!rows.length && <p className="card">Ma’lumot yo‘q yoki sizga bu bo‘lim yopiq.</p>}
    <ol>{rows.map((r) => <RankRow key={r.user_id} place={Number(r.place)} total={rows.length} name={r.full_name}
      info={r.subject ?? ""} scored={r.solvers > 0} value={`${r.solvers} kishi`} />)}</ol>
  </>);
}
