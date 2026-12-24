unit Hegel;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}{$modeswitch nestedprocvars}
{ Generator words intentionally wrap modulo 2^64. }
{$Q-}{$R-}

interface
uses WideInts, IntegerTapes;

const MaxGeneratedCount = 65;

type
  TWords = array[0..3] of QWord;
  TCase = record
  private
    State: TWords;
    Simplest: Boolean;
    Weights: array[0..3] of Double;
    Mode: (cmGenerate, cmRecord, cmReplay);
    Tape: TCallbackTape;
    Cursor: Integer;
    ReplaceForced: Boolean;
    function Choose(IsBoolean: Boolean; Value, Lo, Hi: TWide): TWide;
    function SampleWide(Lo, Hi: TWide): TWide;
    function SampleBoolean(P: Double): Boolean;
    function UnitDraw: Double;
    function Gamma(A: Double): Double;
    function Uniform(N: TWide): TWide;
  public
    function DrawWide(Lo,Hi: TWide): TWide;
    function DrawBoolean(P: Double = 0.5): Boolean;
    function DrawInteger(Lo, Hi: Int64): Int64;
    function DrawUnsigned(Lo, Hi: QWord): QWord;
  end;

  TRunner = record
  private
    State: TWords;
    FirstSimple: Boolean;
  public
    procedure Init(Seed: QWord; Budget: LongWord);
    function NextCase: TCase;
    function IndexOf(Count: LongWord): LongWord;
    function CopyLeft: Boolean;
  end;

  TListRow = array of Int64;
  TListSeries = record
  private
    Root: TRunner;
    Required, Limit, Remaining, Used: Integer;
    Lower, Upper: Int64;
    Source: TListRow;
    Seen: array of TListRow;
    WasCopy: Boolean;
    Probability: Double;
  public
    procedure Init(Seed: QWord; Budget, Minimum, Maximum: Integer; Lo, Hi: Int64);
    function Next(Valid: Integer; Accepted: Boolean; out Copied: Boolean): TListRow;
    property ContinueProbability: Double read Probability;
  end;

  TReadings = array of Byte;
  TCountedRow = array[0..MaxGeneratedCount] of Byte;
  TCountedProbe = record
    Phase, Verdict: String;
    Draws: TReadings;
    Accepted: Boolean;
  end;
  TCountedHistory = array of TCountedProbe;
  TCountedSeries = record
  private
    Root: TRunner;
    Maximum, Budget, Calls, Valid, Remaining: Integer;
    Divisor: Int64;
    Sized, SumReadings: Boolean;
    Metric: Integer;
    Source: TCountedRow;
    Seen: array of TCountedRow;
    function Proposed(var Row: TCountedRow; out Used: Integer): Boolean;
  public
    procedure Init(Seed: QWord; CaseBudget, MaxCount: Integer; Share: Boolean; MultipleOf: Int64 = 1;
                   UseTotal: Boolean = False);
    property LastValue: Integer read Metric;
    function ConfirmTotal(Minimum, Through: Integer): TCountedHistory;
    procedure Next(out Values: TReadings; out Accepted: Boolean);
    function ReduceToEmpty(Through: Integer): TCountedHistory;
    function ReduceWindow(Minimum, Through: Integer): TCountedHistory;
  end;

  TProperty = function(var TC: TCase): Boolean;
  TReplayProperty = function(var TC: TCase): Boolean is nested;
  TFailure = record
    CaseNumber: LongWord;
    Blob: AnsiString;
  end;
  ECallbackReplay = class(ERecording);
  function Check(Seed: QWord; Budget: LongWord; Prop: TProperty): Boolean; overload;
  function Check(Seed: QWord; Budget: LongWord; Prop: TProperty;
                 out Failure: TFailure; Shrink: Boolean = True): Boolean; overload;
  { Return the callback verdict. An incompatible tape raises ECallbackReplay. }
  function Replay(const Blob: AnsiString; Prop: TProperty): Boolean;

  { Reproduce the callback with forced slots rewritten. Return the recording
    of the consumed prefix, including any newly forced tail. }
  function ReplayPrefix(const Blob: AnsiString; Prop: TReplayProperty;
                        out Consumed: AnsiString): Boolean;

implementation

uses SysUtils, Math;

function LogTwo(X: Double): Double; cdecl; external 'm' name 'log2';
{ SunPro reduction for the positive inverse-CDF tail. See LICENSE.expm1. }
function ExpMinusOne(V: Double): Double;
const
  Coefficients: array[0..5] of Double = (-2.0109921818362437e-7, 4.008217827329362e-6,
    -7.936507578674879e-5, 0.0015873015872548146, -0.03333333333333313, 1.0);
  Log2E: Double = 1.4426950408889634;
  HighLn2: Double = 0.6931471803691238;
  LowLn2: Double = 1.9082149292705877e-10;
var
  K: Integer;
  Hi,Lo,X,C,H,Poly,A,T,E,Scale: Double;
begin
  K := Round(V * Log2E);
  Hi := V - K * HighLn2;
  Lo := K * LowLn2;
  X := Hi - Lo;
  C := Hi - X - Lo;
  H := 0.5 * X * X;
  Poly := 0;
  for A in Coefficients do Poly := A + H * Poly;
  T := 3.0 - Poly * 0.5 * X;
  E := X * (H * ((Poly - T) / (6.0 - X * T)) - C) - C - H;
  Scale := Ldexp(1.0,K);
  if K > 56 then Exit((X-E+1.0)*Scale-1.0);
  if K < 20 then Exit((X-E+(1.0-1.0/Scale))*Scale);
  Result := (X-(E+1.0/Scale)+1.0)*Scale;
