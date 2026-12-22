// Compare a single replayed choice with the bits observed in the callback.
import { pathToFileURL } from "node:url";
import { strict as assert } from "node:assert";
const entry = pathToFileURL(process.argv[2] + "/dist/");
const h = await import(new URL("index.js", entry));
const g = await import(
  new URL(process.argv[3] === "--native" ? "generators.js" : "generators/node.js", entry)
);
const options = {
  testCases: 1,
  seed: 0n,
  database: h.Database.disabled,
  verbosity: h.Verbosity?.Quiet,
};
for (const maxSize of [0, 1]) {
  let text, error;
  try {
    h.test((tc) => {
      text = tc.draw(g.text({ alphabet: "", maxSize }));
    }, options);
  } catch (e) {
    error = String(e);
  }
  console.log({ maxSize, text, error });
  if (maxSize === 0) assert.equal(text, "");
  else assert.match(error, /No valid characters/);
}
const input = Buffer.from("7fff257d70174927", "hex");
function hex(x) {
  const out = Buffer.alloc(8);
  out.writeDoubleBE(x);
  return out.toString("hex");
}
assert.equal(hex(input.readDoubleBE()), input.toString("hex"));
const tape = Buffer.concat([Buffer.of(0, 1, 0, 0, 0, 2), Buffer.from(input).reverse()]);
for (const width of [32, 64]) {
  const marker = Error("failure"),
    calls = [];
  const runner = new h.Hegel((tc) => {
    calls.push(hex(tc.draw(g.floats({ width }))));
    throw marker;
  })
    .settings(options)
    .reproduceFailure(tape.toString("base64"));
  try {
    runner.runSync();
  } catch (e) {
    if (e !== marker) throw e;
  }
  console.log({ width, input: input.toString("hex"), calls });
  assert.deepEqual(calls, ["7ff8000000000000"]);
}
