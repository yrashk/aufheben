# Maintenance

## Set the Ruby load path

Use this frontend alone on the load path with CRuby 3.4.6. From this directory run

```sh
ruby --disable-gems -Ilib -rhegel -e 'Hegel.test(seed: 7) { |tc| tc.draw(Hegel::Generators.integers(min_value: 1, max_value: 9)) }'
ruby --disable-gems verify.rb
ruby -Ilib test/hegel/test_generators.rb
ruby -Ilib test/native_test.rb
```

The worker uses upstream constructors for integers, booleans, constants,
sampling, arrays, alternatives and tuples. Other generators use the
shared Ruby builders. The public runner, reducer and replay codec are
local. The worker exercises the generators through the shared portable
interpreter. The API tests separately exercise Hegel.test and reject
a replay after changing the failure predicate. The upstream settings
profiles, state machines, grammar support and framework integrations
remain outside this subset.

The [recursive replay checks](../MAINTENANCE.md#recursive-generation) use the
shared recursive builder with adapted tuple and integer constructors.
The worker returns the consumed tape, including abandoned attempts.
General recursive shrinking remains open.

The verifier matched 763 frozen runs, 26,554 callbacks and 220 replays.
For the fresh campaign, run from properties in the oracle environment
with Ruby on PATH. Generate the two dependent reports as described in
[the sampling checks](../../../properties/README.md#dependent-sampling-cutoff).

```bash
adapter=../implementations/ruby/meganemura-adapted/worker.rb
python differential.py --family integer --family boolean --family dependent-pool \
  --family list --family branch --family tuple-copies --family mixed-records \
  --family threshold --family unique --family affine-copies --family weighted \
  --family bigint --cases 32 --vary-budget --seed 721155812 --out /tmp/rb152.json \
  --worker ruby --disable-gems "$adapter"
python recheck.py /tmp/rb152.json reports/dependent-compact-before.json \
  /tmp/dep150.json /tmp/pool151.json --worker "ruby --disable-gems $adapter" \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
python matrix.py --out /tmp/rbmatrix152.json \
  --worker ruby-meganemura-adapted "ruby --disable-gems $adapter" \
  --worker ruby 'ruby --disable-gems ../implementations/ruby/worker.rb'
```
