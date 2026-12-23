identification division.
program-id. recording-tests.
data division.
working-storage section.
copy "recordings-data.cpy".
procedure division.
    move '-200' to rec-low
    move '255' to rec-high
    move 'AAEAAAAABf8=' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '255' stop run returning 1 end-if
    move rec-canonical to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '255' stop run returning 2 end-if
    move 'AXicY2QAAi4mIFH/HwACZwGN' to rec-blob
    perform rec-replay
    if rec-ok not = 0 stop run returning 3 end-if
    move 'AXicY2QAAi4mIFH/HwACZwGMWA==' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '-129' stop run returning 4 end-if
    move '-128' to rec-low
    perform rec-replay
    if rec-ok not = 0 stop run returning 5 end-if
    move 'AXicY2QAAi5RIMHIgAkYAQNlACM=' to rec-blob
    move '1461501637330902918203684832716283019655932542977' to rec-high
    perform rec-replay
    if rec-ok not = 1 or rec-value not = rec-high stop run returning 6 end-if
    move 'AAIAAAAACgEAAAAABQAAAA==' to rec-blob
    perform rec-replay
    if rec-ok not = 0 stop run returning 7 end-if
    move 'AAIAAAAACgEAAAAABQAAAAA=' to rec-blob
    perform rec-replay
    if rec-ok not = 1 or rec-value not = '0' stop run returning 8 end-if
    display 'COBOL recording checks passed'
    goback.
copy "recordings.cpy".
