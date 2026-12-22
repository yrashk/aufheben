import { globSync, readFileSync } from "node:fs";
import { deepStrictEqual, ok } from "node:assert/strict";
import { parse, run, stringify, supported } from "./portable.js";

let count = 0,
  skipped = 0,
  calls = 0;
for (const path of globSync("../../fixtures/**/*.json")) {
  const source = readFileSync(path, "utf8");
  const corpus = parse(source);
  const expectedRuns = parse(source, false).runs;
  ok(corpus.runs.length);
  for (const [index, example] of corpus.runs.entries()) {
    const expected = expectedRuns[index];
    if (!supported(example.program)) {
      skipped++;
      continue;
    }
    const actual = run({ ...example, budget: example.budget ?? corpus.settings.test_cases });
    deepStrictEqual(
      parse(stringify(actual), false),
      { trace: expected.trace, result: expected.result },
      path + " seed " + example.seed,
    );
    count++;
    calls += actual.trace.length;
  }
}
ok(count);
console.log({ count, calls, skipped });
