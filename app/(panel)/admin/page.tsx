"use client";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";

export default function Admin() {
  const [list, setList] = useState<any[]>([]);
  const [msg, setMsg] = useState("");
  const [sure, setSure] = useState(false);
  const load = async () => {
    const { data, error } = await supabase.from("profiles").select("*").eq("role", "teacher").order("last_name");
    if (error) setMsg(error.message); else setList(data);
  };
  useEffect(() => { load(); }, []);
  const decide = async (id: string, ok: boolean) => {
    const { error } = await supabase.from("profiles").update({ is_approved: ok, rejected: !ok }).eq("id", id);
    setMsg(error?.message ?? ""); load();
  };
  const season = async () => {
    const { error } = await supabase.rpc("new_season");
    setSure(false); setMsg(error?.message ?? "Medallar yozildi, yangi reyting boshlandi.");
  };
  return (<>
    {msg && <p className="card mb-4 text-sm">{msg}</p>}
    <section className="card mb-4"><h2 className="mb-3">O‘qituvchilar</h2>
      <div className="overflow-x-auto"><table><thead><tr><th>O‘qituvchi</th><th>Maktab, fan</th><th>Holat</th><th></th></tr></thead><tbody>
        {list.map((u) => <tr key={u.id}>
          <td><span className="font-medium text-slate-900">{u.first_name} {u.last_name}</span><small className="block text-slate-500">{u.login}</small></td>
          <td>{u.school}, {u.subject}</td>
          <td><span className={`badge ${u.is_approved ? "badge-green" : u.rejected ? "" : "badge-amber"}`}>{u.is_approved ? "Tasdiqlangan" : u.rejected ? "Rad etilgan" : "Kutilmoqda"}</span></td>
          <td className="whitespace-nowrap text-right"><button className="btn mr-2" onClick={() => decide(u.id, true)}>Tasdiqlash</button>
            <button className="btn-ghost" onClick={() => decide(u.id, false)}>Rad etish</button></td>
        </tr>)}
      </tbody></table></div>
    </section>
    <section className="card"><h2>Reyting davri</h2>
      <p className="muted mb-3">Yangi davr boshlanganda joriy reyting yopiladi va top-3 o‘quvchiga medal beriladi.</p>
      <button className="btn" onClick={() => (sure ? season() : setSure(true))}>{sure ? "Ha, boshlansin (ortga qaytmaydi)" : "Yangi reytingni boshlash"}</button>
    </section>
  </>);
}
