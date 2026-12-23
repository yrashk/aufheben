program Tests;
{$mode objfpc}
{$modeswitch nestedprocvars}
uses Hegel, Products;

procedure CheckCopies;
const
  Expected: array[10..16] of String = ('0001','0001','0001','0001','0011','1001','1011');
var
  Runner: TRunner;
  Calls: Integer;
  procedure RecordFlags(const T: TFlags);
  var
    K: Integer;
  begin
    Inc(Calls);
    Assert(not T[1] and T[3]);
    if Calls >= 10 then
      for K := 0 to High(T) do Assert(T[K] = (Expected[Calls][K+1] = '1'));
  end;
begin
  Calls := 0;
  Runner.Init(0,16);
  Generate(Runner,'[[?,?],[?,?]]',[0.5,0.0,0.5,1.0],16,@RecordFlags);
  Assert(Calls = 16);
end;

function OnlyFalse(var TC: TCase): Boolean;
begin
  Result := not TC.DrawBoolean;
end;

function Ordered(var TC: TCase): Boolean;
var
  A, B, C, Swap: Int64;
  U: QWord;
begin
  A := TC.DrawInteger(Low(Int64),High(Int64));
  B := TC.DrawInteger(Low(Int64),High(Int64));
  if A > B then begin Swap := A; A := B; B := Swap; end;
  C := TC.DrawInteger(A,B);
  U := TC.DrawUnsigned(High(QWord)-100,High(QWord));
  Result := (A <= C) and (C <= B) and (U >= High(QWord)-100);
end;

const
  Negative: array[1..12] of Int64 = (-1,-22,-63,-38,-36,-11,-66,-15,-39,-46,-8,-42);
var
  R: TRunner;
  TC, Other: TCase;
  P: Double;
  Bits: QWord;
  I: Integer;
begin
  CheckCopies;
  R.Init(0,12);
  for I := 1 to 12 do begin
    TC := R.NextCase;
    Assert(TC.DrawInteger(-100,-1) = Negative[I]);
  end;
  { The two interior values are adjacent binary64 probabilities at the
    decision boundary for this seed. Neither endpoint consumes a word. }
  R.Init(1464091,1);
  TC := R.NextCase;
  Other := TC;
  P := 0.17378238329117288;
  Assert(not TC.DrawBoolean(0.0));
  Assert(TC.DrawBoolean(1.0));
  Assert(not TC.DrawBoolean(P));
  Move(P,Bits,SizeOf(Bits));
  Inc(Bits);
  Move(Bits,P,SizeOf(P));
  Assert(Other.DrawBoolean(P));
  Assert(TC.DrawInteger(-100,100) = Other.DrawInteger(-100,100));
  { The smallest positive probability still consumes a word. Seed 3
    distinguishes the first two random Boolean draws. }
  R.Init(3,1);
  TC := R.NextCase;
  Other := TC;
  Bits := 1;
  Move(Bits,P,SizeOf(P));
  Assert(not Other.DrawBoolean);
  Assert(not TC.DrawBoolean(P));
  Assert(TC.DrawBoolean(1.0));
  Assert(not TC.DrawBoolean(0.0));
  Assert(TC.DrawBoolean and Other.DrawBoolean);

  R.Init(0,1);
  TC := R.NextCase;
  Assert(TC.DrawInteger(1,1) = 1);
  Assert(TC.DrawInteger(-100,-1) = -22);

  { Single precision in the unit variate changes large quantiles. }
  R.Init(4354685572956187025,8);
  for I := 1 to 3 do TC := R.NextCase;
  Assert(TC.DrawInteger(-17179869184,17179869183) = 16401990759);
  { A unit in the last place is one or more at these magnitudes. }
  R.Init(16633418754874828672,3);
  for I := 1 to 3 do TC := R.NextCase;
  Assert(TC.DrawInteger(-144115188075855872,-2251799813685248) = -4742195031299787);
  R.Init(16633418754874828798,64);
  for I := 1 to 39 do TC := R.NextCase;
  Assert(TC.DrawInteger(-144115188075855872,-2251799813685248) = -3186543074237674);

  Assert(Check(123,512,@Ordered));
  Assert(not Check(0,4,@OnlyFalse));
  WriteLn('Pascal stream, tail regressions, range property and negative control passed');
end.
