"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { signIn } from "../../lib/auth";
import AuthShell from "../../components/AuthShell";

export default function Login() {
  const router = useRouter();
  const [error, setError] = useState("");
  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const { error } = await signIn(String(f.get("id")), String(f.get("password")));
    if (error) setError("Login (email) yoki parol noto‘g‘ri.");
    else router.push("/dashboard");
  }
  return (
    <AuthShell title="Tizimga kirish" subtitle="Login yoki email va parolingizni kiriting.">
      <form onSubmit={submit} className="card">
        <label>Login yoki email<input name="id" required className="input" /></label>
        <label>Parol<input name="password" type="password" required className="input" /></label>
        {error && <p className="mb-3 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}
        <button className="btn w-full">Kirish</button>
        <p className="muted mt-4 text-center">Akkaunt yo‘qmi? <Link href="/register" className="font-medium text-indigo-700 hover:underline">Ro‘yxatdan o‘tish</Link></p>
      </form>
    </AuthShell>
  );
}
