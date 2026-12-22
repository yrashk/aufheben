namespace Hegel.FSharp

open System
open System.Text

module internal Strings =
    // GLOBAL_CONSTANTS_STRINGS in libhegel sampling order (LICENSE.hegel).
    let private constants = [|
        "undefined"
        "null"
        "NULL"
        "nil"
        "NIL"
        "true"
        "false"
        "True"
        "False"
        "TRUE"
        "FALSE"
        "None"
        "none"
        "if"
        "then"
        "else"
        "__dict__"
        "__proto__"
        "0"
        "1e100"
        "0..0"
        "0/0"
        "1/0"
        "+0.0"
        "Infinity"
        "-Infinity"
        "Inf"
        "INF"
        "NaN"
        "999999999999999999999999999999"
        ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~"
        "\u03a9\u2248\u00e7\u221a\u222b\u02dc\u00b5\u2264\u2265\u00f7\u00e5\u00df\u2202\u0192\u00a9\u02d9\u2206\u02da\u00ac\u2026\u00e6\u0153\u2211\u00b4\u00ae\u2020\u00a5\u00a8\u02c6\u00f8\u03c0\u201c\u2018\u00a1\u2122\u00a3\u00a2\u221e\u00a7\u00b6\u2022\u00aa\u00ba\u2013\u2260\u00b8\u02db\u00c7\u25ca\u0131\u02dc\u00c2\u00af\u02d8\u00bf\u00c5\u00cd\u00ce\u00cf\u02dd\u00d3\u00d4\u00d2\u00da\u00c6\u2603\u0152\u201e\u00b4\u2030\u02c7\u00c1\u00a8\u02c6\u00d8\u220f\u201d\u2019`\u2044\u20ac\u2039\u203a\ufb01\ufb02\u2021\u00b0\u00b7\u201a\u2014\u00b1"
        "\u023a"
        "\u023e"
        "\u00e6\u0153\u00c6\u0152\ufb00\u02a4\u02a8\u00df"
        "(\u256f\u00b0\u25a1\u00b0\uff09\u256f\ufe35 \u253b\u2501\u253b)"
        "\ud83d\ude0d"
        "\ud83c\uddfa\ud83c\uddf8"
        "\ud83c\udffb"
        "\ud83d\udc4d\ud83c\udffb"
        "\u0627\u0644\u0643\u0644 \u0641\u064a \u0627\u0644\u0645\u062c\u0645\u0648 \u0639\u0629"
        "\u169b\u1684\u1693\u1690\u168b\u1692\u1684 \u1691\u1684\u1682\u1691\u168f\u1685\u169c"
        "\u0e01\u0e32"
        "\u0e01 \u0e33\u0e01\u0e33"
        "\ud835\udc13\ud835\udc21\ud835\udc1e \ud835\udc2a\ud835\udc2e\ud835\udc22\ud835\udc1c\ud835\udc24 \ud835\udc1b\ud835\udc2b\ud835\udc28\ud835\udc30\ud835\udc27 \ud835\udc1f\ud835\udc28\ud835\udc31 \ud835\udc23\ud835\udc2e\ud835\udc26\ud835\udc29\ud835\udc2c \ud835\udc28\ud835\udc2f\ud835\udc1e\ud835\udc2b \ud835\udc2d\ud835\udc21\ud835\udc1e \ud835\udc25\ud835\udc1a\ud835\udc33\ud835\udc32 \ud835\udc1d\ud835\udc28\ud835\udc20"
        "\ud835\udd7f\ud835\udd8d\ud835\udd8a \ud835\udd96\ud835\udd9a\ud835\udd8e\ud835\udd88\ud835\udd90 \ud835\udd87\ud835\udd97\ud835\udd94\ud835\udd9c\ud835\udd93 \ud835\udd8b\ud835\udd94\ud835\udd9d \ud835\udd8f\ud835\udd9a\ud835\udd92\ud835\udd95\ud835\udd98 \ud835\udd94\ud835\udd9b\ud835\udd8a\ud835\udd97 \ud835\udd99\ud835\udd8d\ud835\udd8a \ud835\udd91\ud835\udd86\ud835\udd9f\ud835\udd9e \ud835\udd89\ud835\udd94\ud835\udd8c"
        "\ud835\udc7b\ud835\udc89\ud835\udc86 \ud835\udc92\ud835\udc96\ud835\udc8a\ud835\udc84\ud835\udc8c \ud835\udc83\ud835\udc93\ud835\udc90\ud835\udc98\ud835\udc8f \ud835\udc87\ud835\udc90\ud835\udc99 \ud835\udc8b\ud835\udc96\ud835\udc8e\ud835\udc91\ud835\udc94 \ud835\udc90\ud835\udc97\ud835\udc86\ud835\udc93 \ud835\udc95\ud835\udc89\ud835\udc86 \ud835\udc8d\ud835\udc82\ud835\udc9b\ud835\udc9a \ud835\udc85\ud835\udc90\ud835\udc88"
        "\ud835\udce3\ud835\udcf1\ud835\udcee \ud835\udcfa\ud835\udcfe\ud835\udcf2\ud835\udcec\ud835\udcf4 \ud835\udceb\ud835\udcfb\ud835\udcf8\ud835\udd00\ud835\udcf7 \ud835\udcef\ud835\udcf8\ud835\udd01 \ud835\udcf3\ud835\udcfe\ud835\udcf6\ud835\udcf9\ud835\udcfc \ud835\udcf8\ud835\udcff\ud835\udcee\ud835\udcfb \ud835\udcfd\ud835\udcf1\ud835\udcee \ud835\udcf5\ud835\udcea\ud835\udd03\ud835\udd02 \ud835\udced\ud835\udcf8\ud835\udcf0"
        "\ud835\udd4b\ud835\udd59\ud835\udd56 \ud835\udd62\ud835\udd66\ud835\udd5a\ud835\udd54\ud835\udd5c \ud835\udd53\ud835\udd63\ud835\udd60\ud835\udd68\ud835\udd5f \ud835\udd57\ud835\udd60\ud835\udd69 \ud835\udd5b\ud835\udd66\ud835\udd5e\ud835\udd61\ud835\udd64 \ud835\udd60\ud835\udd67\ud835\udd56\ud835\udd63 \ud835\udd65\ud835\udd59\ud835\udd56 \ud835\udd5d\ud835\udd52\ud835\udd6b\ud835\udd6a \ud835\udd55\ud835\udd60\ud835\udd58"
        "\u0287\u01dd\u026f\u0250 \u0287\u1d09s \u0279olop \u026fnsd\u1d09 \u026f\u01dd\u0279o\u02e5"
        "NUL"
        "COM1"
        "LPT1"
        "Scunthorpe"
        "\u1e70\u033a\u033a\u0315o\u035e \u0337i\u0332\u032c\u0347\u032a\u0359n\u031d\u0317\u0355v\u031f\u031c\u0318\u0326\u035fo\u0336\u0319\u0330\u0320k\u00e8\u035a\u032e\u033a\u032a\u0339\u0331\u0324 \u0316t\u031d\u0355\u0333\u0323\u033b\u032a\u035eh\u033c\u0353\u0332\u0326\u0333\u0318\u0332e\u0347\u0323\u0330\u0326\u032c\u034e \u0322\u033c\u033b\u0331\u0318h\u035a\u034e\u0359\u031c\u0323\u0332\u0345i\u0326\u0332\u0323\u0330\u0324v\u033b\u034de\u033a\u032d\u0333\u032a\u0330-m\u0322i\u0345n\u0316\u033a\u031e\u0332\u032f\u0330d\u0335\u033c\u031f\u0359\u0329\u033c\u0318\u0333 \u031e\u0325\u0331\u0333\u032dr\u031b\u0317\u0318e\u0359p\u0360r\u033c\u031e\u033b\u032d\u0317e\u033a\u0320\u0323\u035fs\u0318\u0347\u0333\u034d\u031d\u0349e\u0349\u0325\u032f\u031e\u0332\u035a\u032c\u035c\u01f9\u032c\u034e\u034e\u031f\u0316\u0347\u0324t\u034d\u032c\u0324\u0353\u033c\u032d\u0358\u0345i\u032a\u0331n\u0360g\u0334\u0349 \u034f\u0349\u0345c\u032c\u031fh\u0361a\u032b\u033b\u032f\u0358o\u032b\u031f\u0316\u034d\u0319\u031d\u0349s\u0317\u0326\u0332.\u0328\u0339\u0348\u0323"
        "\u092e\u0928\u0940\u0937 \u0645\u0646\u0634"
        "\u092a\u0928\u094d\u0939 \u092a\u0928\u094d\u0939 \u0924\u094d\u0930 \u0930\u094d\u091a \u0915\u0943\u0915\u0943 \u0921\u094d\u0921 \u0928\u094d\u0939\u0943\u0947 \u0625\u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647"
        "lorem \u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647 ipsum \u4f60\u597d1234\u4f60\u597d"
        "a\nb\rc\u0085d\u000be\ff\u2028g\u2029h\r\ni"
    |]

    type Options =
        { Low:int; High:int option; Alphabet:string option; Codec:string option; Range:(int*int) option; Include:string; Exclude:string }
    let defaults = {Low=0;High=None;Alphabet=None;Codec=None;Range=None;Include="";Exclude=""}

    let private sizes low high =
        let limit =
            match high with
            | Some n -> n
            | None -> if low<=100 then 100 else Checked.(+) low 100
        if low<0 || limit<low then invalidArg "size" "Invalid size interval"
        let draw (r:Stream) =
            if low=limit then low
            else
                let p = 1. - 1./(2. + min (float (max low 5)) (float (limit-low)/2.))
                int (min (float limit) (float low + floor (log(r.Unit())/log p)))
        limit,draw

    let binary low high =
        let limit,size = sizes low high
        let valid = function Bytes xs -> xs.Length>=low && xs.Length<=limit | _ -> false
        let pool = lazy [|
            yield Array.zeroCreate<byte> low
            if low=0 && limit>0 then yield [|0uy|]
            if low<=1 && limit>=1 then yield [|255uy|]
        |]
        let sample = function
            | None -> Bytes pool.Value[0]
            | Some (r:Stream) when r.Unit()<float pool.Value.Length*0.01 ->
                Bytes pool.Value[r.Index pool.Value.Length]
            | Some r -> Bytes (Array.init (size r) (fun _ -> byte (r.Word() >>> 32)))
        fun (tc:TestCase) ->
            match tc.Sized(BinarySize(low,limit),valid,sample) with
            | Bytes xs -> Array.copy xs
            | _ -> invalidOp "Byte array"

    let private ranges opts =
        match opts.Alphabet with
        | Some chars ->
            if opts.Range.IsSome || opts.Codec.IsSome || opts.Include<>"" || opts.Exclude<>"" then invalidArg "alphabet" "Incompatible character filters"
            let result = ResizeArray<int[]>()
            for cp in chars.EnumerateRunes() |> Seq.map _.Value |> Seq.distinct |> Seq.sort do
                let i = result.Count-1
                if i>=0 && result[i][1]+1=cp then result[i][1] <- cp
                else result.Add [|cp;cp|]
            result.ToArray()
        | None ->
            let limit =
                match opts.Codec with
                | None | Some "utf-8" -> 0x10ffff
                | Some "ascii" -> 127
                | Some "latin-1" -> 255
                | _ -> invalidArg "codec" "Unknown codec"
            let lo,upper = defaultArg opts.Range (0,limit)
            let hi = min limit upper
            let excluded = opts.Exclude.EnumerateRunes() |> Seq.map _.Value |> Set.ofSeq
            let pieces = ResizeArray<int[]>()
            let slice first last =
                let mutable start = first
                for cp in excluded do
                    if start<=cp && cp<=last then
                        if start<cp then pieces.Add [|start;cp-1|]
                        start <- cp+1
                if start<=last then pieces.Add [|start;last|]
            slice lo (min hi 0xd7ff)
            slice (max lo 0xe000) hi
            for rune in opts.Include.EnumerateRunes() do
                let cp = rune.Value
                if cp>limit || excluded.Contains cp then invalidArg "include" "Invalid included character"
                pieces.Add [|cp;cp|]
            let result = ResizeArray<int[]>()
            for pair in pieces |> Seq.sortBy Array.head do
                let i = result.Count-1
                if i>=0 && result[i][1]+1>=pair[0] then result[i][1] <- max (result[i][1]) pair[1]
                else result.Add pair
            result.ToArray()

    let text opts =
        let low = opts.Low
        let limit,size = sizes low opts.High
        let intervals = ranges opts
        let mutable count = 0
        let ends = intervals |> Array.map (fun pair ->
            count <- count + pair[1]-pair[0]+1
            count)
        if count=0 && low>0 then invalidArg "alphabet" "No valid scalars"
        let below cp = intervals |> Array.sumBy (fun pair -> Math.Clamp(cp-pair[0],0,pair[1]-pair[0]+1))
        let start,stop = below 48,min count (below 90+1)
        let at i =
            let j = if i<stop-start then i+start elif i<stop then stop-i-1 else i
            let found = Array.BinarySearch(ends,j+1)
            let k = if found<0 then ~~~found else found
            Char.ConvertFromUtf32(intervals[k][1]+1+j-ends[k])
        let validText (s:string) =
            let mutable length = 0
            let mutable allowed = true
            for rune in s.EnumerateRunes() do
                length <- length+1
                if not (intervals |> Array.exists (fun pair -> pair[0]<=rune.Value && rune.Value<=pair[1])) then
                    allowed <- false
            allowed && low<=length && length<=limit
        let valid = function Text s -> validText s | _ -> false
        let pool = lazy (
            let first = if count=0 then "" else at 0
            [| yield String.replicate low first
               if low=0 && limit>0 then yield ""
               if low<=1 && limit>=1 then yield first
               if low<=2 && limit>=2 then yield first+first
               yield! Array.filter validText constants |])
        let sample = function
            | None -> Text pool.Value[0]
            | Some _ when count=0 -> Text ""
            | Some (r:Stream) when r.Unit()<min 0.5 (float pool.Value.Length*0.01) ->
                Text pool.Value[r.Index pool.Value.Length]
            | Some r ->
                let subset = Array.init (1+r.Index(min count 10)) (fun _ ->
                    let i =
                        if count<=256 then r.Index count
                        elif r.Unit()<0.2 then 256+r.Index(count-256)
                        else r.Index 256
                    at i)
                let sb = StringBuilder()
                for _ in 1..size r do sb.Append(subset[r.Index subset.Length]) |> ignore
                Text (sb.ToString())
        fun (tc:TestCase) ->
            match tc.Sized(TextSize(low,limit,intervals),valid,sample) with
            | Text s -> s
            | _ -> invalidOp "Text"

type BinaryGenerator internal (low,high) =
    inherit Generator<byte[]>("binary",Strings.binary low high)
    member _.MinSize n = BinaryGenerator(n,high)
    member _.MaxSize n = BinaryGenerator(low,Some n)

type TextGenerator internal (opts:Strings.Options) =
    inherit Generator<string>("text",Strings.text opts)
    member _.MinSize n = TextGenerator({opts with Low=n})
    member _.MaxSize n = TextGenerator({opts with High=Some n})
    member _.Alphabet (chars:string) =
        ArgumentNullException.ThrowIfNull chars
        TextGenerator({opts with Alphabet=Some chars})
    member _.Codec codec = TextGenerator({opts with Codec=Some codec})
    member _.Codepoints(lo,hi) =
        if lo<0 || lo>hi || hi>0x10ffff then invalidArg "range" "Invalid codepoint range"
        TextGenerator({opts with Range=Some (lo,hi)})
    member _.IncludeCharacters chars = TextGenerator({opts with Include=chars})
    member _.ExcludeCharacters chars = TextGenerator({opts with Exclude=chars})
