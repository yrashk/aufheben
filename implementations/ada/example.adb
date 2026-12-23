with Hegel; use Hegel;
with Ada.Text_IO; use Ada.Text_IO;
procedure Example is
   function In_Range (TC : in out Test_Case) return Boolean is
      X : constant Number := Draw_Integer (TC, -100, 100);
   begin
      return X in -100 .. 100 and -(-X) = X;
   end In_Range;
   Result : Outcome;
begin
   Check (42, 100, In_Range'Access, Result);
   Put_Line (Result'Image);
end Example;
