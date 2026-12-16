const TOP = [["🥇", "from-amber-50 to-white border-amber-200"], ["🥈", "from-slate-100 to-white border-slate-300"], ["🥉", "from-orange-50 to-white border-orange-200"]];

// onClick va children faqat admin uchun: qatorni bosganda pastida qo'shimcha panel ochiladi
export default function RankRow({ place, total, name, info, value, scored, me, big, onClick, children }:
  { place: number; total: number; name: string; info: string; value: React.ReactNode; scored: boolean; me?: boolean; big?: boolean;
    onClick?: () => void; children?: React.ReactNode }) {
  const top = scored ? TOP[place - 1] : undefined;
  const you = me && <span className="badge badge-indigo ml-2">Siz</span>;
  const click = onClick ? " cursor-pointer" : "";
  if (big && top) return (
    <li onClick={onClick} className={`flex flex-col gap-1 rounded-xl border bg-gradient-to-br p-4 shadow-sm ${top[1]} ${me ? "ring-2 ring-indigo-400" : ""}${click}`}>
      <span className="text-3xl">{top[0]}</span>
      <b className="text-slate-900">{name}{you}</b>
      <small className="text-slate-500">{info}</small>
      <span className="mt-1 text-xl font-semibold text-indigo-700">{value}</span>
      {children && <div className="mt-2 cursor-default" onClick={(e) => e.stopPropagation()}>{children}</div>}
    </li>
  );
  return (
    <li className={`mb-1.5 rounded-lg border ${me ? "border-indigo-300 bg-indigo-50" : "border-slate-200 bg-white"}`}>
      <div onClick={onClick} className={`flex items-center gap-3 px-3 py-2.5${click}`}>
        <b className="w-9 text-center text-slate-500">{top ? top[0] : place}</b>
        <span className="mr-auto min-w-0"><span className="font-medium text-slate-900">{name}</span>{you}<small className="block truncate text-slate-500">{info}</small></span>
        <span className="text-right font-semibold text-slate-900">{value}</span>
      </div>
      {children && <div className="border-t border-slate-200 px-3 py-3">{children}</div>}
    </li>
  );
}