end;

function NaturalLog(X: Double): Double; cdecl; external 'm' name 'log';
function Cosine(X: Double): Double; cdecl; external 'm' name 'cos';
function PowDouble(X,Y: Double): Double; cdecl; external 'm' name 'pow';

function NextWord(var State: TWords): QWord;
var
  Saved: QWord;
begin
  Result := State[0] + RolQWord(State[0] + State[3], 23);
  Saved := State[1] shl 17;
  State[2] := State[2] xor State[0];
  State[3] := State[3] xor State[1];
  State[0] := State[0] xor State[3];
  State[1] := State[1] xor State[2];
  State[2] := State[2] xor Saved;
  State[3] := RolQWord(State[3],45);
end;

procedure TRunner.Init(Seed: QWord; Budget: LongWord);
var
  I: Integer;
  X: QWord;
begin
  if Budget = 0 then raise ERangeError.Create('empty budget');
  FirstSimple := Budget > 1;
  for I := 0 to 3 do begin
    Seed := Seed + QWord($9E3779B97F4A7C15);
    X := (Seed xor (Seed shr 30)) * QWord($BF58476D1CE4E5B9);
    X := (X xor (X shr 27)) * QWord($94D049BB133111EB);
    State[I] := X xor (X shr 31);
  end;
end;

function TCase.UnitDraw: Double;
begin
  Result := (NextWord(State) shr 11) / Double(9007199254740992.0);
end;

function TCase.Gamma(A: Double): Double;
var
  C,D,T,V,X,U: Double;
begin
  if A < 1.0 then begin
    X := Gamma(A + 1.0);
    Exit(X * PowDouble(UnitDraw, 1.0 / A));
  end;
  D := A - Double(1.0)/3.0;
  C := 1.0 / Sqrt(9.0 * D);
  repeat
    X := Sqrt(-2.0 * NaturalLog(1.0 - UnitDraw));
    X := X * Cosine(Double(2.0 * Pi) * UnitDraw);
    T := 1.0 + C*X;
    if T <= 0.0 then Continue;
    V := T*T*T;
    U := UnitDraw;
    if (U < 1.0 - Double(0.0331)*X*X*X*X) or
       (NaturalLog(U) < 0.5*X*X + D*(1.0-V+NaturalLog(V))) then
      Exit(D*V);
  until False;
end;

function TRunner.NextCase: TCase;
const
  Shapes: array[0..3] of Double = (0.08, 0.8, 0.12, 2.2);
var
  I: Integer;
  Total: Double;
begin
  Result := Default(TCase);
  Result.Simplest := FirstSimple;
  FirstSimple := False;
  if Result.Simplest then Exit;
  Total := 0;
  for I := 0 to 3 do Result.State[I] := NextWord(State);
  for I := 0 to 3 do begin
    Result.Weights[I] := Result.Gamma(Shapes[I]);
    Total := Total + Result.Weights[I];
  end;
  for I := 0 to 3 do Result.Weights[I] := Result.Weights[I] / Total;
  { A child initializes the float distribution even for integer programs. }
  for I := 1 to 17 do
    case I of
      10..14: Result.Gamma(0.125);
      17: Result.Gamma(4.0);
      else Result.Gamma(0.25);
    end;
end;

function TCase.Choose(IsBoolean: Boolean; Value, Lo, Hi: TWide): TWide;
begin
  if Mode = cmGenerate then Exit(Value);
  if ReplaceForced and IsBoolean and (Lo = Hi) then begin
    Value := Lo;
    if Cursor = Length(Tape) then SetLength(Tape,Cursor+1);
    Tape[Cursor].IsBoolean := True;
    Tape[Cursor].Value := Value;
  end else if Mode = cmReplay then begin
    if Cursor >= Length(Tape) then raise ECallbackReplay.Create('missing draw');
    if Tape[Cursor].IsBoolean <> IsBoolean then raise ECallbackReplay.Create('draw type changed');
    Value := Tape[Cursor].Value;
    if (Value < Lo) or (Hi < Value) then raise ECallbackReplay.Create('draw outside bounds');
  end else begin
    if Cursor = Length(Tape) then SetLength(Tape,2*Cursor+8);
    Tape[Cursor].IsBoolean := IsBoolean;
    Tape[Cursor].Value := Value;
  end;
  Tape[Cursor].Lower := Lo;
  Tape[Cursor].Upper := Hi;
  Inc(Cursor);
  Result := Value;
end;

function TCase.DrawBoolean(P: Double): Boolean;
var Value: Boolean;
begin
  if not ((P >= 0.0) and (P <= 1.0)) then raise ERangeError.Create('probability');
  Value := (Mode <> cmReplay) and SampleBoolean(P);
  Result := Choose(True,Wide(Ord(Value)),Wide(Ord(P=1.0)),Wide(Ord(P>0.0))).Lo <> 0;
end;

function TCase.SampleBoolean(P: Double): Boolean;
const
  Scale: Double = 18446744073709551616.0;
var
  Cut: QWord;
begin
  if P = 1.0 then Exit(True);
  if Simplest or (P = 0.0) then Exit(False);
  { Trunc returns a signed integer. Separate the high bit before scaling. }
  if P >= 0.5 then Cut := (QWord(1) shl 63) + QWord(Trunc((P-0.5)*Scale))
  else Cut := QWord(Trunc(P*Scale));
  Result := NextWord(State) < Cut;
end;

function PickIndex(var State: TWords; N: LongWord): LongWord;
var
  Product, L: QWord;
