#!/bin/sh
set -eu
# At the first copy attempt, the same four leaves produce a different
# tape depending on the enclosing product. Inspect the final draw.
a='{"kind":"boolean"}'
b='{"kind":"weighted","p":0.5}'
z='{"kind":"weighted","p":0.0}'
pair() { printf '{"kind":"tuple","parts":[%s,%s]}' "$1" "$2"; }
last_draw() {
    printf '{"seed":%s,"budget":%s,"program":%s}\n' "${2:-0}" "${3:-11}" "$1" |
        build/worker | sed 's/.*"draws":\(.*\),"phase".*/\1/'
}
flat=$(printf '{"kind":"tuple","parts":[%s,%s,%s,%s]}' "$a" "$z" "$b" "$z")
grouped=$(pair "$(pair "$a" "$z")" "$(pair "$b" "$z")")
test "$(last_draw "$flat")" = '[[false,false,false,false]]'
test "$(last_draw "$grouped")" = '[[[true,false],[false,false]]]'

# Copying the first tuple replaces -67 with the first alternative to -65.
positive='{"kind":"integer","lo":33,"hi":36}'
negative='{"kind":"integer","lo":-68,"hi":-65}'
mixed=$(pair "$(pair "$a" "$(pair "$positive" "$b")")" "$(pair "$b" "$(pair "$negative" "$a")")")
test "$(last_draw "$mixed" 1467011 10)" = '[[[false,[35,true]],[true,[-67,false]]]]'
test "$(last_draw "$mixed" 1467011 11)" = '[[[false,[35,true]],[false,[-66,true]]]]'

# Hegel's CDF starts bending beyond 256. A uniform sampler would give 261.
test "$(last_draw '{"kind":"integer","lo":6,"hi":261}' 1439 1)" = '[260]'
test "$(last_draw '{"kind":"integer","lo":-5,"hi":-5}' 42 1)" = '[-5]'

# Both maps consume 51 on callback 11, each with its own projection.
base='{"kind":"integer","lo":-11,"hi":53}'
left='{"kind":"affine","lo":-11,"hi":53,"scale":5,"offset":6}'
right='{"kind":"affine","lo":-11,"hi":53,"scale":-5,"offset":7}'
mapped=$(printf '{"kind":"tuple","parts":[%s,%s,%s,%s]}' "$left" "$base" "$right" "$base")
test "$(last_draw "$mapped" 1468936 10)" = '[[241,-8,-248,5]]'
test "$(last_draw "$mapped" 1468936 11)" = '[[261,-8,-248,5]]'
test "$(last_draw "$left" 1468936 2)" = '[236]'

# Changing the count can exhaust the original proposal mid-callback.
test "$(last_draw '{"kind":"counted","lo":0,"hi":8}')" = '[8,3,7,8,2,5,2,8,3]'
test "$(last_draw '{"kind":"counted","lo":0,"hi":8,"sized":true}')" = '[4,2,2,2,0]'
printf '%s\n' '{"seed":1,"budget":11,"program":{"kind":"counted","lo":0,"hi":32,"multiple_of":33}}' |
    build/worker | grep -q '"check":"filter_too_much"'

# A 17th reading cannot fit in a 16-draw continuation. Keep the attempt.
empty=$(printf '%s\n' '{"program":{"kind":"counted","lo":0,"hi":17,"fail_at":0,"multiple_of":2},"seed":0,"budget":2}' | build/worker)
printf '%s\n' "$empty" | grep -q '"draws":\[17,.*"phase":"shrink","verdict":"interrupted"'
printf '%s\n' "$empty" | grep -q '"result":{"status":"fail","draws":\[0\],"blob":"AAEAAAAACgEAAAAA"}'
for floor in 0 1; do
    case $floor in 0) verdict=fail;; 1) verdict=pass;; esac
    printf '{"op":"replay","blob":"AAEAAAAACgEAAAAA","program":{"kind":"counted","lo":0,"hi":0,"multiple_of":2,"fail_at":%s}}\n' "$floor" |
        build/worker | grep -q "\"verdict\":\"$verdict\""
done

