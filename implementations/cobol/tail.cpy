*> A centered or algebraically simplified CDF can move a tail draw
*> by several integers. Quantize each intermediate to a 53-bit
*> significand. In the outer region all rounded terms are large
*> enough to store exactly on the 2**-64 grid.
tail-round.
    move 4096 to tail-scale
    perform until function abs(tail-raw) < 9007199254740992 * tail-scale
        multiply 2 by tail-scale
    end-perform
    perform until tail-scale = 1 or function abs(tail-raw) >= 4503599627370496 * tail-scale
        divide 2 into tail-scale
    end-perform
    compute tail-units rounded mode is nearest-even = tail-raw / tail-scale
    compute tail-value = tail-units * tail-scale.

tail-cdf.
    compute tail-raw = tail-one * function log(1 + function abs(tail-bound)) / function log(2)
    perform tail-round
    compute tail-raw = tail-value / 13
    perform tail-round
    move tail-value to tail-z
    compute tail-raw = tail-z * tail-z / tail-one
    perform tail-round
    compute tail-raw = 2 * tail-one + tail-value
    perform tail-round
    compute tail-raw = function sqrt(tail-value * tail-one)
    perform tail-round
    compute tail-raw = tail-z * tail-one / tail-value
    perform tail-round
    if tail-bound < 0
        compute tail-raw = (tail-one - tail-value) / 2
        perform tail-round
        compute tail-raw = tail-alpha * tail-value / tail-one
    else
        compute tail-raw = (tail-one + tail-value) / 2
        perform tail-round
        compute tail-raw = tail-alpha * (tail-value - tail-outer) / tail-one
        perform tail-round
        compute tail-raw = tail-edge + tail-beta
        move tail-value to tail-z
        perform tail-round
        compute tail-raw = tail-value + tail-z
    end-if
    perform tail-round.

tail-draw.
    *> At 2**52 even the largest supported span has mass below 1e-13.
    if ah-min >= 4503599627370496 or ah-max <= -4503599627370496
        perform ah-uniform-interval
        exit paragraph
    end-if
    if tail-lo not = ah-min or tail-hi not = ah-max
        move ah-min to tail-lo
        move ah-max to tail-hi
        compute tail-bound = ah-min - 0.5
        perform tail-cdf
        move tail-value to tail-left
        compute tail-bound = ah-max + 0.5
        perform tail-cdf
        compute tail-width = tail-value - tail-left
    end-if
    if tail-width * 10000000000000 < tail-one
        perform ah-uniform-interval
        exit paragraph
    end-if
    perform ah-unit
    compute tail-raw = tail-left + tail-width * ah-x / 9007199254740992
    perform tail-round
    if ah-min > 0
        compute tail-raw = tail-value - tail-edge
        perform tail-round
        compute tail-raw = tail-value - tail-beta
        perform tail-round
        compute tail-raw = tail-value * tail-one / tail-alpha
        perform tail-round
        compute tail-raw = tail-outer + tail-value
    else
        compute tail-raw = tail-value * tail-one / tail-alpha
    end-if
    perform tail-round
    move tail-value to tail-q
    compute tail-raw = tail-one - tail-q
    perform tail-round
    compute tail-raw = 2 * tail-q * tail-value / tail-one
    perform tail-round
    compute tail-raw = function sqrt(tail-value * tail-one)
    perform tail-round
    move tail-value to tail-z
    compute tail-raw = function abs(2 * tail-q - tail-one)
    perform tail-round
    compute tail-raw = tail-value * tail-one / tail-z
    perform tail-round
    compute tail-raw = 13 * tail-value
    perform tail-round
    compute tail-raw = tail-value * tail-ln2 / tail-one
    perform tail-round
    compute tail-argument = tail-value / tail-one
    compute ah-value rounded = function exp(tail-argument) - 1
    if ah-max < 0 compute ah-value = 0 - ah-value end-if
    compute ah-value = function max(ah-min, function min(ah-value, ah-max)).
