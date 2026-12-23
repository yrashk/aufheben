:- use_module(aufheben).
:- use_module(protocol).
:- use_module(ieee).
:- use_module(library(http/json)).
:- use_module(library(lists)).
:- use_module(library(apply)).

square(X) :- X*X >= 0.
nonnegative(X) :- X >= 0.
reflexive(X-X).
boolean_value(B) :- memberchk(B,[false,true]).

endpoints([false,[true,_],_]).
always_pass(_,pass).

version_four(X) :-
    sub_string(X,12,1,19,"4"),
    sub_string(X,16,1,15,Variant), sub_string("89ab",_,1,_,Variant).

address_tests :-
    check(uuid(4,false),42,32,version_four,passed(32)),
    run(uuid(0,true),42,9,always_pass,[First|Rest],passed(9)),
    First=trial("00000000000000000000000000000001",pass,
                [boolean(0.1,false),integer(0,_,0),integer(0,_,0)]),
    last(Rest,trial("00000000000000000000000000000000",pass,[boolean(0.1,true)])),
    check(ipv4(0xffffffff,32),42,12,=("255.255.255.255"),passed(12)),
    \+ check(ipv4(1,31),42,1,_,_),
    run(ipv6(true),42,5,always_pass,[_,A,B,C,D],passed(5)),
    A=trial("118.211.136.32",pass,[integer(0,1,0),integer(0,1,0),_,_,_,_]),
    B=trial("00000000000002c3000000000000000f",pass,[integer(0,1,1),integer(0,1,0),_,_]),
    C=trial("192.52.193.56",pass,[_,integer(0,1,1),integer(0,23,15),integer(0,255,56)]),
    Max is (1<<121)-1,
    D=trial("fc00000000000000000000000000002a",pass,
        [_,integer(0,1,1),integer(0,19,18),integer(0,Max,42)]).

unit_fraction(X) :- X>0, X<1.

float_tests :-
    current_prolog_flag(float_overflow,Policy),
    check(floating(32,_{lo:0,hi:1,lo_open:true,hi_open:true}),42,32,unit_fraction,passed(32)),
    current_prolog_flag(float_overflow,Policy),
    run(floating(32,_{}),0,3,always_pass,[_,A,B],passed(3)),
    A=trial(-2.0920392797734534e38,pass,[floating(_,-2.0920393693175076e38)]),
    B=trial(-1.4984655624033256e37,pass,[floating(_,1.3284790716137462e308)]),
    answer(_{seed:0,budget:2,program:_{kind:"float",width:64,hi: -0.0}},Answer),
    [Event|_]=Answer.trace, Event.draws=[["f64","8000000000000000"]],
    [Node]=Event.choice_nodes, Node.value=["float",9223372036854775808],
    run(floating(32,_{lo: -1.401298464324817e-45,hi:1.401298464324817e-45,
                      lo_open:true,hi_open:true}),1469123,1,always_pass,[Only],passed(1)),
    Only=trial(0.0,pass,[floating(C,0.0)]),
    C.min_value=["float",9223372036854775808], C.max_value=0.0,
    pattern(32,1.0000000596046448,0x3f800000),
    pattern(32,1.0000001788139343,0x3f800002),
    real(64,0xfff0000000000123,Nan), draw_hex(Nan,["f64","fff0000000000123"]),
    real(64,1,5.0e-324), pattern(64,5.0e-324,1).

% Two 8192-byte recordings from the pinned V1 writer. Repeating a run
% after 600 or 900 two-byte readings exercises distance codes 24 and 25.
long_counted(K,Blob) :-
    numlist(150,161,Run),
    length(Gap,K), maplist(=(128),Gap),
    R is 988-K, length(Pad,R), maplist(=(128),Pad),
    length(Zeros,12), maplist(=(0),Zeros),
    append([Run,Gap,Run,Pad,Zeros],Xs),
    integer_list_blob([1024|Xs],Blob),
    replay_counted(integer(0,164864), shared, Blob, Xs),
    \+ replay_counted(integer(0,164863), shared, Blob, _).

within_ten(Xs) :- sum_list(Xs,Total), Total =< 10.

keep_triples(Xs,V) :-
    length(Xs,N),
    ( N mod 3 =:= 0 -> V=pass ; V=reject(false) ).

