"use client";
import { useEffect, useState } from "react";
import { supabase } from "../lib/auth";

// Faqat admin ko'radi (reyting qatorini bosganda). Eski parol shifrlangan saqlanadi, shuning uchun ko'rsatilmaydi:
// admin yangi parol yozadi. Haqiqiy tekshiruv serverda (admin_update_credentials).
export default function AdminCredentials({ userId }: { userId: string }) {
  const [orig, setOrig] = useState<{ login: string; role: string }>();
  const [login, setLogin] = useState("");
  const [pass, setPass] = useState("");
  const [ask, setAsk] = useState(false);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string }>();

  useEffect(() => {
    supabase.from("profiles").select("login, role").eq("id", userId).single().then(({ data, error }) => {
      if (data) { setOrig(data); setLogin(data.login); } else setMsg({ ok: false, text: error?.message ?? "Foydalanuvchi topilmadi." });
    });
  }, [userId]);

  if (!orig) return msg ? <p className="text-sm text-red-700">{msg.text}</p> : <p className="muted">Yuklanmoqda…</p>;

  const teacher = orig.role === "teacher";
  const newLogin = login.trim().toLowerCase();
  const loginChanged = newLogin !== "" && newLogin !== orig.login;
  const passChanged = pass !== "";
  const what = loginChanged && passChanged ? "Login va parol" : loginChanged ? "Login" : "Parol";

  function check(): string {
    if (loginChanged && !(teacher ? /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(newLogin) : /^[a-z0-9._-]{3,}$/.test(newLogin)))
      return teacher ? "To‘g‘ri email kiriting." : "Login kamida 3 ta lotin harfi yoki raqamdan iborat bo‘lsin.";
    if (passChanged && pass.length < 6) return "Parol kamida 6 ta belgidan iborat bo‘lsin.";
    return "";
  }

  async function confirm() {
    setBusy(true);
    const { error } = await supabase.rpc("admin_update_credentials", {
      p_user: userId, p_login: loginChanged ? newLogin : null, p_password: passChanged ? pass : null,
    });
    setBusy(false); setAsk(false);
    if (error) return setMsg({ ok: false, text: error.message });
    setOrig({ ...orig!, login: loginChanged ? newLogin : orig!.login });
    setLogin(loginChanged ? newLogin : orig!.login); setPass("");
    setMsg({ ok: true, text: `${what} o‘zgartirildi.` });
  }

  return (
    <div>
      <div className="grid gap-x-3 sm:grid-cols-2">
        <label>{teacher ? "Login (email)" : "Login"}
          <input className="input" value={login} autoComplete="off" onChange={(e) => { setLogin(e.target.value); setMsg(undefined); }} /></label>
        <label>Yangi parol
          <input className="input" value={pass} autoComplete="off" placeholder="Yangi parol yozing" onChange={(e) => { setPass(e.target.value); setMsg(undefined); }} /></label>
      </div>
      <p className="muted mb-2">Eski parol shifrlangan saqlanadi va ko‘rsatilmaydi. Yangi parolni yozsangiz, u eskisini almashtiradi.</p>
      {(loginChanged || passChanged) && <button type="button" className="btn" disabled={busy}
        onClick={() => { const e = check(); if (e) setMsg({ ok: false, text: e }); else { setMsg(undefined); setAsk(true); } }}>Saqlash</button>}
      {msg && <p role="status" className={`mt-2 text-sm ${msg.ok ? "text-emerald-700" : "text-red-700"}`}>{msg.text}</p>}

      {ask && <div className="fixed inset-0 z-50 grid place-items-center bg-slate-900/50 p-4" role="dialog" aria-modal="true">
        <div className="card w-full max-w-sm">
          <p className="mb-4 font-medium text-slate-900">{what}ni haqiqatan ham o‘zgartirmoqchimisiz?</p>
          <div className="flex gap-2">
            <button type="button" className="btn" disabled={busy} onClick={confirm}>Ha</button>
            <button type="button" className="btn-ghost !px-4 !py-2" disabled={busy} onClick={() => setAsk(false)}>Yo‘q</button>
          </div>
        </div>
      </div>}
    </div>
  );
}
