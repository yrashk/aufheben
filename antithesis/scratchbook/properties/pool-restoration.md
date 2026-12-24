# F527 · Restoring borrowed entries

Pinned d5c3c738 Python stateful.py 1043–1081 restores pending IDs in a
finally block. Native core state.rs 1679–1709 tracks removals independently
of insertion order. Lines 3095–3196 admit an unused ID in the family
window, then resolve set choices by predecessor or first member.

The integrity, recovery and wildcard probes distinguish membership from
length. Equal lists expose an implementation that uses equality instead
of object identity. At seed zero and budget one the original sees IDs
1 then 2, including an addition between attempts. A caught exception
restores both. Changing only the acceptance rule shifts the integer
suffix from 7 to 2. See [model and reports](../../../properties/README.md#pool-restoration-f527).
Reusing a fresh ID or leaving its window interrupts the attempt earlier.
The adaptation initially errored on new_pool. This checks sequential
filter lifetime, retry limits and replay compatibility. F455–457 cover
scheduled clones. Racing consumers, authorization and distributed
coordination are outside this law.