two_triples(N,V) :-
    ( N mod 3 =\= 0 -> V=reject(false)
    ; N < 6 -> V=fail
    ; V=pass ).

fail_count(_,fail).

empty_only(N,V) :- ( N=:=0 -> V=pass ; V=fail ).

paired_batch(N,V) :-
    ( N mod 2 =\= 0 -> V=reject(false)
    ; between(1,4,N) -> V=fail
    ; V=pass ).

third_slot_bug(N,V) :- ( N=:=3 -> V=fail ; V=pass ).

many_reading_tests :-
    run_counted(counted(6,shared),42,32,third_slot_bug,Steps,counterexample([0,0,0],Token)),
    Token="AXicY2EAAi5GIMEMoRhQKQADtAA0",
    replay_counted(integer(0,6),shared,Token,[0,0,0]),
    length(Steps,229),
    nth1(5,Steps,step(generate,none,[3,2,2,0],fail,_)),
    nth1(16,Steps,step(shrink,false,[2,2,2],pass,_)),
    nth1(22,Steps,step(shrink,true,[3,0,0,0],fail,_)),
    nth1(23,Steps,step(shrink,false,[2,0],interrupted,_)),
    P=_{kind:"counted",lo:0,hi:6,sized:true,multiple_of:3,fail_at:1,fail_through:6},
    answer(_{program:P,seed:42,budget:32},Filtered),
    Filtered.result.blob=Token,
    nth1(16,Filtered.trace,Rejected), Rejected.verdict=reject, Rejected.draws=[2,2,2],
    answer(_{program:P.put(fail_at,4),op:"replay",blob:Token},Fixed),
    Fixed.event.verdict=pass, Fixed.event.draws=[3,0,0,0], Fixed.blob=Token,
    Ten=_{kind:"counted",lo:0,hi:10,fail_at:10,fail_through:10},
    answer(_{program:Ten,seed:42,budget:32},Long),
    length(Long.trace,206),
    Long.result.blob="AXicpcUxEQAADMJAuhb/foFDAhnyhPvLCkYEGegAjw==",
    findall(I,(nth1(I,Long.trace,E),E.phase=shrink,E.accepted=true),[78,79,83,84,85,86]),
    Long.result.draws=[10,0,0,0,0,0,0,0,0,0,0].

two_reading_tests :-
    run_counted(counted(6,shared),42,32,paired_batch,Steps,counterexample([0,0],Token)),
    Token="AXicY2YAAi5GIMEEoaA8BgACLAAn",
    replay_counted(integer(0,6),shared,Token,[0,0]),
    length(Steps,296), nth1(7,Steps,step(generate,none,[4,0,1,0,1],fail,_)),
    findall(X,member(step(shrink,_,[1,X],reject(false),_),Steps),[0,5,5,6,1,2,3]),
    nth1(18,Steps,step(shrink,true,[2,0,1],fail,_)),
    last(Steps,step(final,none,[2,0,0],fail,_)),
    P=_{kind:"counted",lo:0,hi:6,fail_at:2,fail_through:4},
    answer(_{program:P,seed:42,budget:32},Plain),
    length(Plain.trace,62), Plain.result.blob=Token,
    findall(D,(member(E,Plain.trace), E.phase=shrink, E.accepted=true, D=E.draws),
            [[2,5,6],[2,0,0]]),
    Filtered=P.put(_{sized:true,multiple_of:2,fail_at:1}),
    answer(_{program:Filtered,op:"replay",blob:Token},R),
    R.event.verdict=fail, R.event.draws=[2,0,0],
    answer(_{program:Filtered.put(fail_through,1),op:"replay",blob:Token},Fixed),
    Fixed.event.verdict=pass, Fixed.blob=Token,
    Impossible=Filtered.put(_{hi:4,fail_through:1}),
    answer(_{program:Impossible,seed:42,budget:8},Passed),
    Passed.result.status=pass, length(Passed.trace,10),
    findall(D,(member(E,Passed.trace),E.verdict=reject,D=E.draws),[[1,1],[3,0,1,0]]).

