with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Strings.Unbounded;

package Hegel.Recordings is
   subtype Integer_Value is Ada.Numerics.Big_Numbers.Big_Integers.Big_Integer;
   type Recording is record
      Value : Integer_Value;
      Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   --  Decode one integer, checking every declared record before returning.
   --  Constraint_Error indicates a malformed tape or an excluded value.
   function Replay_Integer (Blob : String; Lower, Upper : Integer_Value)
     return Recording;
   type Decimal_Recording is record
      Value, Blob : Ada.Strings.Unbounded.Unbounded_String;
   end record;
   function Less (A, B : String) return Boolean;
   function Replay_Decimal (Blob, Lower, Upper : String) return Decimal_Recording;
end Hegel.Recordings;
