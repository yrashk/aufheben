:- object(hegel).

    :- public([check/5, check/6, replay/5, run_counted/6, run_counted_sum/6, run_counted_sum/7, replay/3, replay_integer/3, integer_blob/2,
               replay_counted/4, replay_counted_sum/5, replay_list/4, marked_blob/2, integer_list_blob/2, replay_float/3, float_blob/2, answer/2]).

    % A property object implements holds/1. Dispatch goes through the
    % public protocol of the object rather than a Prolog call/1.
    check(Generator, Seed, Budget, Property, Result) :-
        {aufheben:check(Generator, Seed, Budget, user:holds_for(Property), Result)}.

    check(Generator, Seed, Budget, Property, History, Result) :-
        {aufheben:check(Generator, Seed, Budget, user:holds_for(Property), History, Result)}.

    replay(Generator, Property, Blob, Value, Verdict) :-
        {aufheben:replay(Generator, user:holds_for(Property), Blob, Value, Verdict)}.

    run_counted_sum(Generator, Seed, Budget, Property, History, Result) :-
        {aufheben:run_counted_sum(Generator, Seed, Budget, user:count_for(Property), History, Result)}.

    run_counted_sum(Generator, Seed, Budget, Shrink, Property, History, Result) :-
        {aufheben:run_counted_sum(Generator, Seed, Budget, Shrink, user:count_for(Property), History, Result)}.

    run_counted(Generator, Seed, Budget, Property, History, Result) :-
        {aufheben:run_counted(Generator, Seed, Budget, user:count_for(Property), History, Result)}.

    replay(Property, counterexample(Value), Outcome) :-
        ( Property::holds(Value) -> Outcome = pass ; Outcome = fail ).

    integer_blob(X, Blob) :-
        {aufheben:integer_blob(X, Blob)}.

    replay_integer(Generator, Blob, X) :-
        {aufheben:replay_integer(Generator, Blob, X)}.

    marked_blob(Values, Blob) :-
        {aufheben:marked_blob(Values, Blob)}.

    integer_list_blob(Values, Blob) :-
        {aufheben:integer_list_blob(Values, Blob)}.

    replay_counted(Generator, Mode, Blob, Values) :-
        {aufheben:replay_counted(Generator, Mode, Blob, Values)}.

    replay_counted_sum(Generator, Mode, Blob, Values, Total) :-
        {aufheben:replay_counted_sum(Generator, Mode, Blob, Values, Total)}.

    replay_list(Generator, Count, Blob, Values) :-
        {aufheben:replay_list(Generator, Count, Blob, Values)}.

    float_blob(Raw, Blob) :-
        {aufheben:float_blob(Raw, Blob)}.

    replay_float(Generator, Blob, Value) :-
        {aufheben:replay_float(Generator, Blob, Value)}.

    % The portable trace endpoint is exactly the SWI-Prolog engine.
    answer(Request, Response) :-
        {protocol:answer(Request, Response)}.

:- end_object.
