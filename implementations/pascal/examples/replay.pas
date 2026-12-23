program Replay;
{$mode objfpc}{$H+}
uses IntegerTapes;

var
  Reading: TRecordedInteger;
begin
  Reading := ReplayInteger('AXicY2QAAi4mIFH/HwACZwGM', '-200', '200');
  WriteLn(Reading.Value);
  WriteLn(CompareInteger(Reading.Value, '-100') < 0);
  WriteLn(CompareInteger(Reading.Value, '-150') < 0);
end.