begin
  Product := (NextWord(State) shr 32) * N;
  L := LongWord(Product);
  Result := Product shr 32;
  if L > QWord(4294967296) - N then begin
    Product := (NextWord(State) shr 32) * N;
    Inc(Result, (L + (Product shr 32)) shr 32);
  end;
end;

function TRunner.IndexOf(Count: LongWord): LongWord;
begin
  Result := PickIndex(State, Count);
end;

function TRunner.CopyLeft: Boolean;
begin
  Result := NextWord(State) shr 63 <> 0;
end;

function TCase.Uniform(N: TWide): TWide;
  { Multiply the two random words by the interval size. Four 32-bit
    limbs per operand leave room for the carry inside each QWord. }
  function Product(out Remainder: TWide): TWide;
  var
    A,B: array[0..3] of LongWord;
    P: array[0..7] of LongWord;
    Word,Carry: QWord;
    I,J: Integer;
  begin
    for I := 0 to 1 do begin
      Word := NextWord(State);
      A[2*I] := LongWord(Word);
      A[2*I+1] := Word shr 32;
    end;
    B[0] := LongWord(N.Lo);
    B[1] := N.Lo shr 32;
    B[2] := LongWord(N.Hi);
    B[3] := N.Hi shr 32;
    FillChar(P,SizeOf(P),0);
    for I := 0 to 3 do begin
      Carry := 0;
      for J := 0 to 3 do begin
        Carry := Carry+QWord(A[I])*B[J]+P[I+J];
        P[I+J] := LongWord(Carry);
        Carry := Carry shr 32;
      end;
      P[I+4] := Carry;
    end;
    Remainder.Lo := P[0] or (QWord(P[1]) shl 32);
    Remainder.Hi := P[2] or (QWord(P[3]) shl 32);
    Result.Lo := P[4] or (QWord(P[5]) shl 32);
    Result.Hi := P[6] or (QWord(P[7]) shl 32);
  end;
  function Carry(A,B: TWide): Boolean;
  begin
    Result := (A.Hi > not B.Hi) or ((A.Hi = not B.Hi) and (A.Lo > not B.Lo));
  end;
var
  L,Saved: TWide;
begin
  Result := Product(L);
  Saved := L;
  if Carry(L,N-Wide(1)) and Carry(Saved,Product(L)) then Result := Result+Wide(1);
end;

type
  TPool = record
    Count: Integer;
    Values: array[0..599] of TWide;
    procedure Insert(Value: TWide);
  end;
var
  Special, Diffuse: TPool;
  Alpha, Beta, Edge, RightTail: Double;

procedure TPool.Insert(Value: TWide);
var
  I: Integer;
begin
  I := 0;
  while (I < Count) and (Values[I] < Value) do Inc(I);
  if (I < Count) and (Values[I] = Value) then Exit;
  if Count >= Length(Values) then raise ERangeError.Create('landmark pool');
  if I < Count then Move(Values[I], Values[I+1], (Count-I)*SizeOf(TWide));
  Values[I] := Value;
  Inc(Count);
end;

procedure BuildPools;
  procedure AddMark(Value: Int64);
  begin
    Special.Insert(Wide(Value));
  end;
  procedure Spread(Value: TWide);
  var
    V: TWide;
    K: Integer;
  begin
    for K := -1 to 1 do begin
      V := Value+Wide(K);
      Diffuse.Insert(V);
      Diffuse.Insert(Wide(0)-V);
    end;
  end;
var
  I: Integer;
  X: Int64;
  Fact, PowerTen: QWord;
begin
  for I := -8 to 8 do AddMark(I);
  for I := 4 to 63 do begin
    X := Int64(1) shl I;
    if (I <= 13) or (I in [15,31,63]) then begin
      AddMark(-X);
      AddMark(X-1);
    end;
    if I <= 13 then begin
      AddMark(1-X);
      AddMark(X);
    end;
    if I >= 16 then Spread(UnsignedWide(QWord(X)));
  end;
  Spread(UnsignedWide(510510));
  Spread(UnsignedWide(6469693230));
  Spread(UnsignedWide(304250263527210));
  Fact := 1;
  PowerTen := 1;
  for I := 1 to 20 do begin
    Fact := Fact * I;
    if I >= 9 then Spread(UnsignedWide(Fact));
    PowerTen := PowerTen * 10;
    if I in [5..19] then Spread(UnsignedWide(PowerTen));
  end;
  Spread(TWide.Parse('18446744073709551616'));
  Spread(TWide.Parse('36893488147419103232'));
  Spread(TWide.Parse('32589158477190044730'));
end;

function Outer(X: Double): Double;
var
  Z: Double;
begin
  Z := LogTwo(1 + Abs(X)) / 13;
  Result := 0.5 + Sign(X)*0.5*(Z / Sqrt(2+Z*Z));
end;

procedure BuildDistribution;
var
  Density: Double;
begin
  RightTail := Outer(256);
  Density := Double(0.35355339059327423) * PowDouble(1+Sqr(LogTwo(257)/13)/2, -1.5)
             / (13 * 257 * NaturalLog(2));
  Alpha := 1 / (512*Density + (1 - (RightTail-Outer(-256))));
  Beta := Alpha * Density * 512;
  Edge := Alpha * Outer(-256);
end;

function CDF(X: Double): Double;
begin
  if X < -256 then Exit(Alpha*Outer(X));
  if X <= 256 then Exit(Edge + Beta*((X+256)/512));
  Result := Edge + Beta + Alpha*(Outer(X)-RightTail);
end;

function Inverse(X: Double): Double;
var
  P,Y: Double;
