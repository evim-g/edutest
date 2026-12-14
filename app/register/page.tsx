"use client";
import { useRouter } from "next/navigation";
import { useState } from "react";
import Link from "next/link";
import { signUp, SignUp } from "../../lib/auth";
import AuthShell from "../../components/AuthShell";

const SUBJECTS = ["Matematika", "Ona tili", "Adabiyot", "Ingliz tili", "Fizika", "Kimyo", "Biologiya", "Tarix", "Informatika", "Boshqa"];

export default function Register() {
  const router = useRouter();
  const [role, setRole] = useState<SignUp["role"]>();
  const [info, setInfo] = useState<SignUp>();
  const [subject, setSubject] = useState(SUBJECTS[0]);
  const [error, setError] = useState("");
  const teacher = role === "teacher";

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setError("");
    const v = Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>;
    if (!info) {
      return setInfo({
        role: role!, first_name: v.first_name.trim(), last_name: v.last_name.trim(),
        ...(teacher
          ? { school: v.school, subject: subject === "Boshqa" ? v.other : subject }
          : { grade: Number(v.grade), letter: v.letter.toUpperCase() }),
      });
    }
    if (!teacher && !/^[a-z0-9._-]{3,}$/i.test(v.id)) return setError("Login kamida 3 ta lotin harfi yoki raqamdan iborat bo‘lsin.");
    const { error } = await signUp(v.id, v.password, info);
    if (error) setError("Akkaunt yaratilmadi: " + error.message);
    else router.push("/dashboard");
  }

  const field = (name: string, label: string, props: React.InputHTMLAttributes<HTMLInputElement> = {}) => (
    <label key={name}>{label}<input name={name} required className="input" {...props} /></label>
  );

  return (
    <AuthShell title="Ro‘yxatdan o‘tish" subtitle={role ? (info ? "Kirish ma’lumotlarini belgilang." : "Shaxsiy ma’lumotlaringizni kiriting.") : "Rolingizni tanlang."}>
      {!role ? (
        <div className="grid gap-3 sm:grid-cols-2">
          <button className="card text-left transition hover:border-indigo-400 hover:shadow" onClick={() => setRole("teacher")}><b className="block text-slate-900">O‘qituvchi</b><span className="muted">Test yaratish va natijalarni kuzatish</span></button>
          <button className="card text-left transition hover:border-indigo-400 hover:shadow" onClick={() => setRole("student")}><b className="block text-slate-900">O‘quvchi</b><span className="muted">Test yechish va reytingda qatnashish</span></button>
        </div>
      ) : (
        <form onSubmit={submit} className="card" key={info ? 2 : 1}>
          {!info ? (<>
            {field("first_name", "Ism")}
            {field("last_name", "Familiya")}
            {teacher ? (<>
              {field("school", "Maktab nomi")}
              <label>Fan<select className="input" value={subject} onChange={(e) => setSubject(e.target.value)}>
                {SUBJECTS.map((s) => <option key={s}>{s}</option>)}
              </select></label>
              {subject === "Boshqa" && field("other", "Fan nomi")}
            </>) : (<>
              {field("grade", "Sinf", { type: "number", min: 1, max: 11 })}
              {field("letter", "Sinf harfi", { maxLength: 1 })}
            </>)}
          </>) : (<>
            {field("id", teacher ? "Google email" : "Login", { type: teacher ? "email" : "text" })}
            {field("password", "Parol", { type: "password", minLength: 6 })}
          </>)}
          {error && <p className="mb-3 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}
          <button className="btn w-full">{info ? "Akkaunt yaratish" : "Keyingi"}</button>
        </form>
      )}
      <p className="muted mt-4 text-center">Akkauntingiz bormi? <Link href="/login" className="font-medium text-indigo-700 hover:underline">Kirish</Link></p>
    </AuthShell>
  );
}
