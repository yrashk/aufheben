# Public address replay

The [inventory](../existing-assertions.md) at ddafd392 lacked Python
public constructor histories. Pinned [IP selection and network mapping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L564-L647)
and [UUID dispatch](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L650-L682)
give distinct consumers of a common recording.

* F443 recovery. Seed 301 and budget one save false, zero, zero and
  seven as `AXicY2FgYGBkYOACYgZUih0AAk8ALg==`. Compare masking after
  consuming the flag with a missing suffix after IPv6. Replace the blob
  by seed seven's true and eight to remove the UUID words.
* F444 integrity. Replay zero through five and move the version selector.
  Mutate the special network index from two to six and expect 192.0.0.3
  in place of 100.64.0.3. Widen 8000::2/128 to a /116 above 2¹²⁷
  then move the network to exclude that address.
* F445 wildcard, open diagnostic. Pass 1.0 through UUID validation.
  The native shift loses the original conversion error and note.

[Driver](../../../baselines/python_history.py#L1311-L1326),
[model](../../../properties/public_history.py#L2871-L2965),
[primary](../../../properties/reports/public-addresses.json)
and [fresh](../../../properties/reports/public-addresses-fresh.json).
Scope is generate-only with explicit replay. No live network access
or distribution claims.
