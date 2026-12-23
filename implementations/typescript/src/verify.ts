import { globSync, readFileSync } from "node:fs";
import { deepStrictEqual, ok } from "node:assert/strict";
import { parse, replayEvent, run, stringify, supported } from "./portable.js";

let replays = 0;
let count = 0,
  calls = 0;
for (const path of globSync(["../../fixtures/**/*.json","../../properties/fixtures/clone-*.json"])) {
  const source = readFileSync(path, "utf8");
  const corpus = parse(source);
  const expectedRuns = parse(source, false).runs;
  ok(corpus.runs.length);
  for (const [index, example] of corpus.runs.entries()) {
    const expected = expectedRuns[index];
    ok(supported(example.program), path + " unsupported program at index " + index);
    const actual = run({ ...example, budget: example.budget ?? corpus.settings.test_cases });
    deepStrictEqual(
      parse(stringify(actual), false),
      { trace: expected.trace, result: expected.result },
      path + " seed " + example.seed,
    );
    if (example.result.status === "fail") {
      deepStrictEqual(
        parse(stringify(replayEvent(example.program, example.result.blob)), false),
        expected.trace.at(-1),
      );
      replays++;
    }
    count++;
    calls += actual.trace.length;
  }
}
ok(count);
console.log({ count, calls, replays });
