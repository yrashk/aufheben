unit DecimalMaps;
{$mode objfpc}{$H+}
interface

function MappedDecimal(const Raw, Scale, Offset: String): String;
function IsMultiple(const Value, Divisor: String): Boolean;

implementation
uses SysUtils, IntegerTapes;

{ Signed column sums, least significant digit first. As in the C
  projection, a negative final carry calls for reversing all signs. }
function MappedDecimal(const Raw, Scale, Offset: String): String;
var
  Columns: array of Int64;
  I, J, K, N, ProductSign, BiasSign, Polarity: SizeInt;
  Carry, Total, Digit: Int64;
begin
  CheckDecimal(Raw);
  CheckDecimal(Scale);
  CheckDecimal(Offset);
  ProductSign := 1;
  if (Raw[1] = '-') xor (Scale[1] = '-') then ProductSign := -1;
  BiasSign := 1;
  if Offset[1] = '-' then BiasSign := -1;
  N := Length(Raw) + Length(Scale);
  if N < Length(Offset) then N := Length(Offset);
  Inc(N);
  SetLength(Columns, N);
  for I := Length(Offset) downto 1 + Ord(Offset[1] = '-') do
    Columns[Length(Offset)-I] := BiasSign * (Ord(Offset[I])-48);
  for I := Length(Raw) downto 1 + Ord(Raw[1] = '-') do
    for J := Length(Scale) downto 1 + Ord(Scale[1] = '-') do begin
      K := Length(Raw)-I + Length(Scale)-J;
      Inc(Columns[K], ProductSign * (Ord(Raw[I])-48) * (Ord(Scale[J])-48));
    end;
  SetLength(Result, N);
  Polarity := 1;
  repeat
    Carry := 0;
    for I := 0 to N-1 do begin
      Total := Polarity * Columns[I] + Carry;
      Digit := Total mod 10;
      if Digit < 0 then Inc(Digit, 10);
      Result[N-I] := Chr(48+Digit);
      Carry := (Total-Digit) div 10;
    end;
    if Carry >= 0 then Break;
    Polarity := -1;
  until False;
  I := 1;
  while (I < N) and (Result[I] = '0') do Inc(I);
  Delete(Result, 1, I-1);
  if Polarity < 0 then Result := '-' + Result;
end;

{ Subtract two unsigned canonical decimals, A >= B. }
procedure Subtract(var A: String; const B: String);
var I, J, D, Borrow: SizeInt;
begin
  J := Length(B);
  Borrow := 0;
  for I := Length(A) downto 1 do begin
    D := Ord(A[I])-48-Borrow;
    if J > 0 then begin
      Dec(D, Ord(B[J])-48);
      Dec(J);
    end;
    Borrow := Ord(D < 0);
    A[I] := Chr(48+D+10*Borrow);
  end;
  I := 1;
  while (I < Length(A)) and (A[I] = '0') do Inc(I);
  Delete(A, 1, I-1);
end;

function IsMultiple(const Value, Divisor: String): Boolean;
var I: SizeInt;
    R: String;
begin
  CheckDecimal(Value);
  if CompareInteger(Divisor, '0') <= 0 then raise EConvertError.Create('nonpositive divisor');
  if Divisor = '1' then Exit(True);
  R := '0';
  for I := 1 + Ord(Value[1] = '-') to Length(Value) do begin
    if R = '0' then R := Value[I] else R := R + Value[I];
    { Each new digit puts R below 10*Divisor. }
    while (Length(R) > Length(Divisor)) or
      ((Length(R) = Length(Divisor)) and (CompareStr(R, Divisor) >= 0)) do
      Subtract(R, Divisor);
  end;
  Result := R = '0';
end;
end.