begin
  if (X > Edge) and (X < Edge+Beta) then Exit(-256 + 512*((X-Edge)/Beta));
  if X > Edge then P := RightTail+(X-Edge-Beta)/Alpha else P := X/Alpha;
  Y := 13*((2*P-1)/Sqrt(2*P*(1-P)));
  Result := Sign(Y) * ExpMinusOne(Abs(Y)*NaturalLog(2));
end;

function TCase.DrawWide(Lo, Hi: TWide): TWide;
var Value: TWide;
begin
  if Hi < Lo then begin
    if Mode = cmReplay then raise ECallbackReplay.Create('empty dependent interval');
    raise ERangeError.Create('empty interval');
  end;
  if Mode = cmReplay then Value := Wide(0) else Value := SampleWide(Lo,Hi);
  Result := Choose(False,Value,Lo,Hi);
end;

function TCase.SampleWide(Lo, Hi: TWide): TWide;
var
  Width: TWide;
  Candidates: TPool;
  A,B,X,Cut: Double;
  procedure Collect(const Source: TPool);
  var
    I: Integer;
  begin
    for I := 0 to Source.Count-1 do begin
      if Hi < Source.Values[I] then Break;
      if not (Source.Values[I] < Lo) then Candidates.Insert(Source.Values[I]);
    end;
  end;
  function Pick: TWide;
  begin
    Result := Candidates.Values[PickIndex(State, Candidates.Count)];
  end;
begin
  if Simplest or (Lo = Hi) then begin
    if Wide(0) < Lo then Exit(Lo);
    if Hi < Wide(0) then Exit(Hi);
    Exit(Wide(0));
  end;
  Width := Hi - Lo;
  X := UnitDraw;
  Candidates.Count := 0;
  if (Width.Hi=0) and (Width.Lo < 256) then begin
    Candidates.Insert(Lo);
    Candidates.Insert(Hi);
    Collect(Special);
    Collect(Diffuse);
    if X < Min(0.5, Double(0.01) * Candidates.Count) then Exit(Pick);
  end else begin
    Cut := Weights[0];
    if X < Cut then
      case PickIndex(State,4) of
        0: Exit(Lo);
        1: Exit(Hi);
        2: Exit(Lo+Wide(1));
        3: Exit(Hi-Wide(1));
      end;
    Cut := Cut + Weights[1];
    if X < Cut then begin
      Collect(Special);
      if Candidates.Count > 0 then Exit(Pick);
    end;
    if X < Cut + Weights[2] then begin
      Collect(Diffuse);
      if Candidates.Count > 0 then Exit(Pick);
    end;
  end;
  A := CDF(Lo.AsDouble-0.5);
  B := CDF(Hi.AsDouble+0.5);
  if B-A < 1.0E-13 then Exit(Lo+Uniform(Width+Wide(1)));
  X := Inverse(A + UnitDraw*(B-A));
  if X >= 1.7014118346046923173E38 then Exit(Hi);
  if X <= -1.7014118346046923173E38 then Exit(Lo);
  Result := Rounded(X);
  if Result < Lo then Result := Lo;
  if Hi < Result then Result := Hi;
end;

function TCase.DrawInteger(Lo, Hi: Int64): Int64;
begin
  Result := Int64(DrawWide(Wide(Lo),Wide(Hi)).Lo);
end;

function TCase.DrawUnsigned(Lo, Hi: QWord): QWord;
begin
  Result := DrawWide(UnsignedWide(Lo),UnsignedWide(Hi)).Lo;
end;

procedure TListSeries.Init(Seed: QWord; Budget, Minimum, Maximum: Integer; Lo, Hi: Int64);
var Extra: Double;
begin
  if (Minimum < 0) or (Minimum > Maximum) or (Maximum > 64)
     or (Lo > Hi) or (Budget < 1) or (Budget > 1000) then
    raise ERangeError.Create('list settings');
  Self := Default(TListSeries);
  Root.Init(Seed,Budget);
  Required := Minimum;
  Limit := Maximum;
  Lower := Lo;
  Upper := Hi;
  Extra := Min(Double(Max(Minimum,5)), (Maximum-Minimum)/2);
  Probability := 1.0 - 1.0/(2.0+Extra);
end;

function TListSeries.Next(Valid: Integer; Accepted: Boolean; out Copied: Boolean): TListRow;
var
  I, J, K, N: Integer;
  TC: TCase;
  Trial: TListRow;

  function Known: Boolean;
  var H: Integer;
  begin
    for H := 0 to Used-1 do
      if (Length(Seen[H]) = N) and CompareMem(@Seen[H][0],@Trial[0],N*SizeOf(Int64)) then
        Exit(True);
    Result := False;
  end;
begin
  { Only a fresh valid case starts a batch. Each proposal uses the same
    source, including after an accepted or rejected copy. }
  N := Length(Source);
  if Accepted and not WasCopy and (Valid >= 10) and (N >= 2) then Remaining := 5;
  Copied := False;
  while Remaining > 0 do begin
    Dec(Remaining);
    Root.IndexOf(2);
    I := Root.IndexOf(N);
    J := Root.IndexOf(N-1);
    if J >= I then Inc(J);
    if I > J then begin K := I; I := J; J := K; end;
    Trial := Copy(Source);
    if Root.CopyLeft then Trial[J] := Trial[I] else Trial[I] := Trial[J];
    if Known then Continue;
    Copied := True;
    Break;
  end;
  { A cache hit consumes the proposal words but no child stream. }
  TC := Root.NextCase;
  if not Copied then begin
    SetLength(Trial,Limit);
    N := 0;
    while N < Limit do begin
      if (N >= Required) and (TC.Simplest or
        ((NextWord(TC.State) and 255) < Trunc(256*(1-Probability)))) then Break;
      Trial[N] := TC.DrawInteger(Lower,Upper);
      Inc(N);
    end;
    SetLength(Trial,N);
    Source := Trial;
  end;
  WasCopy := Copied;
  if (N >= 2) and not Known then begin
    if Used = Length(Seen) then SetLength(Seen,2*Used+16);
    Seen[Used] := Trial;
    Inc(Used);
  end;
  Result := Copy(Trial);
