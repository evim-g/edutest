import type { Question } from "./parser";

export function serializeTest(questions: Question[]): string {
  const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
  return questions
    .map((q, qIdx) => {
      const lines = q.body.split("\n");
      if (q.level) lines[lines.length - 1] += ` [${q.level}]`;
      const out: string[] = [`${qIdx + 1}. ${lines[0]}`, ...lines.slice(1)];
      if (q.kind === "open") {
        const accepted = q.options.map((o) => o.body).filter(Boolean).join("; ");
        if (accepted) out.push(`Qabul: ${accepted}`);
        return out.join("\n");
      }
      q.options.forEach((o, i) => out.push(`${o.points > 0 ? "*" : ""}${letters[i] ?? i + 1}) ${o.body}`));
      return out.join("\n");
    })
    .join("\n\n");
}
