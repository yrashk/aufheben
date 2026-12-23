with Ada.Containers.Vectors;
with Hegel.Products; use Hegel.Products;
with Hegel.Dependents; use Hegel.Dependents;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Hegel; use Hegel;
with Wire; use Wire;

procedure Worker is
   Unsupported : exception;
   --  Compile the layout once per program. Save the exact decimal tokens
   --  for the wire format alongside the probabilities used for generation.
   procedure Flag_History
     (R : in out Runner; Program : String; Budget : Positive; Trace : in out Unbounded_String)
   is
      package Tokens is new Ada.Containers.Vectors (Positive, Unbounded_String);
      Layout : Unbounded_String;
      Texts : Tokens.Vector;

      procedure Compile (Item : String; Depth : Natural) is
         Kind : constant String := Unquote (Wire.Field (Item, "kind"));
         First : Boolean := True;
         procedure Part (Child : String) is
         begin
            if not First then Append (Layout, ","); end if;
            First := False;
            Compile (Child, Depth+1);
         end Part;
      begin
         if Depth > 32 then raise Unsupported; end if;
         if Kind = "tuple" then
            Append (Layout, "[");
            For_Each_Part (Wire.Field (Item, "parts"), Part'Access);
            Append (Layout, "]");
         elsif Kind = "boolean" or Kind = "weighted" then
            Append (Layout, "?");
            Texts.Append (To_Unbounded_String
              (if Kind = "weighted" then Wire.Field (Item, "p") else "0.5"));
         else
            raise Unsupported;
         end if;
      end Compile;
   begin
      Compile (Program, 0);
      declare
         Shape : constant String := To_String (Layout);
         P : Probabilities (1 .. Texts.Last_Index);
         procedure Emit (Values : Flags) is
            I : Natural := 0;
         begin
            if Length (Trace) > 0 then Append (Trace, ","); end if;
            Append (Trace, "{""draws"":[");
            for C of Shape loop
               if C = '?' then
                  I := I+1;
                  Append (Trace, Image (Values (I)));
               else
                  Append (Trace, C);
               end if;
            end loop;
            Append (Trace, "],""choice_nodes"":[");
            for K in P'Range loop
               if K > 1 then Append (Trace, ","); end if;
               Append (Trace, "{""type"":""boolean"",""constraints"":{""p"":" &
                 To_String (Texts (K)) & "},""was_forced"":" &
                 Image (P (K) = 0.0 or P (K) = 1.0) & ",""value"":" & Image (Values (K)) & "}");
            end loop;
            Append (Trace, "],""phase"":""generate"",""verdict"":""pass""}");
         end Emit;
      begin
         for K in P'Range loop
            P (K) := Long_Float'Value (To_String (Texts (K)));
         end loop;
         Generate (R, Shape, P, Budget, Emit'Access);
      end;
   end Flag_History;

   function Run (Line : String) return String is
      P : constant String := Wire.Field (Line, "program");
      Kind : constant String := Unquote (Wire.Field (P, "kind"));
      Seed : constant Seed_Type := Seed_Type (Parse (Wire.Field (Line, "seed")));
      Budget : constant Positive := Positive'Value (Wire.Field (Line, "budget", "10"));
      Lo : constant Number := Parse (Wire.Field (P, "lo", "0"));
      Hi : constant Number := Parse (Wire.Field (P, "hi", "0"));
      Modulus : constant Number := Parse (Wire.Field (P, "multiple_of", "1"));
      Even : constant Boolean := Wire.Field (P, "even_only") = "true";
      Suppress_Filter : constant Boolean := Wire.Field (P, "suppress_filter") = "true";
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
      Valid, Invalid : Natural := 0;
      Trace : Unbounded_String;
      function Finish (Result : String) return String is
        ("{""trace"":[" & To_String (Trace) & "],""result"":" & Result & "}");
      function Node (A, B, V : Number) return String is
        ("{""type"":""integer"",""constraints"":{""min_value"":" & Image (A)
         & ",""max_value"":" & Image (B) & ",""shrink_towards"":0,""weights"":null},"
         & """was_forced"":false,""value"":" & Image (V) & "}");
      procedure Dependent (T : Triple) is
         X : constant Number := T (1);
         Y : constant Number := T (2);
      begin
         if Length (Trace) > 0 then Append (Trace, ","); end if;
         Append (Trace, "{""draws"":[" & Image (X) & "," & Image (Y) & "," & Image (T (3))
           & "],""choice_nodes"":[" & Node (Lo, Hi, X) & "," & Node (Lo, Hi, Y) & ","
           & Node (Number'Min (X, Y), Number'Max (X, Y), T (3))
           & "],""phase"":""generate"",""verdict"":""pass""}");
      end Dependent;
   begin
      if Wire.Field (Line, "op") = """replay""" or Wire.Field (P, "fail_at") /= "" or
        (Kind /= "integer" and Kind /= "boolean" and Kind /= "weighted" and
         Kind /= "tuple" and Kind /= "dependent")
      then
         raise Unsupported;
      end if;
      if Kind = "boolean" or Kind = "weighted" or Kind = "tuple" then
         Flag_History (R, P, Budget, Trace);
         return Finish ("{""status"":""pass""}");
      elsif Kind = "dependent" then
         Generate (R, Lo, Hi, Budget, Dependent'Access);
         return Finish ("{""status"":""pass""}");
      end if;
      while Valid < Budget loop
         TC := Next_Case (R);
         declare
            X : constant Number := Draw_Integer (TC, Lo, Hi);
            Rejected : constant Boolean := (Even and X mod 2 /= 0) or X rem Modulus /= 0;
         begin
            if Length (Trace) > 0 then Append (Trace, ","); end if;
            Append (Trace, "{""draws"":[" & Image (X) & "],""choice_nodes"":[" &
              Node (Lo, Hi, X) & "],""phase"":""generate"",""verdict"":""" &
              (if Rejected then "reject" else "pass") & """}");
            if Rejected then
               Invalid := Invalid + 1;
               if Invalid >= 50 and Valid < 10 and not Suppress_Filter then
                  return Finish ("{""status"":""health_check"",""check"":""filter_too_much""}");
               elsif Invalid > 458+100*Valid then
                  if Valid = 0 then return Finish ("{""status"":""unsatisfiable""}"); end if;
                  exit;
               end if;
            else
               Valid := Valid+1;
            end if;
         end;
      end loop;
      return Finish ("{""status"":""pass""}");
   end Run;
begin
   while not End_Of_File loop
      declare
         Line : constant String := Get_Line;
      begin
         Put_Line (Run (Line));
      exception
         when Unsupported | Constraint_Error => Put_Line ("{""error"":""unsupported Ada program""}");
      end;
   end loop;
end Worker;
