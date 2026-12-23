program Samples;
{$mode objfpc}
uses Hegel;

var
  Meter: TCountedSeries;
  Readings: TReadings;
  Accepted: Boolean;
  I, J: Integer;
begin
  Meter.Init(0, 12, 6, False);
  for I := 1 to 12 do begin
    Meter.Next(Readings, Accepted);
    if not Accepted or (Length(Readings) > 6) then Halt(1);
    if I >= 10 then Write(Length(Readings), ' readings =');
    for J := 0 to High(Readings) do begin
      if Readings[J] > 6 then Halt(1);
      if I >= 10 then Write(' ', Readings[J]);
    end;
    if I >= 10 then WriteLn;
  end;
end.