one_reading_tests :-
    run_counted(counted(6,shared),8,1,empty_only,History,counterexample([0],Token)),
    Token="AAIAAAAACgEAAAABAAoBAAAAAA==",
    replay_counted(integer(0,6),shared,Token,[0]),
    length(History,355),
    History=[step(generate,none,[3,2,1,1],fail,_)|_],
    nth1(7,History,step(shrink,false,[0],pass,_)),
    nth1(8,History,step(shrink,true,[1,2],fail,_)),
    nth1(9,History,step(shrink,false,[1,0],fail,_)),
    nth1(14,History,step(shrink,false,[2,1],interrupted,_)),
    last(History,step(final,none,[1,0],fail,[integer(0,6,1),integer(0,6,0)])),
    P=_{kind:"counted",lo:0,hi:4,fail_at:1,fail_through:2,multiple_of:1},
    answer(_{seed:42,budget:32,program:P},Reply),
    length(Reply.trace,29), Reply.result.draws=[1,0], Reply.result.blob=Token,
    nth1(11,Reply.trace,Long), Long.draws=[4,0,0,3,3], Long.verdict=pass,
    answer(_{op:"replay",program:P.put(fail_at,2),blob:Token},Changed),
    Changed.event.verdict=pass, Changed.event.draws=[1,0], Changed.blob=Token,
    run_counted(counted(1,shared),42,1,empty_only,[step(generate,none,[0],pass,_)],passed(1)).

counted_failure_tests :-
    run_counted(counted(17,shared),42,1,two_triples,History,counterexample([],Token)),
    Token="AAEAAAAACgEAAAAA", replay_counted(integer(0,17),shared,Token,[]),
    length(History,30),
    History=[step(generate,none,[4|_],reject(false),_),
             step(generate,none,[14|_],reject(false),_),
             step(generate,none,[3,4,3,1],fail,_)|_],
    nth1(9,History,step(shrink,false,[0],fail,_)),
    nth1(10,History,step(shrink,false,[1,9],reject(false),_)),
    nth1(11,History,step(shrink,false,[17|Partial],interrupted,_)),
    Partial=[0,0,0,0,0,0,1,0,0,1,1,1,0,1,1,0],
    last(History,step(final,none,[0],fail,[integer(0,17,0)])),
    run_counted(counted(15,each),7624080738303461111,1,fail_count,Sweeps,counterexample([],Token)),
    length(Sweeps,67),
    findall(Xs,member(step(shrink,true,Xs,fail,_),Sweeps),
            [[11,0,0,2,12,8,8,0,9,6,0,0],[11,0,0,2,12,0,0,0,9,6,0,0],[0]]),
    run_counted(counted(0,each),0,1,fail_count,Zero,counterexample([],Token)),
    length(Zero,7),
    \+ run_counted(counted(66,each),0,2,fail_count,_,_).

counted_generation_tests :-
    check(counted(10,shared),42,100,within_ten,passed(100)),
    check(counted(10,each),42,100,within_ten,counterexample([5,2,3,1,5,10,9,1])),
    run(counted(10,shared),42,12,keep_triples,Trace,passed(12)),
    length(Trace,31),
    findall(N,member(trial(_,_,[integer(0,10,N)|_]),Trace),
            [0,2,8,1,5,0,6,9,8,9,8,0,4,7,8,3,7,2,6,8,2,9,5,10,8,10,0,7,10,9,9]),
    % Copies at step eleven grow or truncate the original suffix.
    forall(member(Seed-Before-After,[8-[4,6,6,5,6]-[4,6,6,5,6,6],16-[2,1]-[2]]),
           (run(counted(6,each),Seed,11,always_pass,Trials,passed(11)),
            nth1(10,Trials,trial(Before,pass,_)), last(Trials,trial(After,pass,_)))),
    P=_{kind:"counted",lo:0,hi:10,sized:true,multiple_of:3},
    answer(_{seed:42,budget:12,program:P},Reply),
    length(Reply.trace,31), nth1(2,Reply.trace,Second),
    Second.verdict=reject, Second.draws=[2,A,B],
    Second.choice_nodes=[_,X,Y], X.value=A, Y.value=B,
    X.constraints.max_value=5, Y.constraints.max_value=5.

positive_total(Total,Verdict) :- ( Total >= 1 -> Verdict=fail ; Verdict=pass ).
empty_limit(Total,Verdict) :- ( Total >= 0 -> Verdict=fail ; Verdict=pass ).
price_limit(Total,Verdict) :- ( Total >= 13 -> Verdict=fail ; Verdict=pass ).

