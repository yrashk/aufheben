:- object(hegel).

    :- public([check/5, replay/3, answer/2]).

    % A property object implements holds/1. Dispatch goes through the
    % public protocol of the object rather than a Prolog call/1.
    check(Generator, Seed, Budget, Property, Result) :-
        {sampler:seed(Seed, Parent)},
        integer(Budget), Budget > 0,
        ( Budget > 1 -> Start = simple ; Start = random ),
        check_cases(Start, Generator, Parent, Budget, 0, Property, Result).

    check_cases(Mode, Generator, Parent, Budget, Count, Property, Result) :-
        ( Mode == simple -> Next = Parent, Child = simple
        ; {sampler:spawn(Parent, Next, Child)}
        ),
        {once(aufheben:draw(Generator, Value, _, Child))},
        ( Property::holds(Value) ->
            Total is Count+1,
            ( Total == Budget -> Result = passed(Total)
            ; check_cases(random, Generator, Next, Budget, Total, Property, Result)
            )
        ; Result = counterexample(Value)
        ).

    replay(Property, counterexample(Value), Outcome) :-
        ( Property::holds(Value) -> Outcome = pass ; Outcome = fail ).

    % The portable trace endpoint is exactly the SWI-Prolog engine.
    answer(Request, Response) :-
        {protocol:answer(Request, Response)}.

:- end_object.
