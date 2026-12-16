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
  if (!list) return <p className="muted">Yuklanmoqda…</p>;

  return (<>
    {!list.length && <p className="card">Hozircha yechilgan test yo‘q.</p>}
    {list.map((r) => {
      const head = <><b>{r.title}</b>{r.type === "mashq" && ` (${r.attempt_no}-urinish)`}</>;
      if (!r.visible) return <div key={r.id} className="card mb-3">
        <p>{head}</p>
        <p className="muted">{r.type === "mashq" ? "Urinish yakunlanmagan. Yakunlaganingizdan so‘ng natija shu yerda ko‘rinadi." : `Muddat tugashini kuting (${fmt(r.ends_at)})`}</p>
      </div>;
      const survey = r.type === "sorov";
      return <details key={r.id} className="card mb-3">
        <summary className="cursor-pointer">{head}{!survey && <span className="badge badge-indigo ml-2">Ball: {r.score}{r.max > 0 && ` / ${r.max} (${r.percent}%)`}</span>}</summary>
        {!r.closed && !survey && <p className="muted mt-2">To‘g‘ri javoblar test muddati tugagach ko‘rsatiladi.</p>}
        {r.questions?.map((q: any, i: number) => {
          const scored = !survey && q.kind !== "survey";
          return <div key={q.id} className="mt-3 border-t border-slate-200 pt-3">
            <p className="whitespace-pre-line">{i + 1}. {q.body}</p>
            {scored && <p className={q.got > 0 ? "text-green-700" : "text-red-700"}>{q.got > 0 ? `✓ ${q.got} ball` : "✗ 0 ball"}</p>}
            {q.kind === "open" ? <>
              <p>Javobingiz: {q.answer[0] || "javob berilmagan"}</p>
              {scored && r.closed && <p>Qabul qilinadigan javoblar: {q.options?.filter((o: any) => o.correct).map((o: any) => o.body).join("; ")}</p>}
            </> : q.options?.map((o: any) => {
              const chosen = q.answer.includes(o.id);
              const color = !scored ? "" : r.closed ? (o.correct ? "bg-green-100" : chosen ? "bg-red-100" : "") : chosen ? (q.got > 0 ? "bg-green-100" : "bg-red-100") : "";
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
