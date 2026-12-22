import { describe, test, expect, expectTypeOf } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";

describe("gs.tuples()", () => {
  test("generates 2-tuples with correct types", () =>
    hegel.test(
      (tc) => {
        const [n, b] = tc.draw(
          gs.tuples(gs.integers({ minValue: 0, maxValue: 10 }), gs.booleans()),
        );
        expect(typeof n).toBe("number");
        expect(n).toBeGreaterThanOrEqual(0);
        expect(n).toBeLessThanOrEqual(10);
        expect(typeof b).toBe("boolean");
      },
      { testCases: 50 },
    ));

  test("all basic with transforms: transforms applied per-position", () =>
    hegel.test(
      (tc) => {
        const g1 = gs.integers({ minValue: 0, maxValue: 10 }).map((x) => x * 2);
        const g2 = gs.integers({ minValue: 0, maxValue: 5 });
        const [a, b] = tc.draw(gs.tuples(g1, g2));
        expect(a % 2).toBe(0);
        expect(a).toBeGreaterThanOrEqual(0);
        expect(a).toBeLessThanOrEqual(20);
        expect(b).toBeGreaterThanOrEqual(0);
        expect(b).toBeLessThanOrEqual(5);
      },
      { testCases: 30 },
    ));

  test("non-basic: filtered elements use composite tuple path", () =>
    hegel.test(
      (tc) => {
        const filtered = gs.integers({ minValue: 0, maxValue: 10 }).filter((x) => x > 5);
        const [n, b] = tc.draw(gs.tuples(filtered, gs.booleans()));
        expect(n).toBeGreaterThan(5);
        expect(n).toBeLessThanOrEqual(10);
        expect(typeof b).toBe("boolean");
      },
      { testCases: 50 },
    ));
});