counted_sum_tests :-
    run_counted_sum(counted(10,each),38,1,true,positive_total,Unit,counterexample([1],Token)),
    Unit=[step(generate,none,[3,1,10,4],fail,_)|_],
    nth1(8,Unit,step(shrink,true,[1,1],fail,_)),
    nth1(9,Unit,step(shrink,false,[1,0],pass,_)),
    replay_counted_sum(integer(0,10),each,Token,[1],1),
    run_counted_sum(counted(10,each),275,1,true,positive_total,Lower,counterexample([1],Token)),
    nth1(8,Lower,step(shrink,true,[1,7],fail,_)),
    nth1(10,Lower,step(shrink,false,[7],interrupted,_)),
    nth1(11,Lower,step(shrink,false,[7],interrupted,_)),
    nth1(12,Lower,step(shrink,true,[1,1],fail,_)),
    \+ run_counted_sum(counted(10,each),2,1,true,positive_total,_,_),
    run_counted_sum(counted(10,each),275,1,true,empty_limit,EmptyHistory,
                    counterexample([],"AAEAAAAACgEAAAAA")),
    nth1(7,EmptyHistory,step(shrink,false,[0],fail,_)),
    run_counted_sum(counted(10,each),275,1,price_limit,History,counterexample([7,3,3],Blob)),
    Blob="AXicY2EAAi5GIMEModhReMwABDgAQQ==",
    Packet=[3,7,3,3], Repeat=step(unreported,none,Packet,fail,null),
    History=[step(generate,none,Packet,fail,Nodes),Repeat,Repeat,Repeat,Repeat,
             step(final,none,Packet,fail,Nodes)],
    run_counted_sum(counted(10,shared),275,1,price_limit,_,passed(1)),
    Rule=_{kind:"counted-sum",lo:0,hi:10,fail_at:13,shrink:false},
    Run=_{seed:275,budget:1,program:Rule},
    answer(Run,Failure), Failure.result.blob=Blob,
    \+ answer(Run.put(program,Rule.put(shrink,true)),_),
    answer(Run.put(program,Rule.put(fail_through,12)),Below), Below.result.status=pass,
    integer_list_blob([2,3,4,8],Saved),
    replay_counted_sum(integer(0,8),shared,Saved,Readings,Total),
    Readings=[3,4], Total=7,
    P=_{kind:"counted-sum",lo:0,hi:8,sized:true,fail_at:7,fail_through:7,multiple_of:7},
    Q=_{op:"replay",program:P,blob:Saved},
    answer(Q,Hit), Hit.event.verdict=fail, Hit.event.draws=[2,3,4],
    Hit.blob="AXicY2YAAi5GIMEEoZghFAsAAkgALg==",
    answer(Q.put(program,P.put(fail_through,6)),Upper),
    Upper.event.verdict=pass, Upper.blob=Hit.blob,
    answer(Q.put(program,P.put(fail_at,8)),Raised),
    Raised.event.verdict=pass, Raised.blob=Hit.blob,
    \+ answer(Q.put(program,P.put(multiple_of,2)),_),
    \+ answer(Q.put(program,P.put(hi,7)),_),
    \+ answer(_{op:"run",program:P,seed:42,budget:1},_),
    integer_list_blob([0,4],Empty),
    replay_counted_sum(integer(0,8),shared,Empty,[],0),
    Max is 1<<63, Twice is 2*Max, integer_list_blob([2,Max,Max],Big),
    replay_counted_sum(integer(0,Max),each,Big,[Max,Max],Twice).