end;

procedure TCountedSeries.Init(Seed: QWord; CaseBudget, MaxCount: Integer; Share: Boolean; MultipleOf: Int64; UseTotal: Boolean);
begin
  if (MaxCount < 0) or (MaxCount > MaxGeneratedCount) or (CaseBudget < 1) or (MultipleOf < 1) then
    raise ERangeError.Create('unsupported counted settings');
  Root.Init(Seed, CaseBudget);
  Maximum := MaxCount;
  Budget := CaseBudget;
  Divisor := MultipleOf;
  Sized := Share;
  SumReadings := UseTotal;
  Metric := 0;
  Calls := 0;
  Valid := 0;
  Remaining := 0;
  SetLength(Seen, Budget);
end;

function TCountedSeries.Proposed(var Row: TCountedRow; out Used: Integer): Boolean;
var
  N, I, J, K: Integer;
  Donor: Byte;
begin
  Used := 0;
  while Remaining > 0 do begin
    Dec(Remaining);
    N := Source[0];
    { The generator and primitive groups have the same integer slots. }
    Root.IndexOf(2);
    I := Root.IndexOf(N+1);
    J := Root.IndexOf(N);
    if J >= I then Inc(J);
    if I > J then begin K := I; I := J; J := K; end;
    if Sized and (N > 1) and (I = 0) then Continue;
    Row := Source;
    if Root.CopyLeft then Donor := Row[I] else Donor := Row[J];
    Row[I] := Donor;
    Row[J] := Donor;
    { An edited count cannot match a complete row until it is resized. }
    if Row[0] = N then begin
      K := 0;
      while (K < Calls) and not CompareMem(@Seen[K], @Row, N+1) do Inc(K);
      if K < Calls then Continue;
    end;
    Used := N;
    Exit(True);
  end;
  Result := False;
end;

procedure TCountedSeries.Next(out Values: TReadings; out Accepted: Boolean);
var
  TC: TCase;
  Row: TCountedRow;
  I, Used, N, Upper: Integer;
  Copied: Boolean;
begin
  if Valid >= Budget then raise ERangeError.Create('counted budget exhausted');
  Row := Default(TCountedRow);
  Copied := Proposed(Row, Used);
  TC := Root.NextCase;
  if not Copied then Row[0] := TC.DrawInteger(0, Maximum);
  N := Row[0];
  Upper := Maximum;
  if Sized and (N > 0) then Upper := Maximum div N;
  SetLength(Values, N);
  for I := 1 to N do begin
    if I > Used then Row[I] := TC.DrawInteger(0, Upper)
    else if Row[I] > Upper then Row[I] := Ord(Upper > 0);
    Values[I-1] := Row[I];
  end;
  if Calls = Length(Seen) then SetLength(Seen, 2 * Calls);
  Seen[Calls] := Row;
  Inc(Calls);
  Metric := N;
  if SumReadings then begin
    Metric := 0;
    for I := 1 to N do Inc(Metric, Row[I]);
  end;
  { Rejections spend no valid case and cannot seed a copy. }
  Accepted := Metric mod Divisor = 0;
  if not Accepted then Exit;
  Inc(Valid);
  if (not Copied) and (Valid >= 10) and (N > 0) then begin
    Source := Row;
    Remaining := 5;
  end;
end;

{ With shrinking disabled, confirm the original tape four times. }
function TCountedSeries.ConfirmTotal(Minimum, Through: Integer): TCountedHistory;
var
  I, J: Integer;
  Row: TCountedRow;
begin
  if not SumReadings or (Calls = 0) or (Metric < Minimum) or (Metric > Through)
    or (Metric mod Divisor <> 0) then raise ERangeError.Create('last total did not fail');
  Row := Seen[Calls-1];
  Result := nil;
  SetLength(Result,5);
  for I := 0 to High(Result) do begin
    Result[I].Phase := 'unreported';
    Result[I].Verdict := 'fail';
    SetLength(Result[I].Draws, Row[0]+1);
    for J := 0 to Row[0] do Result[I].Draws[J] := Row[J];
  end;
  Result[High(Result)].Phase := 'final';
end;

{ Minimize a failure whose count lies in the inclusive window 0..Through. }
function TCountedSeries.ReduceToEmpty(Through: Integer): TCountedHistory;
begin
  Result := ReduceWindow(0, Through);
end;

