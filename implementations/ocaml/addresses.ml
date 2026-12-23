(* Special network bases and host widths in libhegel 0.53.8 sampling
   order (special.rs, MIT, see LICENSE.hegel). A zero host width still
   consumes a choice with bounds [0,0]. *)
let v4 = [|
  0x00000000,24; 0x0a000000,24; 0x64400000,22; 0x7f000000,24;
  0xa9fe0000,16; 0xac100000,20; 0xc0000000,8; 0xc0000000,3;
  0xc0000008,0; 0xc0000009,0; 0xc000000a,0; 0xc00000aa,0;
  0xc00000ab,0; 0xc0000200,8; 0xc01fc400,8; 0xc034c100,8;
  0xc0586300,8; 0xc0a80000,16; 0xc0af3000,8; 0xc6120000,17;
  0xc6336400,8; 0xcb007100,8; 0xf0000000,28; 0xffffffff,0
|] |> Array.map (fun (base,width) -> Z.of_int base,width)

let v6 = [|
  "::1",0; "::",0; "::ffff:0:0",32; "64:ff9b::",32;
  "64:ff9b:1::",80; "100::",64; "2001::",105; "2001::",96;
  "2001:1::1",0; "2001:1::2",0; "2001:2::",80; "2001:3::",96;
  "2001:4:112::",80; "2001:10::",100; "2001:20::",100; "2001:db8::",96;
  "2002::",112; "2620:4f:8000::",80; "fc00::",121; "fe80::",118
|] |> Array.map (fun (base,width) ->
  let octets = Ipaddr.V6.to_octets (Ipaddr.V6.of_string_exn base) in
  String.fold_left (fun n c -> Z.add (Z.shift_left n 8) (Z.of_int (Char.code c))) Z.zero octets,
  width)

let mask bits = Z.pred (Z.shift_left Z.one bits)

let special draw networks =
  let index = draw Z.zero (Z.of_int (Array.length networks-1)) in
  let base,width = networks.(Z.to_int index) in
  Z.add base (draw Z.zero (mask width))

let words draw =
  let high = draw Z.zero (mask 64) in
  let low = draw Z.zero (mask 64) in
  Z.logor (Z.shift_left high 64) low

let octets size n =
  String.init size (fun i -> Char.chr (Z.to_int (Z.extract n (8*(size-i-1)) 8)))

let ipv4 draw =
  let bytes =
    if Z.equal (draw Z.zero Z.one) Z.zero then
      String.init 4 (fun _ -> Char.chr (Z.to_int (draw Z.zero (mask 8))))
    else octets 4 (special draw v4)
  in Ipaddr.V4 (Ipaddr.V4.of_octets_exn bytes)

let ipv4_network draw prefix =
  let open Ipaddr.V4 in
  let packed address = Z.of_int32_unsigned (to_int32 address) in
  let lo = packed (Prefix.network prefix) and hi = packed (Prefix.broadcast prefix) in
  Ipaddr.V4 (of_int32 (Z.to_int32_unsigned (draw lo hi)))

let ipv6 draw =
  let n = if Z.equal (draw Z.zero Z.one) Z.zero then words draw else special draw v6 in
  Ipaddr.V6 (Ipaddr.V6.of_octets_exn (octets 16 n))

let uuid version nil draw =
  let raw = if nil then Z.zero else words draw in
  let value = match version with
    | Some v ->
      let clear = Z.lognot (Z.logor (Z.shift_left (Z.of_int 15) 76) (Z.shift_left (Z.of_int 3) 62)) in
      let bits = Z.logor (Z.shift_left (Z.of_int v) 76) (Z.shift_left Z.one 63) in
      Z.logor (Z.logand raw clear) bits
    | None when not nil && Z.equal raw Z.zero -> Z.one
    | None -> raw
  in
  let hex = Z.format "%032x" value in
  String.concat "-" (List.map (fun (i,n) -> String.sub hex i n)
    [0,8;8,4;12,4;16,4;20,12])
