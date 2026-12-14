"use client";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";
import { fmt } from "../../../lib/time";

export default function MyResults() {
  const [list, setList] = useState<any[]>();
  const [error, setError] = useState("");

  useEffect(() => {
    supabase.rpc("my_results").then(({ data, error }) => {
      if (error) setError("Natijalar yuklanmadi: " + error.message);
      else setList(data);
    });
  }, []);

  if (error) return <p className="card text-red-700">{error}</p>;
  if (!list) return <p>Yuklanmoqda…</p>;

  return (<>
    <h1 className="mb-4 text-2xl font-bold">Mening natijalarim</h1>
    {!list.length && <p className="card">Hozircha yechilgan test yo‘q.</p>}
    {list.map((r) => {
      const head = <><b>{r.title}</b>{r.type === "mashq" && ` (${r.attempt_no}-urinish)`}</>;
      if (!r.closed) return <div key={r.id} className="card mb-3">
        <p>{head}</p>
        <p className="text-slate-500">Muddat tugashini kuting ({fmt(r.ends_at)})</p>
      </div>;
      const survey = r.type === "sorov";
      return <details key={r.id} className="card mb-3">
        <summary className="cursor-pointer">{head}{!survey && <span className="ml-2">Ball: {r.score}{r.max > 0 && ` / ${r.max} (${r.percent}%)`}</span>}</summary>
        {r.questions?.map((q: any, i: number) => {
          const scored = !survey && q.kind !== "survey";
          return <div key={q.id} className="mt-3 border-t border-slate-300 pt-3">
            <p className="whitespace-pre-line">{i + 1}. {q.body}</p>
            {scored && <p className={q.got > 0 ? "text-green-700" : "text-red-700"}>{q.got > 0 ? `✓ ${q.got} ball` : "✗ 0 ball"}</p>}
            {q.kind === "open" ? <>
              <p>Javobingiz: {q.answer[0] || "javob berilmagan"}</p>
              {scored && <p>Qabul qilinadigan javoblar: {q.options?.filter((o: any) => o.correct).map((o: any) => o.body).join("; ")}</p>}
            </> : q.options?.map((o: any) => {
              const chosen = q.answer.includes(o.id);
              const color = !scored ? "" : o.correct ? "bg-green-100" : chosen ? "bg-red-100" : "";
              return <p key={o.id} className={`rounded px-2 py-1 ${color}`}>
                {o.body}{chosen && " (siz tanlagan)"}{scored && o.correct && " ✓ to‘g‘ri"}
              </p>;
            })}
          </div>;
        })}
      </details>;
    })}
  </>);
}
