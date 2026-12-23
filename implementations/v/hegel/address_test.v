module hegel

import math.big

fn test_uuid_raw_choices_and_masks() ! {
	s := Settings{ seed: 72, budget: 128 }
	plain := AddressGenerator{ kind: .uuid }.generate(s)!
	assert plain[0].value == '0'.repeat(31) + '1'
	v4 := AddressGenerator{ kind: .uuid, version: 4 }.generate(s)!
	assert v4[0].value == '00000000000040008000000000000000'
	for i, t in v4 {
		assert t.choices == plain[i].choices
		assert t.value[12] == `4`
		assert t.value[16] in [`8`, `9`, `a`, `b`]
	}
	optional := AddressGenerator{ kind: .uuid, allow_nil: true }.generate(s)!
	assert optional.any(it.choices.len == 1)
	for t in optional {
		assert t.choices[0].flag
		assert t.choices[0].bit == (t.value == '0'.repeat(32))
		assert t.choices.len == if t.choices[0].bit { 1 } else { 3 }
	}
}

fn test_address_networks() ! {
	s := Settings{ seed: 1, budget: 128 }
	singleton := AddressGenerator{ base: 0xffffffff, prefix: 32 }.generate(s)!
	assert singleton.all(it.value == '255.255.255.255')
	mixed := AddressGenerator{ kind: .ipv6, mixed: true }.generate(s)!
	assert mixed[0].value == '0.0.0.0'
	assert mixed.any(it.value.len == 32)
	for t in mixed {
		assert (t.choices[0].value == big.zero_int) == t.value.contains('.')
	}
	if _ := (AddressGenerator{ base: 1, prefix: 24 }).generate(s) {
		assert false
	}
}

fn test_address_replay_consumes_only_the_required_choices() ! {
	for g in [AddressGenerator{}, AddressGenerator{ kind: .ipv6, mixed: true },
		AddressGenerator{ kind: .uuid, version: 4, allow_nil: true }] {
		for t in g.generate(Settings{ seed: 267, budget: 64 })! {
			blob := t.blob()!
			r := g.replay(blob)!
			assert r.value == t.value && r.choices == t.choices
			short := AddressTrial{ choices: t.choices[..t.choices.len - 1] }
			if _ := g.replay(short.blob()!) {
				assert false
			}
			mut longer := t.choices.clone()
			longer << AddressChoice{ flag: true }
			extra := AddressTrial{ choices: longer }
			assert g.replay(extra.blob()!)!.blob()! == blob
		}
	}
}
