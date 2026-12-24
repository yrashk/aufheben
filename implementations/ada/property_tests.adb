with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Hegel; use Hegel;
with Hegel.Recordings; use Hegel.Recordings;

procedure Property_Tests is
   Result : Run_Result;
   Last : Number;
   Calls : Natural := 0;
   Saved : Unbounded_String;
   Limit : Number := 55;
   function Below (TC : in out Test_Case) return Boolean is
   begin
      Last := Draw_Integer (TC, 0, 9999);
      return Last < Limit;
   end Below;
   function Flaky (TC : in out Test_Case) return Boolean is
   begin
      Calls := Calls + 1;
      return Calls > 1;
   end Flaky;
   function Nothing (TC : in out Test_Case) return Boolean is (False);
   function Flag (TC : in out Test_Case) return Boolean is (Draw_Boolean (TC));
   function Mixed (TC : in out Test_Case) return Boolean is
      Enabled : constant Boolean := Draw_Boolean (TC, 1.0);
      X : constant Number := Draw_Integer (TC, -100, 100);
      Optional : constant Boolean := Draw_Boolean (TC);
   begin
      Last := X;
      return not Enabled or X = 0;
   end Mixed;
   function Endpoints (TC : in out Test_Case) return Boolean is
      Low : constant Number := Draw_Integer (TC, Number'First, Number'First);
      High : constant Number := Draw_Integer (TC, Number'Last, Number'Last);
   begin
      return Low /= Number'First or High /= Number'Last;
   end Endpoints;
   function Shorter (TC : in out Test_Case) return Boolean is
      X : constant Number := Draw_Integer (TC, 0, 9999);
   begin
      if X = 0 then return True; end if;
      if X > 1 then Last := Draw_Integer (TC, 0, X); end if;
      return False;
   end Shorter;
   function Forced (TC : in out Test_Case) return Boolean is
      First : constant Boolean := Draw_Boolean (TC, 0.0);
      Middle : constant Number := Draw_Integer (TC, 0, 100);
      Final : constant Boolean := Draw_Boolean (TC, 1.0);
   begin
      return not First and Middle = 42 and Final;
   end Forced;

   procedure Reject
     (Blob : String; Property : not null access function (TC : in out Test_Case) return Boolean)
   is
   begin
      Replay (Blob, Property, Result);
      raise Program_Error with "accepted incompatible tape";
   exception
      when Invalid_Recording => null;
   end Reject;
begin
   Check (42, 32, Below'Access, Result);
   pragma Assert (Result.Status = Falsified and Result.Cases = 2 and Result.Probes > 2);
   pragma Assert (Last = 55 and Result.Blob = "AAEAAAAACgEAAAA3");
   pragma Assert (Result.Initial_Blob = "AAEAAAAACgIAAAD/AA==");
   Saved := Result.Blob;
   Replay (To_String (Saved), Below'Access, Result);
   pragma Assert (Result.Status = Falsified and Last = 55 and Result.Probes = 0);
   Limit := 56;
   Replay (To_String (Saved), Below'Access, Result);
   pragma Assert (Result.Status = Passed and Last = 55 and Result.Cases = 1);
   Check (42, 32, Below'Access, Result, Shrink => False);
   pragma Assert (Last = 255 and Result.Probes = 0 and Result.Initial_Blob = Result.Blob);
   Limit := 10000;
   Check (42, 32, Below'Access, Result);
   pragma Assert (Result.Status = Passed and Result.Cases = 32 and Length (Result.Blob) = 0);
   Check (42, 32, Shorter'Access, Result);
   pragma Assert (Result.Status = Falsified and Result.Blob = "AAEAAAAACgEAAAAB");
   Check (42, 32, Mixed'Access, Result);
   pragma Assert (Result.Status = Falsified and abs Last = 1);
   Saved := Result.Blob;
   Replay (To_String (Saved), Mixed'Access, Result);
   pragma Assert (Result.Status = Falsified and Result.Blob = Saved);
   Replay (To_String (Saved), Flag'Access, Result);
   pragma Assert (Result.Status = Passed and Result.Blob /= Saved);
   Check (42, 2, Endpoints'Access, Result);
   pragma Assert (Result.Blob = "AXicZcihDQAACAOwBYniY/gcSKaWVTbwsmCGu6oPmWgQJw==");
   Saved := Result.Blob;
   Replay (To_String (Saved), Endpoints'Access, Result);
   pragma Assert (Result.Status = Falsified and Result.Blob = Saved);
   Check (42, 3, Nothing'Access, Result);
   pragma Assert (Result.Status = Falsified and Result.Cases = 1);
   Reject (To_String (Result.Blob), Below'Access);
   Reject ("AAEAAAAACgEAAAAB", Flag'Access);
   Reject ("AAEAAAAACgEAAAD/", Below'Access);
   Replay (To_String (Save_Small ((1, 42))), Forced'Access, Result);
   pragma Assert (Result.Status = Passed);
   Saved := Result.Blob;
   Replay (To_String (Saved), Forced'Access, Result);
   pragma Assert (Result.Status = Passed and Result.Blob = Saved);
   Reject (To_String (Save_Small (1)), Forced'Access);
   Reject ("not-a-blob", Below'Access);
   begin
      Check (42, 2, Flaky'Access, Result);
      raise Program_Error with "unstable callback accepted";
   exception
      when Unstable_Property => null;
   end;
end Property_Tests;
