:- object(hegel).

    :- public([check/5, replay/3, replay_integer/3, integer_blob/2, replay_float/3, float_blob/2, answer/2]).

    % A property object implements holds/1. Dispatch goes through the
    % public protocol of the object rather than a Prolog call/1.
    check(Generator, Seed, Budget, Property, Result) :-
        {aufheben:check(Generator, Seed, Budget, user:holds_for(Property), Result)}.

    replay(Property, counterexample(Value), Outcome) :-
        ( Property::holds(Value) -> Outcome = pass ; Outcome = fail ).

    integer_blob(X, Blob) :-
        {aufheben:integer_blob(X, Blob)}.

    replay_integer(Generator, Blob, X) :-
        {aufheben:replay_integer(Generator, Blob, X)}.

    float_blob(Raw, Blob) :-
        {aufheben:float_blob(Raw, Blob)}.

    replay_float(Generator, Blob, Value) :-
        {aufheben:replay_float(Generator, Blob, Value)}.

    % The portable trace endpoint is exactly the SWI-Prolog engine.
    answer(Request, Response) :-
        {protocol:answer(Request, Response)}.

:- end_object.
