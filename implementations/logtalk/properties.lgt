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

:- object(version_four).
    :- public(holds/1).
    holds(X) :-
        {sub_string(X,12,1,19,"4"),
         sub_string(X,16,1,15,Variant), sub_string("89ab",_,1,_,Variant)}.
:- end_object.

:- object(point_to_point).
    :- public(holds/1).
    holds("255.255.255.254").
    holds("255.255.255.255").
:- end_object.

:- object(packed_ipv6).
    :- public(holds/1).
    holds(X) :- {string_length(X,32)}.
:- end_object.

:- object(unit_fraction).
    :- public(holds/1).
    holds(X) :- X > 0, X < 1.
:- end_object.

% Compare division rules on exactly the same recorded offset.
:- object(display_hour(_)).
    :- public(holds/1).
    holds(Offset) :-
        parameter(1, Rule),
        ( Rule == remainder -> Hour is Offset rem 24 ; Hour is Offset mod 24 ),
        Hour >= 0, Hour < 24.
:- end_object.

:- object(directed_distance).
    :- public(holds/1).
    holds(triple(A,B,X)) :- B-A =:= abs(X-A)+abs(B-X).
:- end_object.

:- object(split_distance).
    :- public(holds/1).
    holds(triple(A,B,X)) :- abs(B-A) =:= abs(X-A)+abs(B-X).
:- end_object.

:- object(under_budget(_)).
    :- public(holds/1).
    :- public(judge/2).
    judge(Total, Verdict) :-
        parameter(1, Limit),
        ( Total < Limit -> Verdict = pass ; Verdict = fail ).

    holds(Prices) :-
        parameter(1, Limit),
        total(Prices, 0, Total),
        Total < Limit.

    total([], Sum, Sum).
    total([Price|Rest], Sum, Total) :-
        Next is Sum + Price,
        total(Rest, Next, Total).
:- end_object.

% A receipt needs two complete groups of three or more.
:- object(two_triples).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N mod 3 =\= 0 -> Verdict = reject(false)
        ; N < 6 -> Verdict = fail
        ; Verdict = pass ).
:- end_object.

:- object(empty_only).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N =:= 0 -> Verdict = pass ; Verdict = fail ).
:- end_object.

:- object(paired_batch).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N mod 2 =\= 0 -> Verdict = reject(false)
        ; N > 0, N =< 4 -> Verdict = fail
        ; Verdict = pass ).
:- end_object.

:- object(third_slot_bug).
    :- public(judge/2).
    judge(N, Verdict) :-
        ( N =:= 3 -> Verdict = fail ; Verdict = pass ).
:- end_object.

