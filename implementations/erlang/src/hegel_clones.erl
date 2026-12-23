-module(hegel_clones).
-export([new/1,collect/1,close/1,reduce/2,siblings/3]).

%% Keep children live until the outer callback returns. A parent may be
%% revisited while one or more descendants are still consuming choices.
new(Parent) ->
    #{root := Root,depth := D,source := Source,phase := Phase,
      nodes := Nodes,pos := Pos} = S = get(Parent),
    D < 100 orelse throw(hegel_overrun),
    Child = make_ref(),
    {ChildSource,Next} = case Source of
        [{clone,Xs}|Rest] -> {Xs,Rest};
        [] -> throw(hegel_overrun);
        [_|_] -> throw(hegel_overrun);
        simple -> {simple,simple};
        {_,_} -> {hegel_stream:clone(Source,Child),Source}
    end,
    put(Child,#{source => ChildSource,root => Root,depth => D+1,
                phase => Phase,nodes => [],pos => 1,serial => 0,spans => []}),
    put(Parent,S#{source := Next,nodes := [{clone,Child}|Nodes],pos := Pos+1}),
    Child.

collect(#{nodes := Nodes}=S) ->
    S#{nodes := [resolve(Node) || Node <- Nodes]}.

resolve({clone,Child}) ->
    #{nodes := Nodes,spans := Spans} = collect(get(Child)),
    #{type => clone,value => lists:reverse(Nodes),was_forced => false,
      constraints => #{spans => spans(Spans)}};
resolve(Node) -> Node.

%% The pinned frontend emits a generator span followed by its primitive.
%% Labels are decimal strings and offsets are local to the child.
spans(Spans) ->
    [[label(K),A-1,B-1,false] || {_,K,{A,B}} <- lists:keysort(1,Spans),
                               K == integers orelse K == integer orelse
                               K == booleans orelse K == boolean].
label(integers) -> <<"12151622342271564127">>;
label(integer) -> <<"4292566895643532246">>;
label(booleans) -> <<"11831254163728645249">>;
label(boolean) -> <<"14264759746430117512">>.

close(TC) ->
    #{nodes := Nodes} = erase(TC),
    [begin close(Child),hegel_stream:close(Child) end || {clone,Child} <- Nodes],
    ok.

%% A scalar leaf is reached through a chain of singleton clone records.
%% Preserve the signed integer ordering even at very wide offsets.
reduce(Nodes,Test) -> leaf(Nodes,0,Test).
leaf([#{type := clone,value := Child}],D,Test) -> leaf(Child,D+1,Test);
leaf([#{type := integer,value := X,constraints := #{min_value := L,max_value := H}}],D,Test) ->
    R = make_ref(), put(R,#{X => true}),
    Trial = fun(Y,Eligible) ->
        case get(R) of
            #{Y := Failed} -> Failed;
            Cache ->
                Failed = Test(wrap(D,[Y]),Eligible),
                put(R,Cache#{Y => Failed}),
                Failed
        end
    end,
    Delete = fun() -> remove(D,Test) end,
    Leaf = fun(N) -> hegel_shrink:integer(L,H,N,Trial,Delete) end,
    try wrap(D,[visit(0,D,X,Leaf,Test)]) after erase(R) end;
leaf([#{type := integer,constraints := #{min_value := L,max_value := H}}=A,
      #{type := integer,constraints := #{min_value := L,max_value := K}}=B],D,Test)
  when L == 0; H == K ->
    Probe = fun(Items,Eligible) -> Test(wrap(D,Items),Eligible) end,
    Visit = fun(Start,Pass) -> visit(0,D,Start,Pass,Test) end,
    wrap(D,hegel_clone_pair:reduce(A,B,Probe,Visit));
leaf(Nodes,D,_) -> wrap(D,lists:map(fun hegel_tape:value/1,Nodes)).

wrap(0,Xs) -> Xs;
wrap(D,Xs) -> wrap(D-1,[{clone,Xs}]).

%% An interrupted deletion is observable every time. One whole deletion
%% and eight chunk widths are tried at each non-root level.
remove(0,_) -> ok;
remove(Level,Test) ->
    [Test(wrap(Level,[]),false) || _ <- lists:seq(1,9)], ok.

visit(D,D,X,Leaf,_) -> Leaf(X);
visit(Level,D,X,Leaf,Test) ->
    Remove = fun() -> remove(Level,Test), Test(wrap(Level+1,[]),false) end,
    Remove(),
    Descend = fun(N) -> visit(Level+1,D,N,Leaf,Test) end,
    case Descend(X) of
        X -> X;
        Y ->
            %% The descending pass repeats until stable and then runs
            %% first in the next round, ahead of the two idle deletions.
            Best = stable(Y,Descend),
            Final = stable(Best,Descend),
            Remove(),
            Final
    end.

stable(X,F) ->
    case F(X) of X -> X; Y -> stable(Y,F) end.

%% The tape always lists siblings in creation order. Replay the actual
%% callback so interruptions can expose either sibling's first draw.
siblings(#{value := A,constraints := Left},#{value := B,constraints := Right},Test) ->
    R = make_ref(),
    Initial = {A,B},
    put(R,#{Initial => true}),
    Descend = fun(Pair) ->
        Next = sibling(R,1,Left,Pair,Test),
        sibling(R,2,Right,Next,Test)
    end,
    try
        structural(R,Initial,Left,Right,true,Test),
        Best = stable(Initial,Descend),
        case Best /= Initial of
            true -> Best = Descend(Best), structural(R,Best,Left,Right,false,Test);
            false -> ok
        end,
        records(Best)
    after erase(R) end.

records({A,B}) -> [record(A),record(B)].
record(empty) -> {clone,[]};
record(X) -> {clone,[X]}.

sibling(R,I,#{min_value := L,max_value := H},Pair,Test) ->
    Probe = fun(Y,Eligible) ->
        Key = setelement(I,Pair,Y),
        case get(R) of
            #{Key := Failed} -> Failed;
            Cache ->
                Failed = Test(records(Key),Eligible),
                put(R,Cache#{Key => Failed}),
                Failed
        end
    end,
    Delete = fun() ->
        Tape = records(setelement(I,Pair,empty)),
        [Test(Tape,false) || _ <- lists:seq(1,9)]
    end,
    X = hegel_shrink:integer(L,H,element(I,Pair),Probe,Delete),
    setelement(I,Pair,X).

center(#{min_value := L,max_value := H}) -> max(L,min(H,0)).

structural(R,{A,B},#{min_value := L,max_value := H}=Left,Right,First,Test) ->
    %% An invalid donor is indexed relative to the receiving bounds on
    %% the first deletion pass. Cached prefixes suppress both attempts.
    Donor = case First andalso (B < L orelse B > H) of
        true ->
            Origin = center(Left),
            case B /= center(Right) andalso L /= H of
                true when Origin == H -> Origin-1;
                true -> Origin+1;
                false -> Origin
            end;
        false -> B
    end,
    case lists:keymember(Donor,1,maps:keys(get(R))) of
        false -> Test([record(B)],false), Test([record(B)],false);
        true -> ok
    end,
    A == B andalso Test(records({empty,empty}),false),
    [Test(records(Pair),false) || Pair <- [{empty,empty},{empty,B},{A,empty}]].
