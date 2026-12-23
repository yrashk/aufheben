:- object(hegel).

    :- public([check/5, replay/3, answer/2]).

    % A property object implements holds/1. Dispatch goes through the
    % public protocol of the object rather than a Prolog call/1.
    check(Generator, Seed, Budget, Property, Result) :-
        {aufheben:check(Generator, Seed, Budget, user:holds_for(Property), Result)}.

    replay(Property, counterexample(Value), Outcome) :-
        ( Property::holds(Value) -> Outcome = pass ; Outcome = fail ).

    % The portable trace endpoint is exactly the SWI-Prolog engine.
    answer(Request, Response) :-
        {protocol:answer(Request, Response)}.

:- end_object.
