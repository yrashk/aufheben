:- object(square).
    :- public(holds/1).
    holds(X) :- X*X >= 0.
:- end_object.

:- object(nonnegative).
    :- public(holds/1).
    holds(X) :- X >= 0.
:- end_object.

:- object(endpoints).
    :- public(holds/1).
    holds([false,[true,_],_]).
:- end_object.

:- object(examples).
    :- public(test/0).
    test :-
        hegel::check(integer(-100, 100), 42, 100, square, passed(100)),
        hegel::check(integer(-2, 4), 42, 2, nonnegative, Failed),
        Failed = counterexample(-1),
        Nested = tuple([boolean(0.0),tuple([boolean(1.0),boolean(0.5)]),boolean(0.25)]),
        hegel::check(Nested, 42, 24, endpoints, passed(24)),
        hegel::replay(nonnegative, Failed, fail),
        hegel::replay(square, Failed, pass).
:- end_object.
