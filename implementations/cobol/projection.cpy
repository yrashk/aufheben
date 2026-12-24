*> Tuple and scalar requests share signed decimal columns. A raw value
*> with at most 20 digits times a single digit plus carry fits 23 digits.
project-tuple.
    move leaf-scale(item-at) to factor-text
    move leaf-offset(item-at) to bias-text
    move current-value(item-at) to factor-sign
    perform project-digits.

project-digits.
    move 1 to bias-sign
    if factor-text(1:1) = '-'
        compute factor-sign = 0 - factor-sign
        move factor-text(2:) to factor-text
    end-if
    if bias-text(1:1) = '-'
        move -1 to bias-sign
        move bias-text(2:) to bias-text
    end-if
    compute factor-size = function length(function trim(factor-text))
    compute bias-size = function length(function trim(bias-text))
    perform project-magnitude
    *> A borrow through all guard digits means a negative result.
    if column-carry < 0
        compute factor-sign = 0 - factor-sign
        compute bias-sign = 0 - bias-sign
        perform project-magnitude
        subtract 1 from image-start
        move '-' to image-text(image-start:1)
    end-if
    move image-text(image-start:) to replay-number.

project-magnitude.
    move 0 to column-carry
    move factor-size to factor-at
    move bias-size to bias-at
    move length of image-text to image-start
    perform varying image-at from length of image-text by -1 until image-at < 2
        move column-carry to column-sum
        if factor-at > 0
            compute column-sum = column-sum + factor-sign *
                (function ord(factor-text(factor-at:1)) - 49)
            subtract 1 from factor-at
        end-if
        if bias-at > 0
            compute column-sum = column-sum + bias-sign *
                (function ord(bias-text(bias-at:1)) - 49)
            subtract 1 from bias-at
        end-if
        compute column-digit = function mod(column-sum, 10)
        compute column-carry = (column-sum - column-digit) / 10
        move function char(49 + column-digit) to image-text(image-at:1)
        if column-digit not = 0 move image-at to image-start end-if
        if factor-at = 0 and bias-at = 0 and column-carry = 0 exit perform end-if
    end-perform.
