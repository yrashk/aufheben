program Example;
{$mode objfpc}
uses Hegel;

function ReverseSignTwice(var TC: TCase): Boolean;
var
  X: Int64;
begin
  X := TC.DrawInteger(-100, 100);
  Result := -(-X) = X;
end;

begin
  if not Check(42, 100, @ReverseSignTwice) then Halt(1);
  WriteLn('Passed');
end.