counted_replay_tests :-
    long_counted(600,"AXic7djJDYMAEAPAJeKVqlNFLu5OAeESEOIxfnjkFty0VfV8bFXt4Tv7E7/xF/+xi30c4hinOMclvkiSJEmSJMkb6x8jSZIkeYVN7TmTFXtpLLw="),
    long_counted(900,"AXic7dm5EYMAEAPAw0Pkql2FP/5OgUEhIRmrQDuqQU1bVc/HVtUevrM/8Rt/8R+72MchjnGKc1ziiyRJkiRJkiRJkuRt9D+S5za150pWZPUsvA=="),
    integer_list_blob([2,1,33,66], Saved),
    replay_counted(integer(0,66), shared, Saved, Readings),
    Readings = [1,33],
    replay_counted(integer(0,65), each, Saved, Readings),
    \+ replay_counted(integer(0,65), shared, Saved, _),
    integer_list_blob([1,33,0], One),
    integer_list_blob([2,33,0], Two),
    replay_counted(integer(0,65), shared, One, [33]),
    \+ replay_counted(integer(0,65), shared, Two, _),
    integer_list_blob([0,1], Empty),
    replay_counted(integer(0,0), shared, Empty, []),
    integer_list_blob([2147483647], Huge),
    \+ replay_counted(integer(0,2147483647), each, Huge, _),
    length(Xs,254), maplist(=(0),Xs),
    integer_list_blob([254|Xs], Full),
    replay_counted(integer(0,254), shared, Full, Xs),
    P = _{kind:"counted", lo:0, hi:66, sized:true, fail_at:2},
    Q = _{op:"replay", program:P, blob:Saved},
    answer(Q,R), R.event.verdict=fail, R.event.draws=[2,1,33],
    R.blob="AXicY2YAAi5GIMEEoRghlCIAAlUASQ==",
    R.event.choice_nodes=[Count,A,B],
    Count.constraints.max_value=66, A.constraints.max_value=33, B.constraints.max_value=33,
    answer(Q.put(program,P.put(fail_at,3)),Pass), Pass.event.verdict=pass,
    \+ answer(Q.put(program,P.put(multiple_of,3)),_),
    del_dict(fail_at,P,_,NoPredicate),
    \+ answer(Q.put(program,NoPredicate),_).

list_replay_tests :-
    % F258 reduced to 31 signed choices.
    integer_list_blob([-63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335, -981, -32768, 20419, -571, 17403, 8989, -3263],
        "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw="),
    Marked = "AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==",
    replay_list(integer(-5,5), sizes(1,3), Marked, [-3]),
    replay_list(integer(-5,5), sizes(2,3), Marked, [-3,5]),
    marked_blob([-3,5], "AAUAAAABAQAKAQAAAP0BAQAKAQAAAAUBAA=="),
    \+ replay_list(integer(-5,4), sizes(2,3), Marked, _),
    Distant is 91020243411355680035258945, Far is Distant+(Distant<<32400)+(1<<32680),
    integer_blob(Far,"AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"),
    integer_list_blob([7,9,128],Saved),
    Saved="AXicY2YAAi5GIMEOoTgZuJiAVAMDAAP6ALY=",
    replay_list(integer(0,9),2,Saved,[7,9]),
    replay_list(integer(0,9),0,Saved,[]),
    integer_list_blob([],"AAAAAAA="),
    \+ replay_list(integer(0,127),3,Saved,_),
    Flag="AAMAAAAACgEAAAAHAAoBAAAACQEB",
    replay_list(integer(0,9),2,Flag,[7,9]),
    \+ replay_list(integer(0,128),3,Flag,_),
    % The suffix is unused but must be structurally valid.
    \+ replay_list(integer(0,9),2,"AAMAAAAACgEAAAAHAAoBAAAACQ==",_),
    P=_{kind:"list",minimum:2,maximum:2,lo:0,hi:9,fail_at:16},
    answer(_{op:"replay",program:P,blob:Saved},Reply),
    Reply.event.draws=[[7,9]], Reply.event.verdict=fail,
    Reply.blob="AAIAAAAACgEAAAAHAAoBAAAACQ==",
    \+ replay_list(integer(0,128),3,Reply.blob,_),
    answer(_{op:"replay",program:P.put(fail_at,17),blob:Saved},Passing),
    Passing.event.verdict=pass, Passing.blob=Reply.blob,
    Huge is 1<<100, Negative is -Huge,
    integer_list_blob([Negative,Huge],Wide),
    replay_list(integer(Negative,Huge),2,Wide,[Negative,Huge]).

