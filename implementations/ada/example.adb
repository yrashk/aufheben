with Ada.Command_Line; use Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel; use Hegel;
with Hegel.Recordings; use Hegel.Recordings;

procedure Example is
   X : Number;
   function In_Range (TC : in out Test_Case) return Boolean is
   begin
      -- The case records this signed draw so a failure can be replayed.
      X := Draw_Integer (TC, -100, 100);
      return X in -100 .. 100 and -(-X) = X;
   end In_Range;

   Result : Run_Result;
begin
   Check (42, 100, In_Range'Access, Result);
   Put_Line (Result.Status'Image);
   if Result.Status = Falsified then
      Put_Line ("Failing input = " & X'Image);
      Put_Line (To_String (Result.Blob));
      Set_Exit_Status (Failure);
   end if;
end Example;
