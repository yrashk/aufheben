-module(hegel_clones).
-export([new/1,collect/1,close/1,reduce/2]).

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
