# F533 · Mixed tuple order

The [nine subsets](../../../properties/README.md#mixed-tuple-order-f533)
extend F513–514. At d5c3c738 native/database.rs 327–374 preserves the
integer and float records. Native blob.rs 99–107 selects the shorter
envelope. The pinned Python replay checks the two tuple comparisons.

Integrity at 2⁵³ + 1 rules out rounding plain JSON integers. The recovery
probe used a nested midpoint before the NaN. Removing the midpoint,
Boolean suffix and one wrapper left the two-field witness at 2⁶⁵ + 1.
The wildcard probe found that only changing the threshold type exposed
Kotlin's parse error. Lua also rejected tagged choices paired with a
float. Verify each failure against the integral control on the same tape.
These are deterministic, serial replay contracts. Concurrent delivery,
resource exhaustion, security, cross-version migration and distributed
coordination remain outside the model.
