program Boxes;
{$mode objfpc}{$H+}
uses Hegel;

function BoxesNeeded(Eggs: Int64): Int64;
begin
  Result := (Eggs + 11) div 12;
end;

var
  Eggs: Int64;
  Failure: TFailure;

function Fits(var TC: TCase): Boolean;
var
  Spare: Int64;
begin
  // Starting at one excludes the separate empty-box policy.
  Eggs := TC.DrawInteger(1, 120);
  Spare := BoxesNeeded(Eggs) * 12 - Eggs;
  Result := (Spare >= 0) and (Spare < 12);
end;

begin
  if ParamCount = 1 then begin
    if not Replay(ParamStr(1), @Fits) then begin
      WriteLn('Still fails, eggs = ', Eggs);
      Halt(1);
    end;
    WriteLn('Saved case passed');
  end else begin
    if not Check(17, 64, @Fits, Failure) then begin
      WriteLn('Eggs = ', Eggs);
      WriteLn('Replay with build/boxes ', Failure.Blob);
      Halt(1);
    end;
    WriteLn('Packing passed');
  end;
end.