integer_replay_tests :-
    % One extra magnitude byte changes the reference's DEFLATE block.
    forall(member(Bit-Tape,[288-"AXicY2QAAi5VBuIAIwAH8AAy",
                            296-"AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz",
                            8104-"AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg=="]),
           (Value is 1<<Bit, integer_blob(Value,Tape),
            replay_integer(integer(Value,Value),Tape,Value))),
    G=integer(-200,300),
    integer_blob(-129,Canonical), Canonical="AAEAAAAACgIAAAB//w==",
    % Redundant ff sign extension, compressed and uncompressed.
    P=_{kind:"integer",lo: -200,hi:300,fail_at: -129,fail_through: -129},
    forall(member(Tape,["AAEAAAAACgMAAAB///8=","AXicY2QAAi5mIFH//z8ABPkCjA=="]),
           (answer(_{op:"replay",program:P,blob:Tape},R),
            R.blob=Canonical, R.event.phase=final, R.event.verdict=fail,
            R.event.draws=[-129], [Node]=R.event.choice_nodes, Node.value= -129)),
    forall(member(Changed,[P.put(fail_at,-128),P.put(_{fail_at: -200,fail_through: -130})]),
           (answer(_{op:"replay",program:Changed,blob:Canonical},Pass),
            Pass.event.verdict=pass, Pass.blob=Canonical)),
    % Same bit pattern in legacy signed and unsigned single-byte records.
    replay_integer(G,"AAEAAAAAAP8=", -1),
    replay_integer(G,"AAEAAAAABf8=",255),
    replay_integer(G,"AAEAAAAACgAAAAA=",0),
    forall(member(Bad,["AAEAAAAACgIAAAB/","AXicY2QAAi4mIFH/HwACZwE=","AAEAAAABAQ=="]),
           \+ replay_integer(G,Bad,_)),
    \+ replay_integer(integer(-128,300),Canonical,_),
    \+ replay_integer(integer(100,0),Canonical,_),
    forall((member(K,[7,63,127,255,1023,4095]), Limit is 1<<K,
            member(Expr,[Limit,Limit-1,-Limit,-Limit-1]), X is Expr),
           (integer_blob(X,B), replay_integer(integer(X,X),B,X))).

replay_tests :-
    Raw = 1.0000000596046448,
    float_blob(Raw,Blob), Blob="AAEAAAACAAAAEAAA8D8=",
    replay_float(floating(64,_{}),Blob,Raw),
    replay_float(floating(32,_{}),Blob,1.0),
    % Validate before projecting to 1.0, even though 1.0 itself fits.
    \+ replay_float(floating(32,_{hi:1.0}),Blob,_),
    \+ replay_float(floating(32,_{lo:1.0,lo_open:true}),Blob,_),
    Compressed="AXicY2RgYGACYgEGhg/2AAKbAUM=",
    answer(_{op:"replay",program:_{kind:"float",width:32},blob:Compressed},Reply),
    Reply.blob=Blob, Event=Reply.event,
    Event.phase=final, Event.verdict=fail, Event.draws=[["f64","3ff0000000000000"]],
    [Node]=Event.choice_nodes, Node.value=Raw,
    forall(member(X,[-0.0,0.0,1.0Inf,-1.0Inf,5.0e-324,nan(0xfff0000000000123)]),
        (float_blob(X,B),replay_float(floating(64,_{}),B,X))),
    float_blob(-0.0,Zero), \+ replay_float(floating(64,_{lo:0.0}),Zero,_),
    float_blob(5.0e-324,Tiny), \+ replay_float(floating(32,_{}),Tiny,_),
    float_blob(nan(0x7ff8000000000123),Nan), \+ replay_float(floating(64,_{hi:1}),Nan,_),
    % Missing, non-float, trailing and truncated compressed records.
    forall(member(Bad,["AAAAAAA=","AAEAAAABAAAAAAAAAAA=",
                       "AAEAAAACAAAAAAAAAAAA","AXicY2RgYGBiAIMP9gACSw=="]),
           \+ replay_float(floating(64,_{}),Bad,_)).

split_distance(triple(A,B,X)) :- abs(B-A) =:= abs(X-A)+abs(B-X).
ordered(triple(A,B,_)) :- A =< B.

bad_distance(triple(A,B,X)) :- B-A =:= abs(X-A)+abs(B-X).
clock_hour(Offset) :- Hour is Offset mod 24, between(0,23,Hour).
bad_clock(Offset) :- Hour is Offset rem 24, between(0,23,Hour).
unexpected_call(_) :- throw(unexpected_callback).
below(Limit,X) :- X < Limit.
flaky(_) :- ( nb_getval(callback_seen,true) -> true ; nb_setval(callback_seen,true), fail ).

