"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";

export default function Dashboard() {
  const [cards, setCards] = useState<[string, React.ReactNode, string][]>();
  useEffect(() => {
    (async () => {
      const { data: { user } } = await supabase.auth.getUser();
      const { data: me } = await supabase.from("profiles").select("role,is_approved").eq("id", user!.id).single();
      const count = async (table: string, col: string, val: any) =>
        (await supabase.from(table).select("*", { count: "exact", head: true }).eq(col, val)).count ?? 0;
      const tests: any[] = (await supabase.rpc("available_tests")).data ?? [];
      const active: [string, React.ReactNode, string] = ["Faol testlar", tests.filter((t) => t.is_open && (t.pending || t.used < t.max_used)).length, "/tests"];
      if (me?.role === "student") {
        const mine: any = ((await supabase.rpc("student_rating")).data ?? []).find((r: any) => r.user_id === user!.id);
        setCards([["Joriy oy bali", mine?.points ?? 0, "/rating/students"], ["Reytingdagi o‘rin", mine?.place ?? "yo‘q", "/rating/students"], active]);
      } else if (me?.role === "teacher") {
        const mine: any = ((await supabase.rpc("teacher_rating")).data ?? []).find((r: any) => r.user_id === user!.id);
        setCards([["Holat", me.is_approved ? "Tasdiqlangan" : "Tasdiq kutilmoqda", "/my-tests"], ["Testlarim", await count("tests", "owner", user!.id), "/my-tests"],
          ["Bloklanish xabarlari", await count("notifications", "resolved", false), "/my-tests"], ["Yechganlar", mine?.solvers ?? 0, "/rating/teachers"],
          ["Reytingdagi o‘rin", mine?.place ?? "yo‘q", "/rating/teachers"], active]);
      } else {
        const { count: pending } = await supabase.from("profiles").select("*", { count: "exact", head: true }).eq("role", "teacher").eq("is_approved", false).eq("rejected", false);
        setCards([["Tasdiq kutayotganlar", pending ?? 0, "/admin"], active]);
      }
    })();
  }, []);
  return (<>
    <h1 className="mb-4 text-2xl font-bold">Dashboard</h1>
    {!cards ? <p>Yuklanmoqda…</p> : <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
      {cards.map(([label, value, href]) => <Link key={label} href={href} className="card">{label}<b className="block text-2xl text-blue-800">{value}</b></Link>)}
    </div>}
  </>);
}
