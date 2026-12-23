:- module(protocol, [serve/1, answer/2]).
:- use_module(aufheben).
:- use_module(ieee).
:- use_module(floats,[replay_choice/4]).
:- use_module(library(http/json)).
:- use_module(library(readutil)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- meta_predicate serve(2).

serve(Answer) :-
    read_line_to_string(user_input,Line),
    ( Line == end_of_file -> true
    ; ( catch((atom_json_dict(Line,D,[]), decode(D,Q), once(call(Answer,Q,R)), encode(R,Json),
               atom_json_dict(Out,Json,[width(0)])), _, fail) ->
            writeln(Out)
      ; writeln('{"error":"unsupported or invalid request"}') ),
      flush_output, serve(Answer)
    ).

encode(V,X) :- integer(V), abs(V) >= 1<<63, !, number_string(V,S), X=["integer",S].
encode(V,X) :- is_list(V), !, maplist(encode,V,X).
encode(V,X) :- is_dict(V), !, dict_pairs(V,_,Pairs), maplist(enc,Pairs,Out), dict_pairs(X,obj,Out).
encode(V,V).
enc(K-V,K-X) :- encode(V,X).
decode(["integer",S],V) :- string(S), number_string(V,S), integer(V), abs(V) >= 1<<63, !.
decode(V,X) :- is_list(V), !, maplist(decode,V,X).
decode(V,X) :- is_dict(V), !, dict_pairs(V,_,Pairs), maplist(dec,Pairs,Out), dict_pairs(X,obj,Out).
decode(V,V).
dec(K-V,K-X) :- decode(V,X).

generator("ipv4",P,G) :-
    ( get_dict(base,P,Base) -> G=ipv4(Base,P.prefix) ; G=ipv4 ).
generator("ipv6",P,ipv6(Mixed)) :- Mixed=P.mixed.
generator("uuid",P,uuid(Version,Nil)) :- Version=P.version, Nil=P.allow_nil.
generator("float",P,floating(W,P)) :- W=P.width.
generator("counted",P,counted(H,Mode)) :-
    P.lo=0, H=P.hi,
    ( get_dict(sized,P,true) -> Mode=shared ; Mode=each ).
generator("dependent",P,dependent(L,H)) :- L=P.lo, H=P.hi.
generator("integer",P,integer(L,H)) :- L=P.lo, H=P.hi.
generator("boolean",_,boolean(0.5)).
generator("weighted",P,boolean(Q)) :- Q=P.p.
generator("affine",P,affine(integer(L,H),A,B)) :- L=P.lo, H=P.hi, A=P.scale, B=P.offset.
generator("sample",P,sample(Xs)) :- Xs=P.values.
generator("constant",P,constant(V)) :- V=P.value.
generator("tuple",P,tuple(Parts)) :- maplist(component,P.parts,Parts).
component(P,G) :- generator(P.kind,P,G).

judge(P,X,V) :-
    ( (get_dict(even_only,P,true), X mod 2 =\= 0 ; get_dict(multiple_of,P,D), X mod D =\= 0) ->
        (get_dict(suppress_filter,P,true) -> V=reject(true) ; V=reject(false))
    ; get_dict(fail_at,P,L), X >= L, (\+get_dict(fail_through,P,_) ; X =< P.fail_through) -> V=fail
    ; V=pass ).

node(floating(C,Raw), _{type:float,value:X,was_forced:false,constraints:C}) :- float_wire(Raw,X).
node(integer(L,H,X), _{type:integer, value:X, was_forced:false,
    constraints:_{min_value:L, max_value:H, shrink_towards:0, weights:null}}).
node(marker(P,X,F), _{type:boolean,value:X,was_forced:F,constraints:_{p:P}}).
node(boolean(P,X), _{type:boolean, value:X, was_forced:F, constraints:_{p:P}}) :-
    ( (P =:= 0 ; P =:= 1) -> F=true ; F=false ).

event(trial(X,V,Ns), _{phase:generate, verdict:T, draws:Draws, choice_nodes:Nodes}) :-
    ( X=triple(A,B,C) -> Draws=[A,B,C]
    ; Ns=[floating(_,_)] -> draw_hex(X,Draw), Draws=[Draw]
    ; Draws=[X] ),
    ( V=reject(_) -> T=reject ; T=V ), maplist(node,Ns,Nodes).

counted_event(step(Phase,Accepted,Draws,V,Ns),Event) :-
    ( V=reject(_) -> Verdict=reject ; Verdict=V ),
    ( Ns=null -> Nodes=null ; maplist(node,Ns,Nodes) ),
    Base=_{phase:Phase,draws:Draws,verdict:Verdict,choice_nodes:Nodes},
    ( Phase=shrink -> Event=Base.put(accepted,Accepted) ; Event=Base ).

result(counterexample(Xs,Blob),_{status:fail,draws:[N|Xs],blob:Blob}) :- length(Xs,N).
result(passed(_), _{status:pass}).
result(unsatisfiable, _{status:unsatisfiable}).
result(filtered, _{status:health_check,check:filter_too_much}).

answer(Q,_{event:Event,blob:Blob}) :-
    get_dict(op,Q,"replay"), P=Q.program, memberchk(P.kind,["counted","counted-sum"]), !,
    get_dict(fail_at,P,Start), integer(Start),
    ( get_dict(fail_through,P,End) -> integer(End) ; true ),
    ( get_dict(sized,P,true) -> Mode=shared ; Mode=each ),
    counted_choices(integer(P.lo,P.hi),Mode,Q.blob,Xs,Choices),
    length(Xs,N),
    ( P.kind="counted-sum" -> sum_list(Xs,Value) ; Value=N ),
    judge(P,Value,Verdict), memberchk(Verdict,[pass,fail]),
    Draws=[N|Xs], integer_list_blob(Draws,Blob),
    maplist(node,Choices,Nodes),
    Event=_{phase:final,verdict:Verdict,draws:Draws,choice_nodes:Nodes}.
answer(Q,_{event:Event,blob:Blob}) :-
    get_dict(op,Q,"replay"), P=Q.program, P.kind="list", !,
    N=P.minimum, M=P.maximum, L=P.lo, H=P.hi,
    \+ (member(K,[even_only,multiple_of,weights,shrink_towards]), get_dict(K,P,_)),
    \+ get_dict(unique,P,true),
    ( N=:=M ->
        replay_list(integer(L,H),N,Q.blob,Xs),
        maplist(integer_choice(L,H),Xs,Choices), integer_list_blob(Xs,Blob)
    ; replay_marked(integer(L,H),N,M,Q.blob,Xs,Choices), marked_blob(Xs,Blob) ),
    sum_list(Xs,Sum), judge(P,Sum,Verdict),
    event(trial(Xs,Verdict,Choices),Generated), Event=Generated.put(phase,final).
answer(Q,_{event:Event,blob:Blob}) :-
    get_dict(op,Q,"replay"), !,
    P=Q.program, generator(P.kind,P,G),
    replay(G,P,Q.blob,Value,Choice,Verdict,Blob),
    event(trial(Value,Verdict,[Choice]),Generated), Event=Generated.put(phase,final).
answer(Q,_{trace:Trace,result:Result}) :-
    ( get_dict(op,Q,Op) -> Op="run" ; true ), P=Q.program, P.kind="counted-sum", !,
    get_dict(shrink,P,Shrink), get_dict(fail_at,P,Start), integer(Start),
    ( get_dict(fail_through,P,End) -> integer(End) ; true ),
    ( get_dict(multiple_of,P,D) -> integer(D), D>0 ; true ),
    generator("counted",P,G),
    ( Shrink==true ->
        ( Start=0 ; Start=1, between(1,10,P.hi), ( var(D) -> true ; D=1 ) ),
        ( var(End) -> true ; End>=Start )
    ; Shrink==false ),
    run_counted_sum(G,Q.seed,Q.budget,Shrink,judge(P),Steps,Outcome),
    ( Shrink==true, Start=1 -> Outcome=counterexample([1],_) ; true ),
    maplist(counted_event,Steps,Trace), result(Outcome,Result).
answer(Q,_{trace:Trace,result:Result}) :-
    ( get_dict(op,Q,Op) -> Op="run" ; true ), P=Q.program, generator(P.kind,P,G),
    (get_dict(budget,Q,Budget) -> true ; Budget=32),
    ( G=counted(_,_) ->
        run_counted(G,Q.seed,Budget,judge(P),Steps,Outcome),
        maplist(counted_event,Steps,Trace)
    ; run(G,Q.seed,Budget,judge(P),Trials,Outcome), maplist(event,Trials,Trace) ),
    result(Outcome,Result).

integer_choice(L,H,X,integer(L,H,X)).

replay(floating(W,P),P,Input,Value,Choice,fail,Blob) :-
    replay_choice(floating(W,P),Input,Value,Choice),
    Choice=floating(_,Raw), float_blob(Raw,Blob).
replay(G,P,Input,Value,integer(L,H,X),Verdict,Blob) :-
    ( G=integer(L,H) -> A=1, B=0
    ; G=affine(integer(L,H),A,B), integer(A), integer(B) ),
    get_dict(fail_at,P,Start), integer(Start),
    ( get_dict(fail_through,P,End) -> integer(End) ; true ),
    replay_integer(integer(L,H),Input,X),
    Value is A*X+B, judge(P,Value,Verdict), memberchk(Verdict,[pass,fail]),
    integer_blob(X,Blob).
