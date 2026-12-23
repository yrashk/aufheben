unit ShortDeflate;
{$mode objfpc}{$H+}
{ Single zlib block for a V1 choice body. Follows miniz_oxide 0.8.9 and
  Aufheben's Python short_deflate encoder. See LICENSE.miniz. }
interface

function Envelope(const Body: RawByteString): RawByteString;

implementation

const
  MaxBody = 8192;
  LengthBase: array[0..28] of Integer =
    (3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258);
  DistanceBase: array[0..25] of Integer =
    (1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145);
  Order: array[0..18] of Integer =
    (16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15);

type
  TBook = record
    Count: Integer;
    Frequency, Width, Code: array[0..287] of Integer;
  end;
  TToken = record
    Symbol, Size, Slot, Distance: Integer;
  end;

function Slot(const Bases: array of Integer; Value: Integer): Integer;
begin
  Result := High(Bases);
  while Bases[Result] > Value do Dec(Result);
end;

procedure AssignCodes(var Book: TBook);
var W, I, Code: Integer;
begin
  Code := 0;
  for W := 1 to 15 do begin
    Code := Code shl 1;
    for I := 0 to Book.Count-1 do
      if Book.Width[I] = W then begin
        Book.Code[I] := Code;
        Inc(Code);
      end;
  end;
end;

{ Count occupied slots at maximum depth after capping overlong codes.
  Each split preserves capacity and lets us remove one deepest leaf. }
procedure LimitWidths(var Book: TBook; Limit: Integer);
var
  Counts: array[1..15] of Integer;
  Remaining: array[0..287] of Integer;
  Occupied, I, W, Best: Integer;
begin
  FillChar(Counts,SizeOf(Counts),0);
  for I := 0 to Book.Count-1 do begin
    Remaining[I] := Book.Frequency[I];
    W := Book.Width[I];
    if W > Limit then W := Limit;
    if W > 0 then Inc(Counts[W]);
  end;
  Occupied := 0;
  for W := 1 to Limit do Occupied := 2*Occupied + Counts[W];
  while Occupied > (1 shl Limit) do begin
    Dec(Counts[Limit]);
    W := Limit-1;
    while Counts[W] = 0 do Dec(W);
    Dec(Counts[W]);
    Inc(Counts[W+1],2);
    Dec(Occupied);
  end;
  { Assign shorter codes to heavier symbols, larger index first on ties. }
  for W := 1 to Limit do
    while Counts[W] > 0 do begin
      Best := 0;
      for I := 1 to Book.Count-1 do
        if Remaining[I] >= Remaining[Best] then Best := I;
      Book.Width[Best] := W;
      Remaining[Best] := 0;
      Dec(Counts[W]);
    end;
end;

procedure Build(var Book: TBook; Minimum, Limit: Integer);
var
  Weight, Parent: array[0..575] of Integer;
  I, J, A, B, Next: Integer;
  Overlong: Boolean;
begin
  Overlong := False;
  FillChar(Weight, SizeOf(Weight), 0);
  FillChar(Parent, SizeOf(Parent), 0);
  Book.Count := Minimum;
  for I := 0 to High(Book.Frequency) do begin
    Weight[I] := Book.Frequency[I];
    if (Weight[I] > 0) and (I >= Book.Count) then Book.Count := I+1;
  end;
  Next := Book.Count;
  { Stable symbol order breaks ties. New parents follow all leaves. }
  repeat
    A := -1;
    B := -1;
    for I := 0 to Next-1 do
      if Weight[I] <> 0 then begin
        if (A < 0) or (Weight[I] < Weight[A]) then begin
          B := A;
          A := I;
        end else if (B < 0) or (Weight[I] < Weight[B]) then B := I;
      end;
    if B < 0 then Break;
    Weight[Next] := Weight[A]+Weight[B];
    Parent[A] := Next;
    Parent[B] := Next;
    Weight[A] := 0;
    Weight[B] := 0;
    Inc(Next);
  until False;
  for I := 0 to Book.Count-1 do
    if Book.Frequency[I] <> 0 then begin
      J := I;
      repeat
        Inc(Book.Width[I]);
        J := Parent[J];
      until Parent[J] = 0;
      if Book.Width[I] > Limit then Overlong := True;
    end;
  if Overlong then LimitWidths(Book,Limit);
  AssignCodes(Book);
end;

function Envelope(const Body: RawByteString): RawByteString;
var
  Head: array[0..32767] of Word;
  Prior: array[0..MaxBody-1] of Word;
  Items: array[0..MaxBody] of TToken;
  Lit, Dist: TBook;
  Buf: RawByteString;
  Bits, Used, I, J, N, D, NextN, NextD, Key, Count, Extra, S1, S2: Integer;

  procedure Emit(Value, Width: Integer);
  begin
    Bits := Bits or (Value shl Used);
    Inc(Used, Width);
    while Used >= 8 do begin
      Buf := Buf + Chr(Bits and 255);
      Bits := Bits shr 8;
      Dec(Used, 8);
    end;
  end;

  procedure Symbol(const Book: TBook; Index: Integer);
  var K: Integer;
  begin
    for K := Book.Width[Index]-1 downto 0 do Emit((Book.Code[Index] shr K) and 1, 1);
  end;

  procedure Match(Posn, Initial: Integer; out Best, Distance: Integer);
  var Limit, P, Probes, Group, K: Integer;
  begin
    Best := Initial;
    Distance := 0;
    Limit := Length(Body)-Posn;
    if Limit > 258 then Limit := 258;
    if Limit <= Best then Exit;
    if Best < 32 then Probes := 43 else Probes := 11;
    P := Posn;
    { Zero-based match offsets, one-based Pascal strings. A match on
      the two suffix bytes ends a group even when it fails to improve. }
    while Probes > 0 do begin
      Dec(Probes);
      for Group := 1 to 3 do begin
        P := Prior[P];
        if P = 0 then Exit;
        if (Body[P+Best] <> Body[Posn+Best]) or
           (Body[P+Best+1] <> Body[Posn+Best+1]) then Continue;
        K := 0;
        while (K < Limit) and (Body[P+K+1] = Body[Posn+K+1]) do Inc(K);
        if K > Best then begin
          Best := K;
          Distance := Posn-P;
          if Best = Limit then Exit;
        end;
        Break;
      end;
    end;
  end;

  procedure Add(V, Size, Offset: Integer);
  begin
    Items[Count].Symbol := V;
    Items[Count].Size := Size;
    Items[Count].Distance := Offset;
    Inc(Lit.Frequency[V]);
    if Offset > 0 then begin
      Items[Count].Slot := Slot(DistanceBase, Offset);
      Inc(Dist.Frequency[Items[Count].Slot]);
    end;
    Inc(Count);
  end;

  procedure DynamicHeader;
  const MaxWidths = 286 + Length(DistanceBase);
  var
    Tree: TBook;
    Widths: array[0..MaxWidths-1] of Integer;
    Runs: array[0..MaxWidths-1] of TToken;
    At, Stop, W, Left, K, Total, RunCount, Last: Integer;
    procedure Push(V, Value, Width: Integer);
    begin
      Inc(Tree.Frequency[V]);
      Runs[RunCount].Symbol := V;
      Runs[RunCount].Size := Value;
      Runs[RunCount].Slot := Width;
      Inc(RunCount);
    end;
  begin
    Build(Lit,257,15);
    Build(Dist,1,15);
    FillChar(Tree,SizeOf(Tree),0);
    Total := Lit.Count+Dist.Count;
    for K := 0 to Lit.Count-1 do Widths[K] := Lit.Width[K];
    for K := 0 to Dist.Count-1 do Widths[Lit.Count+K] := Dist.Width[K];
    At := 0;
    RunCount := 0;
    while At < Total do begin
      W := Widths[At];
      Stop := At+1;
      while (Stop < Total) and (Widths[Stop] = W) do Inc(Stop);
      Left := Stop-At;
      if W > 0 then begin
        Push(W,0,0);
        Dec(Left);
      end;
      while Left >= 3 do begin
        K := Left;
        if W > 0 then begin
          if K > 6 then K := 6;
          Push(16,K-3,2);
        end else if K <= 10 then Push(17,K-3,3)
        else begin
          if K > 138 then K := 138;
          Push(18,K-11,7);
        end;
        Dec(Left,K);
      end;
      for K := 1 to Left do Push(W,0,0);
      At := Stop;
    end;
    Build(Tree,19,7);
    Last := 18;
    while (Last > 3) and (Tree.Width[Order[Last]] = 0) do Dec(Last);
    Emit(5,3);
    Emit(Lit.Count-257,5);
    Emit(Dist.Count-1,5);
    Emit(Last-3,4);
    for K := 0 to Last do Emit(Tree.Width[Order[K]],3);
    for K := 0 to RunCount-1 do begin
      Symbol(Tree,Runs[K].Symbol);
      Emit(Runs[K].Size,Runs[K].Slot);
    end;
  end;

begin
  Result := #0 + Body;
  if (Length(Body) < 9) or (Length(Body) > MaxBody) then Exit;
  FillChar(Lit,SizeOf(Lit),0);
  FillChar(Dist,SizeOf(Dist),0);
  FillChar(Head,SizeOf(Head),0);
  Prior[0] := 0;
  for I := 1 to Length(Body)-3 do begin
    Key := ((Ord(Body[I+1]) shl 10) xor (Ord(Body[I+2]) shl 5) xor Ord(Body[I+3])) and 32767;
    Prior[I] := Head[Key];
    Head[Key] := I;
  end;
  Count := 0;
  I := 0;
  while I < Length(Body) do begin
    Match(I,2,N,D);
    while (D > 0) and (N < 128) do begin
      Match(I+1,N,NextN,NextD);
      if NextD = 0 then Break;
      Add(Ord(Body[I+1]),0,0);
      Inc(I);
      N := NextN;
      D := NextD;
    end;
    if D = 0 then begin
      Add(Ord(Body[I+1]),0,0);
      Inc(I);
    end else begin
      Add(257+Slot(LengthBase,N),N,D);
      Inc(I,N);
    end;
  end;
  Add(256,0,0);
  Bits := 0;
  Used := 0;
  Buf := #1#$78#$9C;
  if Length(Body) < 48 then begin
    Emit(3,3);
    Lit.Count := 288;
    Dist.Count := 32;
    for I := 0 to 287 do
      case I of
        0..143,280..287: Lit.Width[I] := 8;
        144..255: Lit.Width[I] := 9;
        256..279: Lit.Width[I] := 7;
      end;
    for I := 0 to 31 do Dist.Width[I] := 5;
    AssignCodes(Lit);
    AssignCodes(Dist);
  end else DynamicHeader;
  for I := 0 to Count-1 do begin
    Symbol(Lit,Items[I].Symbol);
    if Items[I].Distance = 0 then Continue;
    J := Items[I].Symbol-257;
    if (J < 8) or (J = 28) then Extra := 0 else Extra := J div 4-1;
    Emit(Items[I].Size-LengthBase[J],Extra);
    J := Items[I].Slot;
    Symbol(Dist,J);
    if J < 4 then Extra := 0 else Extra := J div 2-1;
    Emit(Items[I].Distance-DistanceBase[J],Extra);
  end;
  if Used > 0 then Emit(0,8-Used);
  if Length(Buf)+4 >= Length(Result) then Exit;
  S1 := 1;
  S2 := 0;
  for I := 1 to Length(Body) do begin
    S1 := (S1+Ord(Body[I])) mod 65521;
    S2 := (S2+S1) mod 65521;
  end;
  Result := Buf+Chr(S2 shr 8)+Chr(S2 and 255)+Chr(S1 shr 8)+Chr(S1 and 255);
end;
end.
