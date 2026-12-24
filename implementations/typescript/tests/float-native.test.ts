import { test, expect } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";
import { readFileSync } from "node:fs";
import { bits } from "../dist/floats.js";
import { encode, decode } from "../dist/blob.js";

const corpus = JSON.parse(
  readFileSync(new URL("../../../properties/reports/mixed-replay.json", import.meta.url), "utf8"),
);
for (const { length, blob, prefix, draws } of corpus.runs) {
  test("replay oracle mixed tape with encoding " + prefix, () => {
    const options = { minSize: length, maxSize: length };
    const attempts: unknown[] = [];
    const result = hegel.replay((tc) => {
      const x = tc.draw(gs.floats({ width: 32, minValue: 0.5, maxValue: 1.5 }));
      const bytes = tc.draw(gs.binary(options));
      const text = tc.draw(gs.text({ ...options, alphabet: "🙂" }));
      attempts.push([
        ["f64", bits(x).toString(16).padStart(16, "0")],
        ["bytes", Buffer.from(bytes).toString("base64")],
        text,
      ]);
      throw Error("failure");
    }, blob);
    expect(attempts).toEqual([draws]);
    expect(result.error).toEqual(Error("failure"));
    const extra = Buffer.concat([Buffer.from(blob, "base64"), Buffer.of(0)]);
    expect(decode(extra.toString("base64"))).toEqual(decode(blob));
    expect(() => decode(extra.subarray(0, -2).toString("base64"))).toThrow();
  });
}

test("binary32 replay returns a rounded value while retaining its original binary64 choice", () => {
  const raw = bits(1 + 2 ** -25);
  const outcome = hegel.replay(
    (tc) => {
      const value = tc.draw(gs.floats({ width: 32 }));
      throw Error(String(value));
    },
    encode([{ bits: raw }]),
  );
  expect(outcome.error).toEqual(Error("1"));
  expect(outcome.tc.nodes[0].value).toEqual({ bits: raw });
});
test("signed zero and NaN payloads survive choice replay", () => {
  for (const raw of [0x8000000000000000n, 0xfff0000000000001n, 0x7ff8123456789abcn]) {
    const blob = encode([{ bits: raw }]);
    const outcome = hegel.replay((tc) => {
      const v = tc.draw(gs.floats());
      if (Number.isNaN(v) || Object.is(v, -0)) throw Error("expected exceptional value");
    }, blob);
    expect(outcome.tc.nodes[0].value).toEqual({ bits: raw });
    expect(() => hegel.replay((tc) => tc.draw(gs.floats({ minValue: 1 })), blob)).toThrow(
      /invalid float/,
    );
  }
});

test("overflow replay distinguishes the ceiling from its rounding plateau", () => {
  for (const [blob, maxValue, expected] of [
    ["AAEAAAAC/////////8c=", -0, -0],
    ["AAEAAAAC/////////8c=", -(2 ** 74), -(2 ** 74)],
    ["AAEAAAAC/v///////8c=", -(2 ** 74), -(2 ** 76)],
  ] as const) {
    const run = (invert: boolean) => hegel.replay(tc => {
      const x = tc.draw(gs.floats({ width: 32, maxValue }));
      if (Object.is(x, expected) !== invert) throw Error("matched");
    }, blob);
    expect(run(false).error).toEqual(Error("matched"));
    expect(() => run(true)).toThrow(/did not reproduce/);
  }
});
