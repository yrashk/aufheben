unit WideInts;
{$mode objfpc}{$H+}{$modeswitch advancedrecords}
{$Q-}{$R-}
interface

type
  { Signed two's complement. Arithmetic wraps modulo 2^128, so even
    intervals spanning zero have a well-defined unsigned width. }
  TWide = record
    Lo,Hi: QWord;
    class function Parse(const Text: String): TWide; static;
    function Decimal: String;
    function AsDouble: Double;
  end;

function Wide(X: Int64): TWide;
function UnsignedWide(X: QWord): TWide;
function Rounded(X: Double): TWide;
function Multiply(A,B: QWord; out L: QWord): QWord;
operator +(A,B: TWide): TWide;
operator -(A,B: TWide): TWide;
operator <(A,B: TWide): Boolean;
operator =(A,B: TWide): Boolean;

implementation
uses SysUtils;

function UnsignedWide(X: QWord): TWide;
begin
  Result.Lo := X;
  Result.Hi := 0;
end;

function Wide(X: Int64): TWide;
begin
  Result.Lo := QWord(X);
  if X < 0 then Result.Hi := High(QWord) else Result.Hi := 0;
end;

operator +(A,B: TWide): TWide;
begin
  Result.Lo := A.Lo+B.Lo;
  Result.Hi := A.Hi+B.Hi+Ord(Result.Lo < A.Lo);
end;

operator -(A,B: TWide): TWide;
begin
  Result.Lo := A.Lo-B.Lo;
  Result.Hi := A.Hi-B.Hi-Ord(A.Lo < B.Lo);
end;

operator <(A,B: TWide): Boolean;
begin
  Result := (Int64(A.Hi)<Int64(B.Hi)) or ((A.Hi=B.Hi) and (A.Lo<B.Lo));
end;

operator =(A,B: TWide): Boolean;
begin
  Result := (A.Lo=B.Lo) and (A.Hi=B.Hi);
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

class function TWide.Parse(const Text: String): TWide;
var
  Neg: Boolean;
  I: Integer;
  Carry: QWord;
begin
  Result := Wide(0);
  Neg := (Text <> '') and (Text[1]='-');
  I := 1+Ord(Neg);
  if I > Length(Text) then raise EConvertError.Create('empty integer');
  while I <= Length(Text) do begin
    if not (Text[I] in ['0'..'9']) or (Result.Hi > QWord(High(Int64)) div 10) then
      raise EConvertError.Create('integer outside signed 128 bits');
    Carry := Multiply(Result.Lo,10,Result.Lo);
    Result.Hi := Result.Hi*10+Carry;
    Result := Result+Wide(Ord(Text[I])-Ord('0'));
    if (Int64(Result.Hi)<0) and
       not (Neg and (Result.Hi=QWord(1) shl 63) and (Result.Lo=0)) then
      raise EConvertError.Create('integer outside signed 128 bits');
    Inc(I);
  end;
  if Neg then Result := Wide(0)-Result;
end;

function TWide.Decimal: String;
var
  N: TWide;
  Limbs: array[0..3] of LongWord;
  I: Integer;
  Rem: QWord;
begin
  if Int64(Hi)<0 then N := Wide(0)-Self else N := Self;
  Limbs[0] := N.Hi shr 32;
  Limbs[1] := LongWord(N.Hi);
  Limbs[2] := N.Lo shr 32;
  Limbs[3] := LongWord(N.Lo);
  Result := '';
  repeat
    Rem := 0;
    for I := 0 to 3 do begin
      Rem := (Rem shl 32) + Limbs[I];
      Limbs[I] := Rem div 10;
      Rem := Rem mod 10;
    end;
    Result := Chr(48+Rem)+Result;
  until (Limbs[0] or Limbs[1] or Limbs[2] or Limbs[3])=0;
  if Int64(Hi)<0 then Result := '-'+Result;
end;

function TWide.AsDouble: Double;
var
  N: TWide;
  Scale: Double;
  RoundBit, Sticky: Boolean;
begin
  if Int64(Hi)<0 then N := Wide(0)-Self else N := Self;
  Scale := 1;
  Sticky := False;
  RoundBit := False;
  while (N.Hi <> 0) or (N.Lo >= QWord(1) shl 53) do begin
    Sticky := Sticky or RoundBit;
    RoundBit := Odd(N.Lo);
    N.Lo := (N.Lo shr 1) or (N.Hi shl 63);
    N.Hi := N.Hi shr 1;
    Scale := Scale*2;
  end;
  if RoundBit and (Sticky or Odd(N.Lo)) then Inc(N.Lo);
  Result := Double(N.Lo)*Scale;
  if Int64(Hi)<0 then Result := -Result;
end;

function Rounded(X: Double): TWide;
var
  N: Double;
  Shifts: Integer;
begin
  N := Abs(X);
  if N < 4503599627370496.0 then begin
    Result := Wide(Trunc(X));
    if N-Trunc(N) >= 0.5 then
      if X < 0 then Result := Result-Wide(1) else Result := Result+Wide(1);
    Exit;
  end;
  Shifts := 0;
  while N >= 9007199254740992.0 do begin
    Inc(Shifts);
    N := N/2;
  end;
  Result := Wide(Trunc(N));
  while Shifts > 0 do begin
    Result := Result+Result;
    Dec(Shifts);
  end;
  if X < 0 then Result := Wide(0)-Result;
end;
end.
