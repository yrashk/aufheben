// Use the public entry points built from a pinned, unmodified source snapshot.
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
const entry = pathToFileURL(process.argv[2] + "/dist/");
const h = await import(new URL("index.js", entry));
const g = await import(new URL("generators/node.js", entry));
const failure = new Error("baseline predicate");
function check({ program: p, seed, budget, blob }) {
  const trace = [];
  const integers = (minValue = p.lo, maxValue = p.hi) => g.bigIntegers({ minValue, maxValue });
  const body = (tc) => {
    const event = { draws: [], verdict: "interrupted" };
    trace.push(event);
    const draw = (gen) => tc.draw(gen);
    let x = 0n,
      draws;
    switch (p.kind) {
      case "boolean":
        draws = [draw(g.booleans())];
        break;
      case "weighted":
        draws = [draw(g.weightedBooleans(p.p))];
        break;
      case "integer":
        x = draw(integers());
        draws = [x];
        break;
      case "affine":
        x = draw(integers().map((n) => n * p.scale + p.offset));
        draws = [x];
        break;
      case "dependent": {
        const a = draw(integers()),
          b = draw(integers());
        draws = [a, b, draw(integers(a < b ? a : b, a < b ? b : a))];
        break;
      }
      case "list": {
        const xs = draw(g.arrays(integers(), { minSize: p.minimum, maxSize: p.maximum }));
        x = xs.reduce((a, b) => a + b, 0n);
        draws = [xs];
        break;
      }
      default:
        throw Error("unsupported");
    }
    event.draws = draws;
    event.verdict = "pass";
    if ((p.even_only && x % 2n) || (p.multiple_of && x % p.multiple_of)) {
      event.verdict = "reject";
      tc.assume(false);
    }
    if (p.fail_at !== undefined && x >= p.fail_at && x <= (p.fail_through ?? x)) {
      event.verdict = "fail";
      throw failure;
    }
  };
  const runner = new h.Hegel(body).settings({
    seed,
    testCases: budget,
    database: h.Database.disabled,
    derandomize: false,
    reportMultipleFailures: false,
    stopOnFirstFailure: true,
    printBlob: false,
    phases: [h.Phase.Generate, h.Phase.Shrink],
    verbosity: h.Verbosity.Quiet,
    suppressHealthCheck: p.suppress_filter ? [h.HealthCheck.FilterTooMuch] : [],
  });
  if (blob) runner.reproduceFailure(blob);
  let status = "pass";
  try {
    runner.runSync();
  } catch (e) {
    if (e === failure) status = "fail";
    else if (/FilterTooMuch|filter_too_much/i.test(String(e))) status = "health_check";
    else if (/Unsatisfiable/i.test(String(e))) status = "unsatisfiable";
    else throw e;
  }
  return { trace, status };
}
console.log(JSON.stringify({ runtime: process.version, core: h.engineVersion() }));
for await (const line of createInterface({ input: process.stdin })) {
  try {
    const data = JSON.parse(line, (k, x, ctx) =>
      ["seed", "lo", "hi", "fail_at", "fail_through", "multiple_of", "scale", "offset"].includes(k)
        ? BigInt(ctx.source)
        : x,
    );
    console.log(
      JSON.stringify(check(data), (_, v) => (typeof v === "bigint" ? JSON.rawJSON(String(v)) : v)),
    );
  } catch (e) {
    console.log(JSON.stringify({ error: String(e) }));
  }
}
