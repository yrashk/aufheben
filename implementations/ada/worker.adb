with Hegel.Dependents; use Hegel.Dependents;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Hegel; use Hegel;
with Wire; use Wire;

procedure Worker is
   Unsupported : exception;
   function Run (Line : String) return String is
      P : constant String := Wire.Field (Line, "program");
      Kind : constant String := Unquote (Wire.Field (P, "kind"));
      P_Text : constant String := (if Kind = "weighted" then Wire.Field (P, "p") else "0.5");
      Probability : constant Long_Float := Long_Float'Value (P_Text);
      Forced : constant Boolean := Probability = 0.0 or Probability = 1.0;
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
        (Kind /= "integer" and Kind /= "boolean" and Kind /= "weighted" and Kind /= "dependent")
      then
         raise Unsupported;
      end if;
      if Kind = "dependent" then
         Generate (R, Lo, Hi, Budget, Dependent'Access);
         return Finish ("{""status"":""pass""}");
      end if;
      while Valid < Budget loop
         TC := Next_Case (R);
         declare
            Nodes, Draws : Unbounded_String;
            Rejected : Boolean := False;
         begin
            if Kind = "boolean" or Kind = "weighted" then
               declare
                  B : constant Boolean := Draw_Boolean (TC, Probability);
               begin
                  Append (Draws, Image (B));
                  Append (Nodes, "{""type"":""boolean"",""constraints"":{""p"":" & P_Text & "},"
                          & """was_forced"":" & Image (Forced) & ",""value"":" & Image (B) & "}");
               end;
            else
               declare
                  X : constant Number := Draw_Integer (TC, Lo, Hi);
               begin
                  Append (Draws, Image (X));
                  Append (Nodes, Node (Lo, Hi, X));
                  Rejected := (Even and X mod 2 /= 0) or X rem Modulus /= 0;

               end;
            end if;
            if Length (Trace) > 0 then Append (Trace, ","); end if;
            Append (Trace, "{""draws"":[" & To_String (Draws) & "],""choice_nodes"":["
              & To_String (Nodes) & "],""phase"":""generate"",""verdict"":"""
              & (if Rejected then "reject" else "pass") & """}");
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