:- object(examples).
    :- public(test/0).
    test :-
        hegel::check(integer(-100, 100), 42, 100, square, passed(100)),
        hegel::check(integer(-2, 4), 42, 2, nonnegative, Failed),
        Failed = counterexample(-1),
        hegel::check(integer(-2,4), 42, 2, display_hour(remainder), Calls,
                     counterexample(-1, ClockBlob)),
        Calls = [step(generate,none,0,pass,_),step(generate,none,-1,fail,_)|_],
        ClockBlob = "AAEAAAAACgEAAAD/",
        hegel::replay(integer(-2,4), display_hour(remainder), ClockBlob, -1, fail),
        hegel::replay(integer(-2,4), display_hour(modulo), ClockBlob, -1, pass),
        \+ hegel::replay(integer(0,23), display_hour(modulo), ClockBlob, _, _),
        hegel::check(dependent(-20,20), 42, 64, directed_distance, Trips,
                     counterexample(triple(0,-1,0), TripBlob)),
        {memberchk(step(generate,none,triple(12,-2,0),fail,_),Trips),
         memberchk(step(shrink,true,triple(0,-1,0),fail,_),Trips)},
        TripBlob = "AXicY2YAAi5GBjj1H8oDAAoGASQ=",
        hegel::replay(dependent(-20,20), split_distance, TripBlob, triple(0,-1,0), pass),
        hegel::replay(dependent(-20,20), directed_distance, TripBlob, triple(0,-1,0), fail),
        \+ hegel::replay(dependent(-20,20), split_distance, ClockBlob, _, _),
        Nested = tuple([boolean(0.0),tuple([boolean(1.0),boolean(0.5)]),boolean(0.25)]),
        hegel::check(Nested, 42, 24, endpoints, passed(24)),
        {Options = _{lo:0,hi:1,lo_open:true,hi_open:true}},
        hegel::check(floating(32,Options), 42, 32, unit_fraction, passed(32)),
        hegel::check(floating(64,Options), 42, 32, unit_fraction, passed(32)),
        {Any = _{}, Limited = _{hi:1.0}},
        hegel::float_blob(1.0000000596046448, Blob),
        hegel::replay_float(floating(64,Any), Blob, 1.0000000596046448),
        hegel::replay_float(floating(32,Any), Blob, 1.0),
        \+ hegel::replay_float(floating(32,Limited), Blob, _),
        hegel::check(dependent(-20,20), 42, 64, split_distance, passed(64)),
        High is 1<<160, Low is -High,
        hegel::check(dependent(Low,High), 42, 24, split_distance, passed(24)),
        Saved is Low-1,
        hegel::integer_blob(Saved, IntegerBlob),
        hegel::replay_integer(integer(Saved,High), IntegerBlob, Reading),
        Reading = Saved,
        hegel::replay(nonnegative, counterexample(Reading), fail),
        hegel::replay(square, counterexample(Reading), pass),
        \+ hegel::replay_integer(integer(Low,High), IntegerBlob, _),
        Marked = "AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==",
        hegel::replay_list(integer(-5,5), sizes(1,3), Marked, [-3]),
        hegel::replay_list(integer(-5,5), sizes(2,3), Marked, [-3,5]),
        hegel::marked_blob([-3,5], "AAUAAAABAQAKAQAAAP0BAQAKAQAAAAUBAA=="),
        \+ hegel::replay_list(integer(-5,4), sizes(2,3), Marked, _),
        hegel::run_counted(counted(6,shared), 42, 32, third_slot_bug,
                           TrioSteps, counterexample([0,0,0], TrioToken)),
        TrioToken = "AXicY2EAAi5GIMEMoRhQKQADtAA0",
        hegel::replay_counted(integer(0,6), shared, TrioToken, [0,0,0]),
        {length(TrioSteps,229)},
        hegel::run_counted(counted(6,shared), 42, 32, paired_batch,
                           PairSteps, counterexample([0,0], PairToken)),
        PairToken = "AXicY2YAAi5GIMEEoaA8BgACLAAn",
        hegel::replay_counted(integer(0,6), shared, PairToken, [0,0]),
        {length(PairSteps,296)},
        hegel::run_counted(counted(6,shared), 8, 1, empty_only,
                           Steps, counterexample([0], Single)),
        Single = "AAIAAAAACgEAAAABAAoBAAAAAA==",
        hegel::replay_counted(integer(0,6), shared, Single, [0]),
        {length(Steps,355)},
        Steps = [step(generate,none,[3,2,1,1],fail,_)|_],
        hegel::run_counted(counted(1,each), 42, 1, empty_only,
                           [step(generate,none,[0],pass,_)], passed(1)),
        hegel::run_counted(counted(17,shared), 42, 1, two_triples,
                           History, counterexample([], Token)),
        Token = "AAEAAAAACgEAAAAA",
        hegel::replay_counted(integer(0,17), shared, Token, []),
        {length(History,30)},
        History = [step(generate,none,[4|_],reject(false),_),
                   step(generate,none,[14|_],reject(false),_),
                   step(generate,none,[3,4,3,1],fail,_)|_],
        hegel::check(counted(10,shared), 42, 100, under_budget(11), passed(100)),
        hegel::check(counted(10,each), 42, 100, under_budget(11),
                     counterexample([5,2,3,1,5,10,9,1])),
        {P = _{kind:"counted",lo:0,hi:10,sized:true,multiple_of:3},
         Request = _{program:P,seed:42,budget:12}},
        hegel::answer(Request, Response),
        {get_dict(trace,Response,Events), length(Events,31)},
        {findall(1,between(1,1024,_),Readings)},
        hegel::integer_list_blob([1024|Readings], Long),
        hegel::replay_counted(integer(0,1024), shared, Long, Readings),
        hegel::replay(under_budget(1024), counterexample(Readings), fail),
        hegel::replay(under_budget(1025), counterexample(Readings), pass),
        hegel::run_counted_sum(counted(10,each), 38, 1, true, under_budget(1), Unit,
                               counterexample([1], UnitToken)),
        Unit = [step(generate,none,[3,1,10,4],fail,_)|_],
        hegel::replay_counted_sum(integer(0,10), each, UnitToken, [1], 1),
        hegel::run_counted_sum(counted(10,each), 275, 1, true, under_budget(1), LowerPrices,
                               counterexample([1], UnitToken)),
        LowerPrices = [step(generate,none,[3,7,3,3],fail,_)|_],
        \+ hegel::run_counted_sum(counted(10,each), 2, 1, true, under_budget(1), _, _),
        hegel::run_counted_sum(counted(10,each), 275, 1, true, under_budget(0), _,
                               counterexample([],"AAEAAAAACgEAAAAA")),
        hegel::run_counted_sum(counted(10,each), 275, 1, under_budget(13), SumSteps,
                               counterexample([7,3,3], SavedBill)),
        SavedBill = "AXicY2EAAi5GIMEModhReMwABDgAQQ==",
        Packet = [3,7,3,3], Repeat = step(unreported,none,Packet,fail,null),
        SumSteps = [step(generate,none,Packet,fail,Details), Repeat, Repeat, Repeat, Repeat,
                 step(final,none,Packet,fail,Details)],
        hegel::run_counted_sum(counted(10,shared), 275, 1, under_budget(13), _, passed(1)),
        hegel::integer_list_blob([2,3,4,8], Bill),
        hegel::replay_counted_sum(integer(0,8), shared, Bill, CostItems, Total),
        CostItems = [3,4], Total = 7,
        hegel::replay(under_budget(7), counterexample(CostItems), fail),
        hegel::replay(under_budget(8), counterexample(CostItems), pass),
        \+ hegel::replay_counted_sum(integer(0,7), shared, Bill, _, _),
        hegel::integer_list_blob([2,1,33,66], Till),
        hegel::replay_counted(integer(0,66), shared, Till, Items),
        Items = [1,33],
        hegel::replay(under_budget(34), counterexample(Items), fail),
        hegel::replay(under_budget(35), counterexample(Items), pass),
        \+ hegel::replay_counted(integer(0,65), shared, Till, _),
        hegel::replay_counted(integer(0,65), each, Till, Items),
        hegel::integer_list_blob([3,1,33], Missing),
        \+ hegel::replay_counted(integer(0,100), each, Missing, _),
        hegel::integer_list_blob([7,128,255], Receipt),
        Receipt = "AXicY2YAAi5GIMHOwMUEpBoYIPR/BgAJ1gGt",
        hegel::replay_list(integer(0,128), 2, Receipt, Prices),
        Prices = [7,128],
        hegel::replay(under_budget(135), counterexample(Prices), fail),
        hegel::replay(under_budget(136), counterexample(Prices), pass),
        hegel::integer_list_blob(Prices, Pair),
        Pair = "AAIAAAAACgEAAAAHAAoCAAAAgAA=",
        hegel::replay_list(integer(0,1), 0, Receipt, []),
        hegel::integer_list_blob([], "AAAAAAA="),
        \+ hegel::replay_list(integer(0,128), 3, Receipt, _),
        \+ hegel::replay_list(integer(0,255), 3, Pair, _),
        WithBoolean = "AAMAAAAACgEAAAAHAAoCAAAAgAABAQ==",
        hegel::replay_list(integer(0,255), 2, WithBoolean, Prices),
        \+ hegel::replay_list(integer(0,255), 3, WithBoolean, _),
        hegel::check(uuid(4,false), 42, 32, version_four, passed(32)),
        hegel::check(ipv4(4294967294,31), 42, 16, point_to_point, passed(16)),
        hegel::check(ipv6(false), 42, 16, packed_ipv6, passed(16)),
        hegel::check(ipv6(true), 42, 16, packed_ipv6, counterexample("0.0.0.0")),
        hegel::replay(nonnegative, Failed, fail),
        hegel::replay(square, Failed, pass).
:- end_object.
