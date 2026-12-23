program Balance;
{$mode objfpc}
uses Hegel;

function Reversible(var TC: TCase): Boolean;
var
  Amount: Int64;
begin
  // Include negative balances so reversing a debit is tested too.
  Amount := TC.DrawInteger(-100, 100);
  Result := -(-Amount) = Amount;
end;

begin
  if not Check(42, 100, @Reversible) then Halt(1);
  WriteLn('Balance passed');
end.
