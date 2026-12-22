import { describe, test, expect } from "vitest";
import * as hegel from "@hegeldev/hegel";
import * as gs from "@hegeldev/hegel/generators";
import type { Generator } from "@hegeldev/hegel/generators";

const deterministic = { derandomize: true, database: hegel.Database.disabled };

type Tree = number | Tree[];

function leaves(tree: Tree): number {
  return Array.isArray(tree) ? tree.reduce<number>((n, child) => n + leaves(child), 0) : 1;
}

function depth(tree: Tree): number {
  return Array.isArray(tree) ? 1 + Math.max(0, ...tree.map(depth)) : 0;
}

const trees = (options?: gs.RecursiveOptions): Generator<Tree> =>
  gs.recursive<Tree>(
    gs.integers({ minValue: 0, maxValue: 10 }),
    (children) => gs.arrays(children, { minSize: 1, maxSize: 4 }),
    options,
  );
describe("gs.recursive()", () => {
  test("generates trees within the leaf and depth limits", () => {
    let branched = 0;
    hegel.test(
      (tc) => {
        const tree = tc.draw(trees({ maxDepth: 3, maxLeaves: 8 }));
        expect(leaves(tree)).toBeLessThanOrEqual(8);
        expect(depth(tree)).toBeLessThanOrEqual(3);
        if (Array.isArray(tree)) branched++;
      },
      { testCases: 200, ...deterministic },
    );
    expect(branched).toBeGreaterThan(0);
  });

  test("maxDepth 0 generates only leaves", () =>
    hegel.test(
      (tc) => {
        expect(typeof tc.draw(trees({ maxDepth: 0 }))).toBe("number");
      },
      { testCases: 30, ...deterministic },
    ));

  test("a branch function of one child is repriced, not stuck at single leaves", () => {
    const chains = gs.recursive<Tree>(gs.just(0), (children) => children.map((c) => [c]));
    let longest = 0;
    hegel.test(
      (tc) => {
        longest = Math.max(longest, depth(tc.draw(chains)));
      },
      { testCases: 200, ...deterministic },
    );
    expect(longest).toBeGreaterThan(3);
  });

  test("a recursive generator nested in another's sub-values leaves its budget alone", () => {
    const inner = (outer: Generator<Tree>) =>
      gs.recursive<Tree>(outer, (children) => gs.arrays(children, { minSize: 2, maxSize: 3 }));
    const nested = gs.recursive<Tree>(gs.just(1), inner, { maxLeaves: 3 });
    hegel.test(
      (tc) => {
        expect(leaves(tc.draw(nested))).toBeGreaterThanOrEqual(1);
      },
      { testCases: 200, ...deterministic },
    );
  });

  test("is drawn inside a composite and in a filter", () =>
    hegel.test(
      (tc) => {
        const pair = tc.draw(
          gs.composite((tc) => [tc.draw(trees({ maxLeaves: 4 })), tc.draw(trees())]),
        );
        expect(pair).toHaveLength(2);
        const tree = tc.draw(trees({ maxLeaves: 4 }).filter((tree) => leaves(tree) <= 4));
        expect(leaves(tree)).toBeLessThanOrEqual(4);
      },
      { testCases: 50, ...deterministic },
    ));

  test("rejects invalid limits", () => {
    expect(() => trees({ maxDepth: -1 })).toThrow("maxDepth must be an integer >= 0, got -1");
    expect(() => trees({ maxLeaves: 0 })).toThrow("maxLeaves must be an integer >= 1, got 0");
    expect(() => trees({ maxLeaves: 1.5 })).toThrow("maxLeaves must be an integer >= 1");
  });

});
