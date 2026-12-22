import { createInterface } from "node:readline";
import { run, parse, stringify } from "./portable.js";
for await (const line of createInterface({ input: process.stdin })) {
  try {
    console.log(stringify(run(parse(line))));
  } catch (e) {
    console.log(JSON.stringify({ error: String(e) }));
  }
}
