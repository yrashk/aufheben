#!/bin/sh
set -eu
# F164. The raised threshold passes, with only the seven consumed nodes.
worker=$1
request='{"op":"replay","program":{"kind":"list","minimum":3,"maximum":5,"lo":0,"hi":3,"fail_at":10},"blob":"%s"}'
reply=$(printf "$request\n" 'AAgAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAMBAAEB' | "$worker")
printf '%s\n' "$reply" | grep -Fq '"draws":[[3,3,3]],"phase":"final","verdict":"pass"'
printf '%s\n' "$reply" | grep -Fq '"blob":"AXicY2dgYGBkZOBiBNLMWBgMAAQZADk="'
# The same values without the stop marker must fail decoding during replay.
printf "$request\n" 'AAYAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAM=' | "$worker" | grep -Fq '"error":'

# A fixed pair has no continuation flags to delete. Running the variable
# block pass on this tape added spurious interruptions to F157.
pair='{"seed":0,"budget":32,"program":{"kind":"list","minimum":2,"maximum":2,"lo":0,"hi":5,"fail_at":1}}'
reply=$(printf '%s\n' "$pair" | "$worker")
test "$(printf '%s\n' "$reply" | grep -o '"phase"' | wc -l)" -eq 21
printf '%s\n' "$reply" | grep -Fq '"draws":[[0,1]],"phase":"final","verdict":"fail"'

# F218. The final [0,1] probe precedes the two interrupted deletions.
pair='{"seed":8802065995614469676,"budget":3,"program":{"kind":"list","minimum":2,"maximum":2,"lo":0,"hi":9,"fail_at":7}}'
reply=$(printf '%s\n' "$pair" | "$worker")
test "$(printf '%s\n' "$reply" | grep -o '"phase"' | wc -l)" -eq 37
printf '%s\n' "$reply" | grep -o '"draws":\[\[[0-9,]*\]\]\|"verdict":"interrupted"' | tail -4 | \
    paste -sd ' ' - | grep -Fxq '"draws":[[0,1]] "verdict":"interrupted" "verdict":"interrupted" "draws":[[0,7]]'

# Scalar replays can pass on either side of the failure interval.
integer_replay() {
    printf '{"op":"replay","program":{"kind":"integer","lo":0,"hi":20,%s},"blob":"%s"}\n' \
        "$1" "$2" | "$worker"
}
for predicate in '"fail_at":11' '"fail_at":0,"fail_through":9'; do
    result=$(integer_replay "$predicate" AAEAAAAACgEAAAAK)
    printf '%s\n' "$result" | grep -Fq '"draws":[10],"phase":"final","verdict":"pass"'
    printf '%s\n' "$result" | grep -Fq '"blob":"AAEAAAAACgEAAAAK"'
done
integer_replay '"fail_at":11,"multiple_of":3' AAEAAAAACgEAAAAK | grep -Fq '"error":'
integer_replay '"fail_at":11' AAEAAAAACgEAAAAV | grep -Fq '"error":'
integer_replay '"fail_at":11' AAEAAAAACgEAAAA= | grep -Fq '"error":'

# A fixed sum can pass above a closed interval, including on direct replay.
window='{"kind":"list","lo":0,"hi":2,"minimum":2,"maximum":2,"fail_at":1,"fail_through":1}'
printf '{"program":%s,"seed":["integer","15305450054214981733"],"budget":1}\n' "$window" |
    "$worker" | grep -Fq '"draws":[[1,1]],"phase":"generate","verdict":"pass"'
printf '{"program":%s,"op":"replay","blob":"AXicY2IAAi5GBjjFBAABBwAb"}\n' "$window" |
    "$worker" | grep -Fq '"draws":[[0,2]],"phase":"final","verdict":"pass"'

# F165. A list without a failure predicate cannot be replayed as a pass.
printf '%s\n' '{"op":"replay","program":{"kind":"list","minimum":3,"maximum":5,"lo":0,"hi":3},"blob":"AXicY2dgYGBkZOBiBNLMWBgMAAQZADk="}' |
    "$worker" | grep -Fq '"error":'

# F220. The first continue is forced, even if the recorded flag says stop.
printf '%s\n' '{"op":"replay","program":{"kind":"list","minimum":1,"maximum":2,"lo":0,"hi":1,"fail_at":1},"blob":"AAMAAAABAAAKAQAAAAEBAA=="}' |
    "$worker" | grep -Fq '"blob":"AAMAAAABAQAKAQAAAAEBAA=="'

# The prefix is [2,1,33]. The count and spare 66 do not enter the sum.
packet='{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"fail_at":%s,"multiple_of":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}'
printf "$packet\n" 34 17 | "$worker" | grep -Fq '"draws":[2,1,33],"phase":"final","verdict":"fail"'
printf "$packet\n" 35 17 | "$worker" | grep -Fq '"verdict":"pass"'
printf "$packet\n" 34 3 | "$worker" | grep -Fq '"error":'

# With no shrinking the same packet is confirmed four times.
packet='{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":13%s}}'
result=$(printf "$packet\n" ',"shrink":false,"multiple_of":13' | "$worker")
test "$(printf '%s\n' "$result" | grep -o '"phase":"unreported"' | wc -l)" -eq 4
printf '%s\n' "$result" | grep -Fq '"blob":"AXicY2EAAi5GIMEModhReMwABDgAQQ=="'
printf "$packet\n" ',"shrink":false,"sized":true' | "$worker" | grep -Fq '"status":"pass"'
for extra in '' ',"shrink":true'; do
    printf "$packet\n" "$extra" | "$worker" | grep -Fq '"error":'
done

# Empty totals shrink even when the generated packet is nonempty.
packet='{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}'
result=$(printf '%s\n' "$packet" | "$worker")
test "$(printf '%s\n' "$result" | grep -o '"phase":"unreported"' | wc -l)" -eq 5
printf '%s\n' "$result" | grep -Fq '"blob":"AAEAAAAACgEAAAAA","draws":[0]'
# Three is the first maximum with an interior growth probe. Both
# frontends retain the count even though no reading was available.
printf '%s\n' '{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":3,"fail_at":0,"shrink":true}}' |
    "$worker" | grep -Fq '"draws":[2],"phase":"shrink","verdict":"interrupted"'

# A leading unit survives even though zero would be a simpler reading.
unit='{"seed":%s,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}'
printf "$unit\n" 38 | "$worker" | grep -Fq '"blob":"AXicY2IAAi5GIMEIpQABDgAb","draws":[1,1]'
lowered=$(printf "$unit\n" 275 | "$worker")
printf '%s\n' "$lowered" | grep -Fq '"blob":"AXicY2IAAi5GIMEIpQABDgAb","draws":[1,1]'
test "$(printf '%s\n' "$lowered" | grep -Fo '"draws":[7],"phase":"shrink","verdict":"interrupted"' | wc -l)" -eq 2
printf "$unit\n" 2 | "$worker" | grep -Fq '"error":'
