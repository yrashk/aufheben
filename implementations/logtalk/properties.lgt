:- object(square).
    :- public(holds/1).
    holds(X) :- X*X >= 0.
:- end_object.

:- object(nonnegative).
    :- public(holds/1).
    holds(X) :- X >= 0.
:- end_object.

:- object(examples).
    :- public(test/0).
    test :-
        hegel::check(integer(-100, 100), 42, 100, square, passed(100)),
        hegel::check(integer(-2, 4), 42, 2, nonnegative, Failed),
        Failed = counterexample(-1),
        hegel::replay(nonnegative, Failed, fail),
        hegel::replay(square, Failed, pass).
:- end_object.
