# More examples

## Can different recordings contain the same choice?

These two recordings each hold one large integer. The older writer used
zlib for this 1,025-byte body. The current writer follows Rust’s choice of
compression codes. After running `./test.sh`, start `erl -pa ebin`.

```erlang
Old = <<"AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER">>,
Current = <<"AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER">>,
Choices = hegel_tape:decode(Old),
{Choices =:= hegel_tape:decode(Current), hegel_tape:encode(Choices) =:= Current}.
```

Expect `{true, true}`. The first check compares the choices. The second
checks the exact recording you get when you save the old choices again.
Change the last comparison to use the older recording and only the
second answer turns false.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```erlang
Basket = fun(Shared) ->
    Prop = fun(TC) ->
        Total = lists:sum(hegel:draw_counted(TC,10,Shared)),
        Total >= 13 andalso error({over_budget,Total})
    end,
    hegel:run(Prop,#{seed => 275,test_cases => 1,shrink => false,print_blob => false})
end,
#{failures := [#{blob := BasketBlob}]} = Basket(false),
{hegel_tape:decode(BasketBlob),maps:get(status,Basket(true))}.
```

You get `{[3,7,3,3],passed}`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```erlang
Free = fun(TC) ->
    lists:sum(hegel:draw_counted(TC,10,false)) > 0 andalso error(expected_free)
end,
#{failures := [#{blob := FreeBlob}]} =
    hegel:run(Free,#{seed => 38,test_cases => 1,shrink => true,print_blob => false}),
hegel_tape:decode(FreeBlob).
```

The result is `[1,1]`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `[1, 7]`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```erlang
Refund = fun(TC) ->
    Prices = hegel:draw_counted(TC,10,false),
    lists:sum(Prices) >= 0 andalso error(expected_refund)
end,
#{failures := [#{blob := RefundBlob}]} =
    hegel:run(Refund,#{seed => 275,test_cases => 1,shrink => true,print_blob => false}),
hegel_tape:decode(RefundBlob).
```

The result is `[0]`, a zero count with no prices.

## Sum the two prices

After compiling, start `erl -pa ebin` and try the same receipt at two limits.

```erlang
Saved = hegel_tape:encode([2,3,4,8]),
Check = fun(Limit) ->
    fun(TC) ->
        Total = lists:sum(hegel:draw_counted(TC,8,true)),
        Total >= Limit andalso error({over_budget,Total})
    end
end,
hegel:reproduce(Check(7),Saved).
```

You get `{over_budget,7}`. The count of two selects the prices 3 and 4,
leaving 8 unread. Try `hegel:reproduce(Check(8),Saved).` to see
`hegel_stale_reproduction`. The callback now passes.
