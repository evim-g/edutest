import { Logo, PartnerLogos } from "./Brand";
import { BRAND } from "../lib/brand";

export default function AuthShell({ title, subtitle, children }: { title: string; subtitle?: string; children: React.ReactNode }) {
  return (
    <div className="min-h-dvh lg:grid lg:grid-cols-[1.05fr_1fr]">
      <aside className="hidden flex-col justify-between bg-gradient-to-br from-slate-900 via-indigo-950 to-indigo-900 p-10 text-white lg:flex">
        <div className="flex items-center gap-3"><Logo size={44} /><div><p className="text-xl font-semibold">EduTest</p><p className="text-xs text-indigo-200">{BRAND.short} · {BRAND.schoolName}</p></div></div>
        <div>
          <h2 className="max-w-md text-3xl font-semibold leading-tight text-white">Bilimingizni sinang, natijangizni kuzating.</h2>
          <p className="mt-3 max-w-md text-indigo-200">Nazorat, mashq va so‘rovnomalar bir joyda. Natijalar foizda hisoblanadi, reyting esa har oy yangilanadi.</p>
        </div>
        <PartnerLogos dark />
      </aside>
      <main className="flex min-h-dvh items-center justify-center p-4 sm:p-8 lg:min-h-0">
        <div className="w-full max-w-md">
          <div className="mb-6 flex items-center gap-3 lg:hidden"><Logo size={36} /><div><p className="font-semibold text-slate-900">EduTest</p><p className="muted text-xs">{BRAND.short} · {BRAND.schoolName}</p></div></div>
          <h1 className="text-2xl">{title}</h1>
          {subtitle && <p className="muted mb-5 mt-1">{subtitle}</p>}
          <div className="mt-5">{children}</div>
          <div className="mt-8 flex justify-center lg:hidden"><PartnerLogos /></div>
        </div>
      </main>
    </div>
  );
}
