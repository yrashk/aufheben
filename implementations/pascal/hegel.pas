unit Hegel;

{$mode objfpc}{$H+}{$modeswitch advancedrecords}
{ Generator words intentionally wrap modulo 2^64. }
{$Q-}{$R-}

interface

type
  TWords = array[0..3] of QWord;
  TCase = record
  private
    State: TWords;
    Simplest: Boolean;
    Weights: array[0..3] of Double;
    function UnitDraw: Double;
    function Gamma(A: Double): Double;
    function Uniform(N: QWord): QWord;
    function Sample(Lo, Hi: QWord; Signed: Boolean): QWord;
  public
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

  TProperty = function(var TC: TCase): Boolean;
  function Check(Seed: QWord; Budget: LongWord; Prop: TProperty): Boolean;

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

function TCase.DrawBoolean(P: Double): Boolean;
const
  Scale: Double = 18446744073709551616.0;
var
  Cut: QWord;
begin
  if not ((P >= 0.0) and (P <= 1.0)) then raise ERangeError.Create('probability');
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

{ Split a 64 by 64 product into two limbs without compiler-specific intrinsics. }
function Multiply(A,B: QWord; out L: QWord): QWord;
var
  A0,A1,B0,B1,P,M: QWord;
begin
  A0 := LongWord(A);
  B0 := LongWord(B);
  A1 := A shr 32;
  B1 := B shr 32;
  P := A0 * B0;
  M := A1 * B0 + (P shr 32);
  Result := A1 * B1 + (M shr 32);
  M := A0 * B1 + LongWord(M);
  Result := Result + (M shr 32);
  L := (M shl 32) or LongWord(P);
end;

function TCase.Uniform(N: QWord): QWord;
  function Product(out L, M: QWord): QWord;
  var
    Carry: QWord;
  begin
    Carry := Multiply(NextWord(State), N, L);
    Result := Multiply(NextWord(State), N, M);
    M := M + Carry;
    if M < Carry then Inc(Result);
  end;
var
  L,M,Saved: QWord;
begin
  Result := Product(L,M);
  Saved := L;
  if (M = High(QWord)) and (L > QWord(0)-N) then
    if Product(L,M) > not Saved then Inc(Result);
end;

const
  SignBit = QWord(1) shl 63;
type
  TPool = record
    Count: Integer;
    Values: array[0..599] of QWord;
    procedure Insert(Value: QWord);
  end;
var
  Special, Diffuse: array[Boolean] of TPool;
  Alpha, Beta, Edge, RightTail: Double;

procedure TPool.Insert(Value: QWord);
var
  I: Integer;
begin
  I := 0;
  while (I < Count) and (Values[I] < Value) do Inc(I);
  if (I < Count) and (Values[I] = Value) then Exit;
  if Count >= Length(Values) then raise ERangeError.Create('landmark pool');
  if I < Count then Move(Values[I], Values[I+1], (Count-I)*SizeOf(QWord));
  Values[I] := Value;
  Inc(Count);
end;

procedure BuildPools;
  procedure AddMark(Value: Int64);
  begin
    Special[True].Insert(QWord(Value) xor SignBit);
    if Value >= 0 then Special[False].Insert(Value);
  end;
  procedure Spread(Value: QWord);
  var
    V: QWord;
  begin
    for V := Value-1 to Value+1 do begin
      Diffuse[False].Insert(V);
      if V < SignBit then Diffuse[True].Insert(V xor SignBit);
      if V <= SignBit then Diffuse[True].Insert((QWord(0)-V) xor SignBit);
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
    if I >= 16 then Spread(QWord(X));
  end;
  Spread(510510);
  Spread(6469693230);
  Spread(304250263527210);
  Fact := 1;
  PowerTen := 1;
  for I := 1 to 20 do begin
    Fact := Fact * I;
    if I >= 9 then Spread(Fact);
    PowerTen := PowerTen * 10;
    if I in [5..19] then Spread(PowerTen);
  end;
  Diffuse[False].Insert(High(QWord));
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

function TCase.Sample(Lo, Hi: QWord; Signed: Boolean): QWord;
var
  Mask, Width: QWord;
  Candidates: TPool;
  A,B,X,Cut: Double;
  procedure Collect(const Source: TPool);
  var
    I: Integer;
  begin
    for I := 0 to Source.Count-1 do begin
      if Source.Values[I] > Hi then Break;
      if Source.Values[I] >= Lo then Candidates.Insert(Source.Values[I]);
    end;
  end;
  function Pick: QWord;
  begin
    Result := Candidates.Values[PickIndex(State, Candidates.Count)] xor Mask;
  end;
  function RealValue(Key: QWord): Double;
  begin
    if Signed then Result := Int64(Key xor Mask) else Result := Key;
  end;
var
  Key: QWord;
begin
  { Ordered keys allow the same comparisons in both domains. }
  if Signed then Mask := SignBit else Mask := 0;
  Lo := Lo xor Mask;
  Hi := Hi xor Mask;
  if Hi < Lo then raise ERangeError.Create('empty interval');
  if Simplest or (Lo = Hi) then begin
    if Mask <= Lo then Exit(Lo xor Mask);
    if Mask >= Hi then Exit(Hi xor Mask);
    Exit(0);
  end;
  Width := Hi - Lo;
  X := UnitDraw;
  Candidates.Count := 0;
  if Width < 256 then begin
    Candidates.Insert(Lo);
    Candidates.Insert(Hi);
    Collect(Special[Signed]);
    Collect(Diffuse[Signed]);
    if X < Min(0.5, Double(0.01) * Candidates.Count) then Exit(Pick);
  end else begin
    Cut := Weights[0];
    if X < Cut then
      case PickIndex(State,4) of
        0: Exit(Lo xor Mask);
        1: Exit(Hi xor Mask);
        2: Exit((Lo+1) xor Mask);
        3: Exit((Hi-1) xor Mask);
      end;
    Cut := Cut + Weights[1];
    if X < Cut then begin
      Collect(Special[Signed]);
      if Candidates.Count > 0 then Exit(Pick);
    end;
    if X < Cut + Weights[2] then begin
      Collect(Diffuse[Signed]);
      if Candidates.Count > 0 then Exit(Pick);
    end;
  end;
  A := CDF(RealValue(Lo)-0.5);
  B := CDF(RealValue(Hi)+0.5);
  if B-A < 1.0E-13 then Exit((Lo+Uniform(Width+1)) xor Mask);
  X := Inverse(A + UnitDraw*(B-A));
  if X <= RealValue(Lo) then Exit(Lo xor Mask);
  if X >= RealValue(Hi) then Exit(Hi xor Mask);
  if X >= 9223372036854775808.0 then
    Key := QWord(Trunc(X-9223372036854775808.0)) + SignBit
  else if Abs(X) >= 4503599627370496.0 then
    { Binary64 is already integral at 2^52. Adding one half can round
      an odd integer onto an adjacent even integer. }
    Key := QWord(Trunc(X))
  else
    Key := QWord(Trunc(X + Sign(X)*0.5));
  Result := Key;
end;

function TCase.DrawInteger(Lo, Hi: Int64): Int64;
begin
  Result := Int64(Sample(QWord(Lo),QWord(Hi),True));
end;

function TCase.DrawUnsigned(Lo, Hi: QWord): QWord;
begin
  if Hi <= High(Int64) then Exit(QWord(DrawInteger(Lo,Hi)));
  Result := Sample(Lo,Hi,False);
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

initialization
  BuildPools;
  BuildDistribution;
end.
