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
    <h1 className="mb-4 text-2xl font-bold">Boshqaruv</h1>
    {msg && <p className="card mb-3">{msg}</p>}
    <div className="card mb-4 overflow-x-auto"><table className="w-full text-left"><tbody>
      {list.map((u) => <tr key={u.id} className="border-b">
        <td className="p-2">{u.first_name} {u.last_name}<br /><small>{u.login}</small></td>
        <td className="p-2">{u.school}, {u.subject}</td>
        <td className="p-2">{u.is_approved ? "Tasdiqlangan" : u.rejected ? "Rad etilgan" : "Kutilmoqda"}</td>
        <td className="whitespace-nowrap p-2"><button className="btn mr-2" onClick={() => decide(u.id, true)}>Tasdiqlash</button>
          <button onClick={() => decide(u.id, false)}>Rad etish</button></td>
      </tr>)}
    </tbody></table></div>
    <button className="btn" onClick={() => (sure ? season() : setSure(true))}>{sure ? "Ha, boshlansin (ortga qaytmaydi)" : "Yangi reytingni boshlash"}</button>
  </>);
}
