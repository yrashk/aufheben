import { createInterface } from "node:readline";
import { dispatch, parse, stringify } from "./portable.js";
for await (const line of createInterface({ input: process.stdin })) {
  try {
    console.log(stringify(dispatch(parse(line))));
  } catch (e) {
    console.log(JSON.stringify({ error: String(e) }));
  }
}