function TCountedSeries.ReduceWindow(Minimum, Through: Integer): TCountedHistory;
var
  Steps: TCountedHistory;
  Original: TCountedRow;
  N, I, Used, Retained: Integer;

  procedure Emit(const Row: array of Byte; const Phase: String; Accepted: Boolean);
  var K, Value: Integer;
  begin
    Value := Row[0];
    if SumReadings then begin
      Value := 0;
      for K := 1 to High(Row) do Inc(Value, Row[K]);
    end;
    if Used = Length(Steps) then SetLength(Steps, 2*Used);
    Steps[Used].Phase := Phase;
    Steps[Used].Accepted := Accepted;
    SetLength(Steps[Used].Draws, Length(Row));
    for K := 0 to High(Row) do Steps[Used].Draws[K] := Row[K];
    if Length(Row) <> Row[0]+1 then Steps[Used].Verdict := 'interrupted'
    else if Value mod Divisor <> 0 then Steps[Used].Verdict := 'reject'
    else if (Value >= Minimum) and (Value <= Through) then Steps[Used].Verdict := 'fail'
    else Steps[Used].Verdict := 'pass';
    Inc(Used);
  end;

  function Bound(Amount: Integer): Integer;
  begin
    if Sized then Result := Maximum div Amount else Result := Maximum;
  end;

  procedure Probe(const Prefix: array of Byte; Extra: Integer);
  var
    TC: TCase;
    Row: TReadings;
    K, Upper: Integer;
  begin
    if Extra > 0 then TC := Root.NextCase;
    Upper := Bound(Prefix[0]);
    SetLength(Row, Min(Prefix[0]+1, Length(Prefix)+Extra));
    for K := 0 to High(Prefix) do Row[K] := Prefix[K];
    for K := Length(Prefix) to High(Row) do Row[K] := TC.DrawInteger(0, Upper);
    Emit(Row, 'shrink', False);
  end;

  procedure Empty;
  var
    Candidate: TCountedRow;
    Frequencies: array[0..MaxGeneratedCount] of Integer;
    I, J, X, Pass, Retry: Integer;
  begin
    if (N > 0) and (N <= 10) then Emit([0], 'shrink', False)
    else if N > 10 then begin
      FillChar(Frequencies, SizeOf(Frequencies), 0);
      for I := 0 to N do begin
        Inc(Frequencies[Original[I]]);
        if (Original[I] = 0) or (Original[I] > 10) then Continue;
        Candidate := Original;
        Candidate[I] := 0;
        Emit(Slice(Candidate,N+1), 'shrink', False);
      end;
      { Remove duplicates in first-appearance order. Stop at a repeated
        count because replacing that value changes the whole shape. }
      Candidate := Original;
      for I := 0 to N do begin
        X := Original[I];
        if (X = 0) or (Frequencies[X] < 2) then Continue;
        if X = N then Break;
        Frequencies[X] := 0;
        for J := 1 to N do if Candidate[J] = X then Candidate[J] := 0;
        Emit(Slice(Candidate,N+1), 'shrink', True);
      end;
      Emit([0], 'shrink', True);
    end;
    for Pass := 1 to 1+Ord(N>10) do begin
      if Maximum > 0 then Probe([1],16);
      if Maximum > 1 then Probe([Maximum],16);
      for Retry := 1 to 6 do
        for I := 2 to Min(5, Maximum-1) do
          if I <> N then Emit([I], 'shrink', False);
    end;
    Emit([0], 'final', False);
  end;

  procedure Pair;
  const LowerAndBump: array[0..6] of Byte = (0,1,2,4,3,7,8);
  var
    A, B, J: Integer;
    Shorter: set of Byte;

    procedure TryShorter(X: Byte);
    begin
      if (X > Bound(2)) or (X in Shorter) then Exit;
      Include(Shorter,X);
      Probe([1,X],0);
    end;

  begin
    A := Original[1];
    B := Original[2];
    Shorter := [A];
    Probe([1,A],0);
    for J := 1 to 3 do begin
      Probe([1],16);
      Include(Shorter, Steps[Used-1].Draws[1]);
    end;
    if N > 2 then Emit([2,A,B],'shrink',True);
    if A <> 0 then Probe([2,0,B],0);
    if B <> 0 then Probe([2,A,0],0);
    if A = 2 then TryShorter(1);
    if (A <> 0) and (B <> 0) then Emit([2,0,0],'shrink',True);
    for J := Low(LowerAndBump) to High(LowerAndBump) do TryShorter(LowerAndBump[J]);
    TryShorter(Bound(2));
  end;

  { Only the deterministic candidates use this cache. Fresh extensions
    in the final sweep always have a larger count than these rows. }
  function Visited(const Row: array of Byte; Prefix: Boolean): Boolean;
  var J: Integer;
  begin
    for J := 0 to Used-1 do begin
      if Length(Steps[J].Draws) < Length(Row) then Continue;
      if not Prefix and (Length(Steps[J].Draws) <> Length(Row)) then Continue;
      if CompareMem(@Row[0], @Steps[J].Draws[0], Length(Row)) then Exit(True);
    end;
    Result := False;
  end;

  procedure Attempt(const Row: array of Byte; Accepted: Boolean);
  begin
    if not Visited(Row,False) then Emit(Row,'shrink',Accepted);
  end;

  procedure Zeros(K: Integer);
  var Row: TCountedRow;
  begin
    Row := Default(TCountedRow);
    Row[0] := K;
    Attempt(Slice(Row,K+1),False);
  end;

  procedure Many(Amount: Integer);
  var
    Best, Before, Row: TCountedRow;
    I, J, K, X, Upper, Bit, Copies: Integer;
    Sizes: array[1..9] of Integer;
    Offsets: array[1..6] of Integer;
    Smaller: array[1..3] of Integer;
    Tried: set of Byte;
  begin
    Upper := Bound(Amount);
    Row := Original;
    for K := 1 to Amount-1 do begin
      Row[0] := K;
      Probe(Slice(Row,K+1),0);
      for J := 1 to 3 do Probe([K],16);
    end;
    Best := Original;
    Best[0] := Amount;
    if N > Amount then Emit(Slice(Best,Amount+1),'shrink',True);
    for I := 1 to Amount do begin
      Row := Best;
      Row[I] := 0;
      Attempt(Slice(Row,Amount+1),False);
    end;

    { Reduce equal values in first-appearance order. When a reading
      matches the count, try lowering all its copies together. }
    Smaller[1] := Amount div 2;
    Smaller[2] := Amount-2;
    Smaller[3] := Amount-1;
    repeat
      Before := Best;
      Tried := [0];
      for I := 0 to Amount do begin
        X := Before[I];
        if X in Tried then Continue;
        Include(Tried,X);
        Copies := 0;
        for J := 1 to Amount do if Best[J]=X then Inc(Copies);
        if (X = Amount) and (Copies > 0) then
          for K in Smaller do begin
            Row := Best;
            for J := 0 to K do if Row[J]=X then Row[J] := K;
            Attempt(Slice(Row,K+1),False);
          end;
        if Copies >= 2 then begin
          for J := 1 to Amount do if Best[J]=X then Best[J] := 0;
          Attempt(Slice(Best,Amount+1),True);
        end;
      end;
    until CompareMem(@Best,@Before,Amount+1);
    for I := 1 to Amount do begin
      Best[I] := 0;
      Attempt(Slice(Best,Amount+1),True);
    end;

    { A completed row also covers its shorter prefixes. }
    Row := Default(TCountedRow);
    Row[0] := Amount-1;
    for I := Max(1,Amount-8) to Amount-1 do
      if not Visited(Slice(Row,I+1),True) then Attempt(Slice(Row,I+1),False);
    Bit := 1;
    while 2*Bit <= Amount do Bit := Bit*2;
    Sizes[1] := 1;
    Sizes[2] := Amount-Bit;
    Sizes[3] := Amount div 2;
    Sizes[4] := Amount div 3;
    Sizes[5] := Amount div 5;
    Sizes[6] := Amount div 7;
    Sizes[7] := Amount div 10;
    Sizes[8] := Amount-2;
    Sizes[9] := Amount-1;
    for K in Sizes do if K > 0 then Zeros(K);
    K := Amount div 2;
    while K < Amount do begin
      Zeros(K);
      K := Max(K+1,(Amount+K) div 2);
    end;

    { Transfer the removed count to a reading, then try nearby offsets. }
    for I := 1 to Min(8,Amount)-1 do begin
      K := Amount div 2;
      while K < Amount do begin
        if (I <= K) and (Amount-K <= Upper) then begin
          Row[0] := K;
          Row[I] := Amount-K;
          Attempt(Slice(Row,K+1),False);
          Row[I] := 0;
        end;
        K := Max(K+1,(Amount+K) div 2);
      end;
    end;
    Offsets[1] := 2;
    Offsets[2] := 4;
    Offsets[3] := 3;
    Offsets[4] := 7;
    Offsets[5] := 8;
    Offsets[6] := Upper;
    Row[0] := Amount-1;
    for I := 1 to Min(4,Amount)-1 do begin
      for X in Offsets do if X <= Upper then begin
        Row[I] := X;
        Attempt(Slice(Row,Amount),False);
      end;
      Row[I] := 0;
    end;
  end;

  procedure Sweep(Amount: Integer);
  var
    Pass, Retry, K, J, Upper, Delta, Base: Integer;
    Known: array[1..10] of set of Byte;
    Row: TReadings;
    Changed: Boolean;

    procedure Element(Index, X, Extra: Integer);
    begin
      if X in Known[Index] then Exit;
      Include(Known[Index],X);
      Row[0] := Amount;
      Row[Index] := X;
      if (Amount <= 2) or not Visited(Row,False) then Probe(Row, Extra);
      Row[Index] := Base;
    end;

  begin
    Upper := Bound(Amount);
    Base := Ord(SumReadings);
    Changed := False;
    SetLength(Row, Amount+1);
    for J := 1 to Amount do begin
      if Amount <= 2 then Known[J] := [Original[J]] else Known[J] := [];
      Row[J] := Base;
      if Original[J] <> Base then Changed := True;
    end;
    for Pass := 1 to 1+Ord(Changed) do begin
      if Maximum > Amount then begin
        Row[0] := Amount+1;
        Probe(Row,16);
      end;
      if Maximum > Amount+1 then begin
        Row[0] := Maximum;
        Probe(Row,16);
      end;
      { A complete endpoint probe also allocates a fresh child stream. }
      for J := 1 to Amount do begin
        Element(J,Min(Base+1,Upper),16);
        Element(J,Upper,16);
      end;
      for Retry := 1 to 6 do begin
        for Delta := 1 to 5 do begin
          K := Amount+Delta;
          if K <= Maximum then begin
            if (K <> Amount+1) and (K <> Maximum) and ((K <> N) or Changed) then begin
              Row[0] := K;
              Probe(Row,0);
            end;
            if Bound(K) <> Upper then
              for J := 1 to 5 do Probe([K],Amount);
          end;
          if (Amount >= 3) and (Delta < Amount) then Zeros(Amount-Delta);
        end;
        for J := 1 to Amount do
          for K := Base+1 to Min(Base+5,Upper) do Element(J,K,0);
      end;
    end;
    Row[0] := Amount;
    Emit(Row,'final',False);
  end;