callback_tests :-
    G=dependent(-20,20),
    check(G,42,64,bad_distance,History,counterexample(Trip,Blob)),
    Trip=triple(0,-1,0), Blob="AXicY2YAAi5GBjj1H8oDAAoGASQ=",
    nth1(3,History,step(generate,none,triple(12,-2,0),fail,_)),
    findall(X,member(step(shrink,true,X,fail,_),History),[triple(0,-2,0),Trip]),
    last(History,step(final,none,Trip,fail,
                      [integer(-20,20,0),integer(-20,20,-1),integer(-1,0,0)])),
    forall(member(step(_,_,Value,_,_),History),split_distance(Value)),
    replay(G,bad_distance,Blob,Trip,fail),
    replay(G,split_distance,Blob,Trip,pass),
    check(G,42,64,split_distance,Passes,passed(64)), length(Passes,64),
    % No callback is allowed on a missing, extra, wrong-type or invalid choice.
    forall(member(Values,[[0,-1],[0,-1,0,7],[0,-1,5],[21,0,0]]),
           (integer_list_blob(Values,Invalid), \+ replay(G,unexpected_call,Invalid,_,_))),
    \+ replay(integer(-20,20),unexpected_call,Blob,_,_),
    \+ replay(integer(-2,4),unexpected_call,"AAEAAAABAQ==",_,_),
    \+ replay(G,unexpected_call,"!",_,_),
    check(integer(-2,4),42,2,bad_clock,Clock,counterexample(-1,Token)),
    Token="AAEAAAAACgEAAAD/", nth1(2,Clock,step(generate,none,-1,fail,_)),
    replay(integer(-2,4),bad_clock,Token,-1,fail),
    replay(integer(-2,4),clock_hour,Token,-1,pass),
    \+ replay(integer(0,23),unexpected_call,Token,_,_),
    % Exercise a genuinely reduced scalar and bounds above machine width.
    check(integer(0,100),42,64,below(9),Scalar,counterexample(9,Nine)),
    memberchk(step(shrink,true,9,fail,_),Scalar),
    replay(integer(0,100),below(10),Nine,9,pass),
    forall(between(1,64,T),
           (check(integer(0,100),42,64,below(T),_,counterexample(T,Sample)),
            replay(integer(0,100),below(T),Sample,T,fail),
            Next is T+1, replay(integer(0,100),below(Next),Sample,T,pass))),
    Big is 1<<130, End is Big+4,
    check(integer(Big,End),42,4,below(Big),_,counterexample(Big,BigBlob)),
    replay(integer(Big,End),below(End),BigBlob,Big,pass),
    setup_call_cleanup(nb_setval(callback_seen,false),
        catch((check(integer(0,1),42,1,flaky,_,_),fail),
              error(unstable_property(confirm,_),check/6),true),
        nb_delete(callback_seen)).

dependent_tests :-
    G=dependent(-20,20),
    check(G,42,64,split_distance,passed(64)),
    check(G,42,12,ordered,counterexample(triple(12,-2,0))),
    run(G,42,12,always_pass,Trace,passed(12)),
    nth1(10,Trace,trial(triple(16,4,6),pass,[_,_,integer(4,16,6)])),
    nth1(11,Trace,trial(triple(4,4,4),pass,[_,_,integer(4,4,4)])),
    nth1(12,Trace,trial(triple(16,16,16),pass,[_,_,integer(16,16,16)])),
    L is 1<<160, H is L+4, Y is L+1, number_string(Y,Decimal),
    answer(_{seed:42,budget:2,program:_{kind:"dependent",lo:L,hi:H}},Reply),
    protocol:encode(Reply,Wire), [_,Event]=Wire.trace,
    Tag=["integer",Decimal], Event.draws=[Tag,Tag,Tag],
    [_,_,Third]=Event.choice_nodes,
    Third.constraints.min_value=Tag, Third.constraints.max_value=Tag,
    Huge is 1<<1024, Negative is -Huge,
    check(dependent(Negative,Huge),42,24,split_distance,passed(24)).

tests :-
    callback_tests,
    dependent_tests,
    replay_tests,
    integer_replay_tests,
    many_reading_tests,
    two_reading_tests,
    one_reading_tests,
    counted_failure_tests,
    counted_generation_tests,
    counted_sum_tests,
    counted_replay_tests,
    list_replay_tests,
    float_tests,
    address_tests,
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
