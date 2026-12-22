namespace Hegel.FSharp

open System
open System.Net

module internal Addresses =
    // libhegel special.rs networks in sampling order with host widths (LICENSE.hegel).
    let private v4 = [|
        0I, 24
        167772160I, 24
        1681915904I, 22
        2130706432I, 24
        2851995648I, 16
        2886729728I, 20
        3221225472I, 8
        3221225472I, 3
        3221225480I, 0
        3221225481I, 0
        3221225482I, 0
        3221225642I, 0
        3221225643I, 0
        3221225984I, 8
        3223307264I, 8
        3224682752I, 8
        3227017984I, 8
        3232235520I, 16
        3232706560I, 8
        3323068416I, 17
        3325256704I, 8
        3405803776I, 8
        4026531840I, 28
        4294967295I, 0
    |]
    let private v6 = [|
        1I, 0
        0I, 0
        281470681743360I, 32
        524413980667603649783483181312245760I, 32
        524413980668812575603097810486951936I, 80
        1329227995784915872903807060280344576I, 64
        42540488161975842760550356425300246528I, 105
        42540488161975842760550356425300246528I, 96
        42540488241204005274814694018844196865I, 0
        42540488241204005274814694018844196866I, 0
        42540488320432167789079031612388147200I, 80
        42540488399660330303343369205932097536I, 96
        42540488479219738492182115193345540096I, 80
        42540489429626442988779757922003451904I, 100
        42540490697277043217009159418706657280I, 100
        42540766411282592856903984951653826560I, 96
        42545680458834377588178886921629466624I, 112
        50676823637938837538472482859932188672I, 80
        334965454937798799971759379190646833152I, 121
        338288524927261089654018896841347694592I, 118
    |]

    let private special (tc:TestCase) (networks:(bigint*int)[]) =
        let basis,width = networks[int (tc.RawInteger(0I,bigint (networks.Length-1)))]
        basis + tc.RawInteger(0I,(1I <<< width)-1I)

    let private words (tc:TestCase) =
        let word () = tc.RawInteger(0I,bigint UInt64.MaxValue)
        (word() <<< 64) ||| word()

    let private bytes size (value:bigint) =
        let data = value.ToByteArray(isUnsigned=true,isBigEndian=true)
        Array.append (Array.zeroCreate (size-data.Length)) data

    let ipv4 (tc:TestCase) network =
        let address =
            match network with
            | Some (start,prefix) -> bytes 4 (tc.RawInteger(start,start+(1I <<< (32-prefix))-1I))
            | None when tc.RawInteger(0I,1I)=0I -> Array.init 4 (fun _ -> byte (tc.RawInteger(0I,255I)))
            | None -> bytes 4 (special tc v4)
        IPAddress(address).ToString()

    let ipv6 (tc:TestCase) =
        bytes 16 (if tc.RawInteger(0I,1I)=0I then words tc else special tc v6)

    // Compress the leftmost longest zero run. Keep mapped IPv4 tails in hex.
    let formatV6 (data:byte[]) =
        let groups = Array.init 8 (fun i -> int data[2*i]*256 + int data[2*i+1])
        let mutable start,length,run = 0,1,0
        for i in 0..7 do
            run <- if groups[i]=0 then run+1 else 0
            if run>length then
                start <- i+1-run
                length <- run
        let join (xs:int[]) = xs |> Array.map (fun x -> x.ToString("x")) |> String.concat ":"
        if length=1 then join groups
        else join groups[..start-1] + "::" + join groups[start+length..]

    let uuid tc version =
        let data = bytes 16 (words tc)
        match version with
        | Some v ->
            data[6] <- (data[6] &&& 15uy) ||| byte (v <<< 4)
            data[8] <- (data[8] &&& 63uy) ||| 128uy
        | None when Array.forall ((=) 0uy) data -> data[15] <- 1uy
        | None -> ()
        Guid(ReadOnlySpan<byte>(data),true)

type UuidGenerator internal (version:int option) =
    inherit Generator<Guid>("uuid",fun tc -> Addresses.uuid tc version)
    do if version |> Option.exists (fun v -> v<1 || v>5) then invalidArg "version" "Expected 1 through 5"
    member _.Version(v) = UuidGenerator(Some v)

type IpAddressGenerator internal (version:int option) =
    inherit Generator<string>("ip",fun tc ->
        if version=Some 4 || (version.IsNone && tc.RawInteger(0I,1I)=0I) then Addresses.ipv4 tc None
        else Addresses.ipv6 tc |> Addresses.formatV6)
    member _.V4() = IpAddressGenerator(Some 4)
    member _.V6() = IpAddressGenerator(Some 6)
