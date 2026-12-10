"use client";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { signIn } from "../../lib/auth";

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
    <main className="mx-auto max-w-md p-4">
      <h1 className="my-6 text-2xl font-bold">EduTest</h1>
      <form onSubmit={submit} className="card">
        <label>Login yoki email<input name="id" required className="input" /></label>
        <label>Parol<input name="password" type="password" required className="input" /></label>
        {error && <p className="mb-3 text-red-700">{error}</p>}
        <button className="btn">Kirish</button>
        <Link href="/register" className="ml-4 text-blue-800 underline">Ro‘yxatdan o‘tish</Link>
      </form>
    </main>
  );
}
