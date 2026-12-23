with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Replay is
   Saved : constant String := "AXicY2QAAi4mIFH/HwACZwGM";
   Reading : constant Recording := Replay_Integer (Saved, -200, 200);
begin
   Put_Line (To_String (Reading.Value));
   Put_Line (Boolean'Image (Reading.Value < -100));
end Replay;
