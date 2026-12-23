:- use_module(aufheben).
:- use_module(protocol).
:- use_module(library(http/json)).
:- use_module(library(lists)).
:- use_module(library(apply)).

square(X) :- X*X >= 0.
nonnegative(X) :- X >= 0.
reflexive(X-X).
boolean_value(B) :- memberchk(B,[false,true]).

endpoints([false,[true,_],_]).
always_pass(_,pass).

tests :-
    Nested = tuple([boolean(0.0),tuple([boolean(1.0),boolean(0.5)]),boolean(0.25)]),
    check(Nested,42,24,endpoints,passed(24)),
    run(Nested,42,14,always_pass,Trace,passed(14)),
    nth1(2,Trace,trial([false,[true,false],true],pass,
        [boolean(0.0,false),boolean(1.0,true),boolean(0.5,false),boolean(0.25,true)])),
    nth1(13,Trace,trial([false,[true,true],false],pass,_)),
    answer(_{seed:42,budget:1,program:_{kind:"tuple",parts:[
        _{kind:"weighted",p:0.0},_{kind:"tuple",parts:[_{kind:"weighted",p:1.0},_{kind:"boolean"}]},
        _{kind:"weighted",p:0.25}]}},Tuple),
    [Event]=Tuple.trace, Event.draws=[[false,[true,false],true]],
    [Zero,One,Fair,Biased]=Event.choice_nodes,
    Zero.was_forced=true, One.was_forced=true, Fair.was_forced=false, Biased.was_forced=false,
    check(tuple([]),42,32,=([]),passed(1)),
    Huge is 1<<1024,
    check(integer(0,Huge),3569362060064302749,1,=(52233097932781),passed(1)),
    check(integer(0,Huge),3569362060064302750,1,=(659),passed(1)),
    check(integer(-100,100),42,100,square,passed(100)),
    check(integer(-2,4),42,2,nonnegative,counterexample(-1)),
    check(integer(-2,4),42,1,nonnegative,counterexample(-1)),
    check(boolean(0.25),42,100,boolean_value,passed(100)),
    check(pair(integer(1,1),integer(1,1)),0,10,reflexive,passed(10)),
    check(pair(integer(-100,100),integer(-100,100)),42,10,reflexive,counterexample(X-Y)),
    X =\= Y,
    protocol:decode(["integer","18446744073709551615"],18446744073709551615),
    protocol:encode(-9223372036854775808,["integer","-9223372036854775808"]),
    answer(_{seed:42,budget:2,program:_{kind:"weighted",p:1.0}},Response),
    [E,E2]=Response.trace, E.draws=[true], E2.draws=[true],
    [Node]=E.choice_nodes, Node.was_forced=true,
    answer(_{seed:42,budget:2,program:_{kind:"integer",lo:1,hi:1,multiple_of:2}},Filtered),
    Filtered.result.status=health_check,
    writeln('Property and protocol checks passed').

verify :-
    current_prolog_flag(argv,Paths),
    Paths=[_|_],
    findall(N,(member(Path,Paths),corpus(Path,N)),Sizes),
    include(>(0),Sizes,Skipped),length(Skipped,S),
    include(=<(0),Sizes,Matched),length(Matched,M),sum_list(Matched,Calls),
    format('~d histories, ~d callbacks, ~d skipped~n',[M,Calls,S]),
    M > 0.

corpus(Path,N) :-
    setup_call_cleanup(open(Path,read,F,[encoding(utf8)]),json_read_dict(F,Data,[]),close(F)),
    member(Case,Data.runs), P=Case.program,
    ( once(protocol:generator(P.kind,P,_)),
      \+ get_dict(fail_at,P,_) ->
        ( get_dict(budget,Case,B) -> true ; B=Data.settings.test_cases ),
        protocol:decode(_{program:P,seed:Case.seed,budget:B},Request),
        ( once(answer(Request,R)), protocol:encode(R,Tagged),
          atom_json_dict(Text,Tagged,[width(0)]),atom_json_dict(Text,Actual,[]),
          Actual.trace = Case.trace, Actual.result = Case.result ->
            length(Case.trace,N)
        ; throw(mismatch(Path,Case.seed,P)) )
    ; N = -1 ).
