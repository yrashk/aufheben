with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Strings.Unbounded;

package Hegel.Recordings is
   --  The original Check returns an Outcome. This overload also records
   --  the first failure and retries simpler choices in the same callback.
   type Run_Result is record
      Status : Outcome := Passed;
      Cases, Probes : Natural := 0;
      Initial_Blob, Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   Unstable_Property : exception;
   procedure Check
     (Seed : Seed_Type; Budget : Positive;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Run_Result; Shrink : Boolean := True);
   --  Recheck a single recording. Invalid_Recording signals an unreadable
   --  tape, missing draw, wrong type or value outside the current bounds.
   procedure Replay
     (Blob : String;
      Property : not null access function (TC : in out Test_Case) return Boolean;
      Result : out Run_Result);

   subtype Integer_Value is Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer;
   type Recording is record
      Value : Integer_Value;
      Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   --  Save one signed source draw before any projection.
   function Save_Integer (Raw : Number) return Ada.Strings.Unbounded.Unbounded_String;

   subtype Small_Natural is Natural range 0 .. 127;
   type Small_Choices is array (Positive range <>) of Small_Natural;
   function Save_Small (Values : Small_Choices) return Ada.Strings.Unbounded.Unbounded_String;
   function Save_Small (Value : Small_Natural) return Ada.Strings.Unbounded.Unbounded_String;
   --  Decode one integer, checking every declared record before returning.
   --  Constraint_Error indicates a malformed tape or an excluded value.
   function Replay_Integer (Blob : String; Lower, Upper : Integer_Value)
     return Recording;
   type Decimal_Recording is record
      Value, Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   function Less (A, B : String) return Boolean;
   subtype List_Size is Natural range 0 .. 255;
   type Decimal_Values is array (Positive range <>) of Ada.Strings.Unbounded.Unbounded_String;
   --  A counted recording retains up to 1,024 readings and the count.
   subtype Prefix_Size is Natural range 0 .. 1_025;
   type List_Recording (Size : Prefix_Size) is record
      Values : Decimal_Values (1 .. Size);
      Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   --  Consume exactly Size top-level integers. Validate the suffix but
   --  do not include it in the saved recording.
   function Replay_List (Blob, Lower, Upper : String; Size : List_Size) return List_Recording;
   --  With different bounds, read a decision before each value and
   --  record the stop. The result's Size is the actual number of values.
   function Replay_List (Blob, Lower, Upper : String; Minimum, Maximum : List_Size)
     return List_Recording;
   --  The first integer gives the number of readings. It remains in
   --  Values (1), so Size counts that choice as well.
   function Replay_Counted (Blob : String; Maximum : Natural; Sized : Boolean)
     return List_Recording;
   --  Use a Replay_Counted result. The total excludes the count.
   --  A rejected filter raises Constraint_Error before the window check.
   function Counted_Total (Choices : List_Recording) return Number;
   function Counted_Fails
     (Choices : List_Recording; Fail_At : Number; Fail_Through : Number := Number'Last;
      Multiple_Of : Number := 1; Even_Only : Boolean := False; By_Total : Boolean := False)
      return Boolean;
   function Replay_Decimal (Blob, Lower, Upper : String) return Decimal_Recording;
end Hegel.Recordings;
