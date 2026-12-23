# Common Lisp with SBCL

<!-- manual:2 -->

A railway timetable includes trips before and after midnight. Common Lisp can split a minute offset into a day and a minute within that day in one operation. Check how it handles negative times.

## Set up

Use SBCL 2.5.2 on Linux with the system zlib library (`libz.so.1`). No Quicklisp packages are needed. Start at the repository root.

```sh
cd implementations/sbcl
sbcl --version
```

## Write a property

Create `timetable.lisp`.

```lisp
(load "hegel.lisp")
(in-package #:aufheben)

(let ((offsets (integers -2880 2880)))
  (flet ((valid-time ()
           ;; Draw inside the property so each trial gets its own offset.
           (let ((offset (draw offsets)))
             (multiple-value-bind (day minute) (floor offset 1440)
               (unless (and (<= 0 minute 1439)
                            (= offset (+ (* day 1440) minute)))
                 (fail))))))
    (let ((result (check #'valid-time :seed 7 :test-cases 64)))
      (print (if (typep result 'failure)
                 (failure-values result)
                 result)))))
```

`draw` picks a minute offset within two days of midnight. `floor` returns two values. The second must be a valid minute of the day, and the pair must reconstruct the original offset. Calling `fail` marks a counterexample.

## Run it

```sh
sbcl --script timetable.lisp
```

The script prints `:PASS` after 64 successful cases.

## See it fail

Change `floor` to `truncate` and rerun. The script prints `(-1)`. For a time one minute before midnight, truncation gives a minute of −1. Restore `floor` to get day −1, minute 1439.

## Try it yourself

Add `(= minute (mod offset 1440))` to the `and` form. This checks the minute independently of the day calculation.

## Test a function

Create `tickets.lisp`. Tickets come in books of ten. Test a function that rounds an order up to the fewest whole books.

```lisp
(load "hegel.lisp")
(in-package #:aufheben)

(defun books-needed (tickets)
  (ceiling tickets 10))

(flet ((fits ()
         ;; Include the empty order as well as partially filled groups.
         (let* ((tickets (draw (integers 0 500)))
                (spare (- (* 10 (books-needed tickets)) tickets)))
           (unless (<= 0 spare 9) (fail)))))
  (let ((result (check #'fits :seed 7 :test-cases 64)))
    (print (if (typep result 'failure)
               (failure-values result)
               result))))
```

```sh
sbcl --script tickets.lisp
```

Expect `:PASS`. Replace `ceiling` with `floor` and you get `(1)`. One ticket requires one book, but rounding down orders none. Restore `ceiling`.

## What could still pass?

A bookseller who rounds every order up by one book may look correct between boundaries. Include an exact multiple of ten and check that unused tickets are strictly fewer than ten.

## Repeat a failure

Rerun the edited script with seed `7` and 64 cases. For a single replay, add `(when (typep result 'failure) (replay #'fits (failure-blob result)))` inside the second example’s `let`, before `print`. The callback must still fail. If the edit has been fixed, `replay` signals an error. The runner has no persistent example database.
