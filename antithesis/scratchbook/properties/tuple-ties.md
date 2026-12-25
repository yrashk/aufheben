# F534 · Typed zero slots

The [five subsets](../../../properties/README.md#tuple-ties-f534) extend
float-product. At d5c3c738 native/database.rs 327–375 distinguishes
integer and float records and blob.rs 99–107 selects the envelope.
The recovery witness AAQAAAACAAAAEAAA8D8ACgEAAAAAAgAAAAAAAACAAQE=
keeps the midpoint, two zeros and Boolean needed for these interactions.
The integrity probe also exercised a leading 2⁵³ + 1 and the wildcard
probe an unordered suffix. F533 separately covers exact large integer
order and NaN reachability. Neither extra field is required to expose
type confusion. Error text and cross-version compatibility remain open.
