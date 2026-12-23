with Interfaces;
private with Ada.Containers.Vectors;
package Hegel is
   subtype Seed_Type is Interfaces.Unsigned_64;
   --  Extra space for intervals crossing the signed/unsigned seam.
   subtype Number is Long_Long_Long_Integer;
   type Runner is private;
   type Test_Case is private;
   function Start (Seed : Seed_Type; Budget : Positive) return Runner;
   function Next_Case (R : in out Runner) return Test_Case;
   function Draw_Integer (TC : in out Test_Case; Lo, Hi : Number) return Number;
   function Draw_Boolean (TC : in out Test_Case; P : Long_Float := 0.5) return Boolean;
   type Outcome is (Passed, Falsified);
   procedure Check
     (Seed : Seed_Type; Budget : Positive;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Outcome);
   Invalid_Recording : exception;
private
   type State is array (1 .. 4) of Seed_Type;
   function Word (S : in out State) return Seed_Type;
   function Index_Of (S : in out State; N : Positive) return Natural;
   type Runner is record
      S : State;
      Simple : Boolean;
   end record;
   type Distribution is array (1 .. 4) of Long_Float;
   type Draw_Kind is (Integer_Draw, Boolean_Draw);
   type Draw_Record is record
      Kind : Draw_Kind;
      Value, Lo, Hi : Number;
   end record;
   package Draws is new Ada.Containers.Vectors (Positive, Draw_Record);
   type Draw_Mode is (Direct, Recording_Draws, Reproducing);
   type Test_Case is record
      S : State;
      Simple : Boolean;
      Weights : Distribution;
      Mode : Draw_Mode := Direct;
      Tape : Draws.Vector;
      Cursor : Natural := 0;
   end record;
end Hegel;
