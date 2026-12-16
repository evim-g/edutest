"use client";
import { useState } from "react";
import { BRAND } from "../lib/brand";

function Img({ src, alt, size, fallback }: { src: string; alt: string; size: number; fallback: React.ReactNode }) {
  const [bad, setBad] = useState(false);
  if (bad) return <>{fallback}</>;
  // eslint-disable-next-line @next/next/no-img-element
  return <img src={src} alt={alt} height={size} style={{ height: size, width: "auto", maxWidth: size * 3 }} onError={() => setBad(true)} />;
}

export function Logo({ size = 200}: { size?: number }) {
  return <Img src={BRAND.school} alt={BRAND.schoolName} size={200}
    fallback={<span className="grid place-items-center rounded-xl bg-indigo-600 font-bold text-white" style={{ height: size, width: size }}>EV</span>} />;
}

// Hamkor/tuzilma logotiplari uchun slotlar. Fayl yo'q bo'lsa, xatosiz bo'sh belgi chiqadi.
export function PartnerLogos({ size = 100, dark = false }: { size?: number; dark?: boolean }) {
  const slots = [[BRAND.parliament, "Maktab parlamenti"], [BRAND.committee, "Raqamli va innovatsion texnologiyalar qo‘mitasi"]];
  return (
    <div className="flex items-center gap-3">
      {slots.map(([src, name]) => (
        <span key={src} title={name} className="flex items-center rounded-lg bg-indigo-950 p-1.5">
          <Img src={src} alt={name} size={size}
            fallback={<span className={`grid place-items-center rounded-lg border border-dashed px-2 text-[10px] ${dark ? "border-white/30 text-white/60" : "border-slate-300 text-slate-400"}`} style={{ height: size, minWidth: size }}>Logo</span>} />
        </span>
      ))}
    </div>
  );
}
