identification division.
program-id. saved-reading.
data division.
working-storage section.
copy "recordings-data.cpy".
procedure division.
    move 'AAEAAAAAAP8=' to rec-blob
    move '-20' to rec-low
    move '20' to rec-high
    perform rec-replay
    if rec-ok not = 1 stop run returning 1 end-if
    display function trim(rec-value)
    move rec-canonical to rec-blob
    move '0' to rec-low
    perform rec-replay
    if rec-ok = 0 display 'Outside the new range' end-if
    goback.
copy "recordings.cpy".