begin
  if Calls = 0 then raise ERangeError.Create('no counted sample');
  if (Minimum < 0) or (Minimum > 10) or ((Minimum > 0) and (Maximum > 10)) then
    raise ERangeError.Create('unsupported counted minimum');
  Original := Seen[Calls-1];
  N := Original[0];
  if SumReadings and (Minimum > 0) and ((Minimum <> 1) or (Divisor <> 1) or (Original[1] = 0)) then
    raise ERangeError.Create('unit reduction requires a positive first reading');
  if (Metric < Minimum) or (Metric > Through) or (Metric mod Divisor <> 0) then
    raise ERangeError.Create('last sample did not fail');
  SetLength(Steps, 64);
  Used := 0;
  for I := 1 to 5 do Emit(Slice(Original,N+1), 'unreported', False);
  if Minimum = 0 then Empty
  else begin
    Emit([0],'shrink',False);
    Retained := ((Minimum + Divisor - 1) div Divisor) * Divisor;
    case Retained of
      1: begin
        if N > 1 then Emit([1,Original[1]],'shrink',True);
        if Original[1] <> 0 then Emit([1,0],'shrink',False);
        if SumReadings and (Original[1] > 1) then begin
          if Original[1] <> N then
            for I := 1 to 2 do Emit([Original[1]],'shrink',False);
          Emit([1,1],'shrink',True);
        end;
      end;
      2: Pair;
      else Many(Retained);
    end;
    Sweep(Retained);
  end;
  SetLength(Steps, Used);
  Result := Steps;
