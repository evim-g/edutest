const TOP = [
  ["🥇", "linear-gradient(90deg,#f6d365,#fff3b0)"],
  ["🥈", "linear-gradient(90deg,#c9d1d9,#f4f6f8)"],
  ["🥉", "linear-gradient(90deg,#d99a6c,#f6dcc4)"],
];
// p: 0 (eng yuqori) .. 1 (eng past)
function color(p: number) {
  const alpha = 0.55 - 0.35 * p;
  if (p <= 0.1) return `hsl(140 75% 45% / ${alpha})`;
  if (p <= 0.7) return `hsl(215 85% 55% / ${alpha})`;
  const k = Math.min(1, (p - 0.7) / 0.3);
  return `hsl(${50 - 50 * k} ${95 - 25 * k}% 50% / ${0.5 - 0.15 * k})`;
}

export default function RankRow({ place, total, name, info, value, scored }:
  { place: number; total: number; name: string; info: string; value: React.ReactNode; scored: boolean }) {
  const top = scored ? TOP[place - 1] : undefined;
  return (
    <li className="mb-2 flex items-center gap-3 rounded-md border border-slate-300 p-3" style={{ background: top ? top[1] : color(place / total) }}>
      <b className="w-10">{top ? top[0] : place}</b>
      <span className="mr-auto">{name}<small className="block">{info}</small></span>
      <span className="text-right font-bold">{value}</span>
    </li>
  );
}
