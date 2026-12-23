with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Counted; use Hegel.Counted;

procedure Read_Meter is
   Result : Status;
   Case_No : Natural := 0;

   procedure Inspect (Values : Readings; Accepted : Boolean) is
      Sum : Natural := 0;
   begin
      if not Accepted then return; end if;
      Case_No := Case_No + 1;
      for X of Values loop Sum := Sum + X; end loop;
      pragma Assert (Sum <= 6);
      if Case_No >= 10 then
         Put ("Case" & Case_No'Image & "   Count" & Values'Length'Image & "   Values");
         for X of Values loop Put (X'Image); end loop;
         New_Line;
      end if;
   end Inspect;
begin
   Generate (Seed => 12, Budget => 11, Maximum => 6, Sized => True,
             Visit => Inspect'Access, Result => Result);
   pragma Assert (Result = Complete and Case_No = 11);
end Read_Meter;