end;

function Check(Seed: QWord; Budget: LongWord; Prop: TProperty): Boolean;
var
  Runner: TRunner;
  TC: TCase;
  I: LongWord;
begin
  Runner.Init(Seed,Budget);
  for I := 1 to Budget do begin
    TC := Runner.NextCase;
    if not Prop(TC) then Exit(False);
  end;
  Result := True;
end;

{ Only an internal reduction may consume a shorter prefix. A public
  replay must use exactly the supplied tape, even when the test passes. }
function Evaluate(var Tape: TCallbackTape; Prop: TProperty; ChangedIndex: Integer): Boolean;
var TC: TCase;
begin
  TC := Default(TCase);
  TC.Mode := cmReplay;
  TC.Tape := Tape;
  Result := Prop(TC);
  if TC.Cursor <> Length(Tape) then begin
    if (ChangedIndex < 0) or (TC.Cursor <= ChangedIndex) then
      raise ECallbackReplay.Create('unused draws');
    if not Result then SetLength(Tape,TC.Cursor);
  end;
end;

function ReadCallback(const Blob: AnsiString): TCallbackTape;
begin
  try
    Result := DecodeCallback(Blob);
  except
    on E: Exception do raise ECallbackReplay.Create('invalid callback tape: ' + E.Message);
  end;
end;

function Replay(const Blob: AnsiString; Prop: TProperty): Boolean;
var Tape: TCallbackTape;
begin
  Tape := ReadCallback(Blob);
  Result := Evaluate(Tape,Prop,-1);
end;

function ReplayPrefix(const Blob: AnsiString; Prop: TReplayProperty;
                      out Consumed: AnsiString): Boolean;
var TC: TCase;
begin
  TC := Default(TCase);
  TC.Mode := cmReplay;
  TC.ReplaceForced := True;
  TC.Tape := ReadCallback(Blob);
  Result := Prop(TC);
  SetLength(TC.Tape,TC.Cursor);
  Consumed := EncodeCallback(TC.Tape);
end;

{ Retain a failing tape at every step. Bisect from the closest permitted
  value to zero toward the current witness. A changed dependent bound
  or branch may make a proposal unusable. Never generate missing choices. }
procedure Reduce(var Tape: TCallbackTape; Prop: TProperty);
var
  I: Integer;
  Target, Current, Distance, Half, Candidate: TWide;
  Retry: Boolean;
  function Accept(Value: TWide): Boolean;
  var Trial: TCallbackTape;
  begin
    Trial := Copy(Tape);
    Trial[I].Value := Value;
    try
      Result := not Evaluate(Trial,Prop,I);
    except
      on ECallbackReplay do Exit(False);
    end;
    if Result then begin
      Tape := Trial;
      { A smaller retained item can make a previously rejected count
        legal. Every adoption shortens the tape or moves toward zero. }
      if I > 0 then Retry := True;
    end;
  end;
  procedure ReduceAtIndex;
  begin
    Current := Tape[I].Value;
    Target := Wide(0);
    if Target < Tape[I].Lower then Target := Tape[I].Lower;
    if Tape[I].Upper < Target then Target := Tape[I].Upper;
    if (Current = Target) or Accept(Target) then Exit;
    repeat
      if Current < Target then Distance := Target-Current else Distance := Current-Target;
      if (Distance.Hi = 0) and (Distance.Lo <= 1) then Break;
      Half.Lo := (Distance.Lo shr 1) or (Distance.Hi shl 63);
      Half.Hi := Distance.Hi shr 1;
      if Current < Target then Candidate := Target-Half else Candidate := Target+Half;
      if Accept(Candidate) then Current := Candidate else Target := Candidate;
    until False;
  end;
begin
  repeat
    Retry := False;
    I := 0;
    while I < Length(Tape) do begin
      ReduceAtIndex;
      Inc(I);
    end;
  until not Retry;
end;

function Check(Seed: QWord; Budget: LongWord; Prop: TProperty;
               out Failure: TFailure; Shrink: Boolean): Boolean;
var
  Runner: TRunner;
  TC: TCase;
  I: LongWord;
begin
  Failure := Default(TFailure);
  Runner.Init(Seed,Budget);
  for I := 1 to Budget do begin
    TC := Runner.NextCase;
    TC.Mode := cmRecord;
    if not Prop(TC) then begin
      SetLength(TC.Tape,TC.Cursor);
      if Shrink then Reduce(TC.Tape,Prop);
      Failure.CaseNumber := I;
      Failure.Blob := EncodeCallback(TC.Tape);
      if Replay(Failure.Blob,Prop) then raise ECallbackReplay.Create('unstable failure');
      Exit(False);
    end;
  end;
  Result := True;
end;

initialization
  BuildPools;
  BuildDistribution;
end.
