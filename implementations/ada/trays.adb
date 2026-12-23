with Ada.Command_Line; use Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel; use Hegel;
with Hegel.Recordings; use Hegel.Recordings;

procedure Trays is
   function Trays_Needed (Items : Number) return Number is
     ((Items + 5) / 6);

   Items : Number;
   function Fits (TC : in out Test_Case) return Boolean is
      Count : Number;
   begin
      -- Include zero to exercise the empty tray calculation.
      Items := Draw_Integer (TC, 0, 120);
      Count := Trays_Needed (Items);
      return Count * 6 >= Items and (Count - 1) * 6 < Items;
   end Fits;

   Result : Run_Result;
begin
   if Argument_Count = 0 then
      Check (42, 100, Fits'Access, Result);
   else
      Replay (Argument (1), Fits'Access, Result);
   end if;
   Put_Line (Result.Status'Image);
   if Result.Status = Falsified then
      Put_Line ("Items" & Items'Image);
      Put_Line (To_String (Result.Blob));
      Set_Exit_Status (Failure);
   end if;
exception
   when Invalid_Recording =>
      Put_Line ("Invalid recording");
      Set_Exit_Status (Failure);
end Trays;
