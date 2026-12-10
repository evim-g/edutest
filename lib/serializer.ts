import type { Option, Question } from "./parser";

export function serializeTest(questions: Question[]): string {
  const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";

  return questions
    .map((q, qIdx) => {
      const [firstLine = "", ...extraBodyLines] = q.body.split("\n");
      const out: string[] = [`${qIdx + 1}. ${firstLine}`, ...extraBodyLines];

      if (q.kind === "open") {
        const accepted = q.options
          .map((o: Option) => (o.points === 1 ? o.body : `${o.body} (${o.points})`))
          .join("; ");
        if (accepted) out.push(`Qabul: ${accepted}`);
        return out.join("\n");
      }

      const positiveOptions = q.options
        .map((o, i) => ({
          letter: letters[i] ?? String(i + 1),
          points: o.points,
        }))
        .filter((x) => x.points > 0);

      const useStarForSingle =
        q.kind === "single" && positiveOptions.length === 1 && q.score_mode === "max";

      q.options.forEach((o, i) => {
        const letter = letters[i] ?? String(i + 1);
        if (useStarForSingle && o.points > 0) {
          const scorePart = o.points === 1 ? "" : ` (${o.points})`;
          out.push(`*${letter}) ${o.body}${scorePart}`);
        } else {
          out.push(`${letter}) ${o.body}`);
        }
      });

      if (!useStarForSingle && positiveOptions.length > 0) {
        const qabulStr = positiveOptions
          .map((x) => `${x.letter} (${x.points})`)
          .join("; ");
        out.push(`Qabul: ${qabulStr}`);
      }

      const autoMode: Question["score_mode"] =
        q.kind === "multi" || positiveOptions.length > 1 ? "sum" : "max";

      if (q.score_mode !== autoMode) {
        out.push(
          q.score_mode === "sum" ? "[Hisoblash: qo'shiladi]" : "[Hisoblash: eng balandi]"
        );
      }

      return out.join("\n");
    })
    .join("\n\n");
}