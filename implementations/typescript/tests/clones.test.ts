import { expect, test } from "vitest";
import { execute, replay, type TestCase } from "@hegeldev/hegel";
import { bigIntegers, booleans } from "@hegeldev/hegel/generators";
import { decode, encode } from "../dist/blob.js";

const integer = bigIntegers({ minValue: 0n, maxValue: 100n });
test("nested scalar failures shrink by invoking the callback and reproduce independently", () => {
  const property = (limit: bigint) => (tc: TestCase) => {
    const x = tc.clone().clone().draw(integer);
    if (x >= limit) throw x;
  };
  for (let seed = 1; seed <= 16; seed++) {
    let incomplete = 0;
    const result = execute(property(17n), { seed, testCases: 50 }, (out) => {
      if (out.verdict === "interrupted") incomplete++;
    });
    if (result.status !== "fail") throw Error("expected a counterexample");
    expect(incomplete).toBeGreaterThan(0);
    expect(decode(result.blob)).toEqual([{ clone: [{ clone: [17n] }] }]);
    expect(replay(property(17n), result.blob)).toMatchObject({ error: 17n });
    expect(() => replay(property(18n), result.blob)).toThrow(
      "did not reproduce",
    );
  }
});

test("sibling replay uses creation order even if the second child draws first", () => {
  const blob = encode([{ clone: [9n] }, { clone: [4n] }]);
  const hit = replay((tc) => {
    const a = tc.clone(),
      b = tc.clone();
    throw [b.draw(integer), a.draw(integer)];
  }, blob);
  expect(hit).toMatchObject({ error: [4n, 9n] });
  expect(() => replay((tc) => tc.clone().draw(booleans()), blob)).toThrow(
    "boolean choice",
  );
  expect(() => replay((tc) => tc.clone().clone(), blob)).toThrow(
    "child stream",
  );
  expect(() =>
    replay((tc) => tc.clone().draw(integer), encode([{ clone: [] }])),
  ).toThrow("integer choice");
});

test("child pair with a constant first draw still probes the second upper limit", () => {
  const visited: bigint[] = [];
  const result = execute(
    (tc) => {
      const child = tc.clone().clone();
      child.draw(bigIntegers({ minValue: 0n, maxValue: 0n }));
      const y = child.draw(bigIntegers({ minValue: 0n, maxValue: 32n }));
      visited.push(y);
      if (y <= 1n) throw y;
    },
    { seed: 14670109992689813773n, testCases: 1 },
  );
  expect(result).toMatchObject({ status: "fail", error: 0n });
  expect(visited).toContain(32n);
});

test("mutations select direct and primitive spans for repeated parent draws", () => {
  const seen: bigint[] = [];
  execute(
    (tc) => {
      const child = tc.clone(),
        bit = bigIntegers({ minValue: 0n, maxValue: 1n });
      tc.draw(bit);
      seen.push(tc.draw(bit));
      tc.draw(booleans());
      tc.draw(booleans());
      child.draw(bit);
    },
    { seed: 1363374988791113145n, testCases: 31 },
  );
  expect(seen[17]).toBe(0n);
});
