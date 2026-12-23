-module(hegel_sized).
-export([binary/2,text/3,characters/1]).

size(_,A,A) -> A;
size(R,A,B) ->
    P = 1 - 1 / (2 + min(max(A,5),(B-A)/2)),
    case hegel_stream:unit(R) of
        U when U == 0 -> B;
        U -> min(B,A+trunc(math:log(U)/math:log(P)))
    end.

generator(Kind,Constraints,[First|_]=Pool,Random,Valid) ->
    Sample = fun(simple) -> First;
                ({R,_}) ->
                   case hegel_stream:unit(R) < min(0.5,length(Pool)*0.01) of
                       true -> hegel_stream:pick(R,Pool);
                       false -> Random(R)
                   end
             end,
    fun(TC) -> hegel:choice(TC,{Kind,Constraints,Sample,Valid}) end.

binary(A,B) when is_integer(A), is_integer(B), 0 =< A, A =< B ->
    Pool = [binary:copy(<<0>>,A)] ++ [<<0>> || A == 0, B > 0] ++ [<<255>> || A =< 1, B >= 1],
    Random = fun(R) ->
        << <<(hegel_stream:word(R) bsr 32)>> || _ <- lists:seq(1,size(R,A,B)) >>
    end,
    generator(bytes,#{min_size => A,max_size => B},Pool,Random,
              fun(X) -> is_binary(X) andalso A =< byte_size(X) andalso byte_size(X) =< B end).

text(A,B,Alphabet) when is_integer(A), is_integer(B), 0 =< A, A =< B ->
    Ranges = case Alphabet of
        undefined -> [[0,16#d7ff],[16#e000,16#10ffff]];
        _ -> normalize([[C,C] || C <- unicode:characters_to_list(Alphabet)])
    end,
    strings(A,B,Ranges).

characters(Opts) ->
    Limit = case maps:get(codec,Opts,utf8) of
        ascii -> 127;
        latin1 -> 255;
        utf8 -> 16#10ffff
    end,
    Lo = maps:get(min_codepoint,Opts,0),
    Upper = maps:get(max_codepoint,Opts,16#10ffff),
    is_integer(Lo) andalso is_integer(Upper) andalso Lo >= 0 andalso
        Lo =< Upper andalso Upper =< 16#10ffff orelse error(badarg),
    Hi = min(Limit,Upper),
    Add = unicode:characters_to_list(maps:get(include_characters,Opts,<<>>)),
    Remove = unicode:characters_to_list(maps:get(exclude_characters,Opts,<<>>)),
    lists:all(fun(C) -> C =< Limit andalso not lists:member(C,Remove) end,Add) orelse error(badarg),
    Ranges = [[Lo,min(Hi,16#d7ff)],[max(Lo,16#e000),Hi]],
    Split = lists:foldl(fun(C,Rs) ->
        lists:flatmap(fun([L,H]) when L =< C, C =< H -> [[L,C-1],[C+1,H]];
                         (R) -> [R] end,Rs)
    end,Ranges,Remove),
    strings(1,1,normalize(Split ++ [[C,C] || C <- Add])).

normalize(Ranges) ->
    lists:reverse(lists:foldl(fun([L,H],Acc) when L > H -> Acc;
                                 ([L,H],[[A,B]|Rest]) when L =< B+1 -> [[A,max(H,B)]|Rest];
                                 (R,Acc) -> [R|Acc]
                              end,[],lists:sort(Ranges))).

nth([[L,H]|_],I) when I =< H-L -> L+I;
nth([[L,H]|Rest],I) -> nth(Rest,I-(H-L+1)).

%% The first band starts at '0', then the lower codepoints appear in reverse.
order(Ranges) ->
    Count = fun(Pivot) -> lists:sum([max(0,min(H+1,Pivot)-L) || [L,H] <- Ranges]) end,
    N = Count(16#110000),
    Start = Count($0), Stop = min(N, Count($Z)+1),
    {N,fun(I) when I < Stop-Start -> nth(Ranges,I+Start);
          (I) when I < Stop -> nth(Ranges,Stop-1-I);
          (I) -> nth(Ranges,I)
       end}.

index(R,N) when N =< 256 -> hegel_stream:index(R,N);
index(R,N) ->
    case hegel_stream:unit(R) < 0.2 of
        true -> 256+hegel_stream:index(R,N-256);
        false -> hegel_stream:index(R,256)
    end.

strings(0,_,[]) -> fun(_) -> <<>> end;
strings(_,_,[]) -> error(badarg);
strings(A,B,Ranges) ->
    {N,At} = order(Ranges),
    Allowed = fun(Xs) ->
        is_list(Xs) andalso A =< length(Xs) andalso length(Xs) =< B andalso
            lists:all(fun(C) -> lists:any(fun([L,H]) -> L =< C andalso C =< H end,Ranges) end,Xs)
    end,
    First = <<(At(0))/utf8>>,
    Pool = [binary:copy(First,A)] ++ [<<>> || A == 0, B > 0] ++
           [binary:copy(First,K) || K <- [1,2], A =< K, K =< B] ++
           [unicode:characters_to_binary(Xs) || Xs <- constants(), Allowed(Xs)],
    Random = fun(R) ->
        K = 1 + hegel_stream:index(R,min(10,N)),
        Subset = [At(index(R,N)) || _ <- lists:seq(1,K)],
        << <<(hegel_stream:pick(R,Subset))/utf8>> || _ <- lists:seq(1,size(R,A,B)) >>
    end,
    generator(string,#{min_size => A,max_size => B,intervals => Ranges},Pool,Random,
              fun(V) -> is_binary(V) andalso Allowed(unicode:characters_to_list(V)) end).

%% Hegel GLOBAL_CONSTANTS_STRINGS, see LICENSE.hegel.
constants() -> [
    "undefined",
    "null",
    "NULL",
    "nil",
    "NIL",
    "true",
    "false",
    "True",
    "False",
    "TRUE",
    "FALSE",
    "None",
    "none",
    "if",
    "then",
    "else",
    "__dict__",
    "__proto__",
    "0",
    "1e100",
    "0..0",
    "0/0",
    "1/0",
    "+0.0",
    "Infinity",
    "-Infinity",
    "Inf",
    "INF",
    "NaN",
    "999999999999999999999999999999",
    ",./;'[]\x{5c}-=<>?:\x{22}{}|_+!@#$%^&*()`~",
    "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
    "Ⱥ",
    "Ⱦ",
    "æœÆŒﬀʤʨß",
    "(╯°□°）╯︵ ┻━┻)",
    "😍",
    "🇺🇸",
    "🏻",
    "👍🏻",
    "الكل في المجمو عة",
    "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
    "กา",
    "ก ำกำ",
    "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
    "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
    "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
    "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
    "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
    "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
    "NUL",
    "COM1",
    "LPT1",
    "Scunthorpe",
    "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
    "मनीष منش",
    "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
    "lorem لا بسم الله ipsum 你好1234你好",
    "a\x{a}b\x{d}c\x{85}d\x{b}e\x{c}f\x{2028}g\x{2029}h\x{d}\x{a}i"
].