# A different reading bound changes the number of interrupted repairs.
for shared in false true; do
    row=$(printf '{"seed":2,"budget":2,"program":{"kind":"counted","lo":0,"hi":4,"sized":%s,"fail_at":1,"fail_through":4}}\n' "$shared" | build/worker)
    case "$shared" in false) expected=6;; true) expected=96;; esac
    test "$(printf '%s\n' "$row" | grep -o '"verdict":"interrupted"' | wc -l)" -eq "$expected"
    printf '%s\n' "$row" | grep -q '"result":{"status":"fail","draws":\[1,0\],"blob":"AAIAAAAACgEAAAABAAoBAAAAAA=="}'
done

# Keeping the first reading succeeds without a filter and is rejected
# when readings must come in pairs. The compressed final tape is identical.
for divisor in 1 2; do
    row=$(printf '{"seed":1,"budget":8,"program":{"kind":"counted","lo":0,"hi":4,"multiple_of":%s,"fail_at":2,"fail_through":4}}\n' "$divisor" | build/worker)
    case "$divisor" in 1) verdict=pass;; 2) verdict=reject;; esac
    printf '%s\n' "$row" | grep -Fq "\"draws\":[1,3],\"phase\":\"shrink\",\"verdict\":\"$verdict\""
    printf '%s\n' "$row" | grep -Fq '"result":{"status":"fail","draws":[2,0,0],"blob":"AXicY2YAAi5GIMEEoaA8BgACLAAn"}'
done

# Equal readings can fall together while the matching count stays fixed.
row=$(printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted","lo":0,"hi":10,"multiple_of":3,"fail_at":1,"fail_through":3}}' | build/worker)
accepted=$(printf '%s\n' "$row" | grep -o '"draws":\[[0-9,]*\],"phase":"shrink","verdict":"fail","accepted":true')
test "$accepted" = '"draws":[3,7,0,0],"phase":"shrink","verdict":"fail","accepted":true
"draws":[3,0,0,0],"phase":"shrink","verdict":"fail","accepted":true'

# Fill every nibble slot and replay the compressed minimum with a stricter rule.
row=$(printf '%s\n' '{"seed":16,"budget":1,"program":{"kind":"counted","lo":0,"hi":10,"fail_at":10}}' | build/worker)
blob=AXicpcUxEQAADMJAuhb/foFDAhnyhPvLCkYEGegAjw==
printf '%s\n' "$row" | grep -Fq '"result":{"status":"fail","draws":[10,0,0,0,0,0,0,0,0,0,0],"blob":"'"$blob"'"}'
printf '{"op":"replay","program":{"kind":"counted","lo":0,"hi":10,"fail_at":11},"blob":"%s"}\n' "$blob" |
    build/worker | grep -Fq '"verdict":"pass"'

# A total filter admits thirteen despite the leading three. Recheck the
# original packet four times before writing the final tape.
packet='{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":13%s}}'
row=$(printf "$packet\n" ',"multiple_of":13,"shrink":false' | build/worker)
test "$(printf '%s\n' "$row" | grep -o '"phase":"unreported"' | wc -l)" -eq 4
test "$(printf '%s\n' "$row" | grep -o '"choice_nodes":null' | wc -l)" -eq 4
printf '%s\n' "$row" | grep -Fq '"result":{"status":"fail","draws":[3,7,3,3],"blob":"AXicY2EAAi5GIMEModhReMwABDgAQQ=="}'
printf "$packet\n" ',"sized":true,"shrink":false' | build/worker | grep -Fq '"result":{"status":"pass"}'
for extra in '' ',"shrink":true'; do
    printf "$packet\n" "$extra" | build/worker | grep -Fq '"error":'
done

# A zero threshold admits an empty minimum, with five confirmations.
row=$(printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' | build/worker)
test "$(printf '%s\n' "$row" | grep -o '"phase":"unreported"' | wc -l)" -eq 5
printf '%s\n' "$row" | grep -Fq '"result":{"status":"fail","draws":[0],"blob":"AAEAAAAACgEAAAAA"}'

unit='{"seed":%s,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}'
printf "$unit\n" 38 | build/worker | grep -Fq '"draws":[1,1],"blob":"AXicY2IAAi5GIMEIpQABDgAb"'
printf "$unit\n" 275 | build/worker | grep -Fq '"draws":[1,1],"blob":"AXicY2IAAi5GIMEIpQABDgAb"'
printf "$unit\n" 2 | build/worker | grep -Fq '"error":'
test "$(printf "$unit\n" 38 | build/worker | grep -o '"phase":"unreported"' | wc -l)" -eq 5
