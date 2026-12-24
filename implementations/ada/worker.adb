with Scalar_Windows;
with Hegel.Counted;
with Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Strings.Fixed;
with Hegel.Recordings;
with Ada.Containers.Vectors;
with Hegel.Products; use Hegel.Products;
with Hegel.Dependents; use Hegel.Dependents;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Hegel; use Hegel;
with Wire; use Wire;

procedure Worker is
   Unsupported : exception;

   -- GNAT's unbounded Get_Line checks End_Of_File when an internal buffer
   -- fills exactly. On a pipe that may wait for the next request. Consume
   -- the line terminator with the bounded procedure instead.
   function Request_Line return String is
      Buffer : String (1 .. 4_096);
      Last   : Natural;
      Line   : Unbounded_String;
   begin
      loop
         Get_Line (Buffer, Last);
         Append (Line, Buffer (1 .. Last));
         exit when Last < Buffer'Last;
      end loop;
      return To_String (Line);
   end Request_Line;

   function Node (A, B, V : Number) return String is
     ("{""type"":""integer"",""constraints"":{""min_value"":" & Image (A)
      & ",""max_value"":" & Image (B) & ",""shrink_towards"":0,""weights"":null},"
      & """was_forced"":false,""value"":" & Image (V) & "}");

   function Decimal_Value (Text : String) return String is
   begin
      if Text /= "" and then Text (Text'First) = '[' then
         for I in Text'Range loop
            if Text (I) = ',' then
               return Unquote (Ada.Strings.Fixed.Trim
                 (Text (I+1 .. Text'Last-1), Ada.Strings.Both));
            end if;
         end loop;
      end if;
      return Text;
   end Decimal_Value;
   function Decimal_Field (P, Name : String) return String is
     (Decimal_Value (Wire.Field (P, Name)));
   function Encoded (Text : String) return String is
     (if not Hegel.Recordings.Less ("-9223372036854775808", Text) or Hegel.Recordings.Less ("9223372036854775807", Text)
      then "[""integer"",""" & Text & """]" else Text);

   package Tokens is new Ada.Containers.Vectors (Positive, Unbounded_String);

   --  Compare parsed fields recursively. A shorter tuple decides the
   --  order at its own level, before comparing later siblings.
   function Compare (A, B : String; Depth : Natural := 0) return Integer is
      function Is_Tuple (X : String) return Boolean is
         I : Positive := X'First + 1;
      begin
         if X (X'First) /= '[' then return False; end if;
         while X (I) <= ' ' loop I := I+1; end loop;
         return X (I) /= '"';
      end Is_Tuple;
      function Numeric (X : String) return String is
        (if X = "true" then "1" elsif X = "false" then "0"
         else Decimal_Value (X));
      Left, Right : Tokens.Vector;
      procedure Add_Left (X : String) is
      begin
         Left.Append (To_Unbounded_String (X));
      end Add_Left;
      procedure Add_Right (X : String) is
      begin
         Right.Append (To_Unbounded_String (X));
      end Add_Right;
   begin
      if Depth > 32 or Is_Tuple (A) /= Is_Tuple (B) then raise Unsupported; end if;
      if not Is_Tuple (A) then
         declare
            use Ada.Numerics.Big_Numbers.Big_Integers;
            X : constant Big_Integer := From_String (Numeric (A));
            Y : constant Big_Integer := From_String (Numeric (B));
         begin
            return (if X < Y then -1 elsif X > Y then 1 else 0);
         end;
      end if;
      For_Each_Part (A, Add_Left'Access);
      For_Each_Part (B, Add_Right'Access);
      for K in 1 .. Natural'Min (Left.Last_Index, Right.Last_Index) loop
         declare
            Order : constant Integer := Compare
              (To_String (Left (K)), To_String (Right (K)), Depth+1);
         begin
            if Order /= 0 then return Order; end if;
         end;
      end loop;
      return Left.Last_Index - Right.Last_Index;
   end Compare;

   --  Compile the layout once per program. Save the exact decimal tokens
   --  for the wire format alongside the probabilities used for generation.
   procedure Product_History
     (R : in out Runner; Program : String; Budget : Positive; Trace : in out Unbounded_String;
      Blob : String := "")
   is
      use Ada.Numerics.Big_Numbers.Big_Integers;
      package Convert is new Signed_Conversions (Number);
      Lower : constant String := Wire.Field (Program, "fail_at");
      Upper : constant String := Wire.Field (Program, "fail_through");
      Failed : Boolean := False;
      package Specs is new Ada.Containers.Vectors (Positive, Site);
      type Projection is record
         Scale, Offset : Big_Integer;
      end record;
      package Maps is new Ada.Containers.Vectors (Positive, Projection);
      Transform : Maps.Vector;
      Fields : Specs.Vector;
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
            Transform.Append (Projection'(1, 0));
            Append (Layout, "?");
            Texts.Append (To_Unbounded_String
              (if Kind = "weighted" then Wire.Field (Item, "p") else "0.5"));
            Fields.Append (Site'(True, Long_Float'Value (To_String (Texts.Last_Element))));
         elsif Kind = "integer" or Kind = "affine" then
            if Kind = "affine" then
               Append (Layout, "@");
               Transform.Append (Projection'(From_String (Decimal_Field (Item, "scale")),
                                             From_String (Decimal_Field (Item, "offset"))));
            else
               Append (Layout, "#");
               Transform.Append (Projection'(1, 0));
            end if;
            Texts.Append (Null_Unbounded_String);
            Fields.Append (Site'(False, Parse (Wire.Field (Item, "lo")),
                                 Parse (Wire.Field (Item, "hi"))));
         else
            raise Unsupported;
         end if;
      end Compile;
   begin
      Compile (Program, 0);
      declare
         Shape : constant String := To_String (Layout);
         Spec : Sites (1 .. Fields.Last_Index);
         procedure Emit (Values : Choices) is
            I : Natural := 0;
            Value : Unbounded_String;
         begin
            if Length (Trace) > 0 then Append (Trace, ","); end if;
            Append (Trace, "{""draws"":[");
            for C of Shape loop
               if C in '?' | '#' | '@' then
                  I := I+1;
                  Append (Value, (if C = '?' then Image (Values (I) = 1)
                                  elsif C = '@' then Encoded (Ada.Strings.Fixed.Trim
                                    (To_String (Convert.To_Big_Integer (Values (I)) * Transform (I).Scale
                                      + Transform (I).Offset), Ada.Strings.Both))
                                  else Image (Values (I))));
               else
                  Append (Value, C);
               end if;
            end loop;
            Append (Trace, Value);
            Failed := Blob /= "" and then (Lower = "" or else
              (Compare (To_String (Value), Lower) >= 0 and then
               (Upper = "" or else Compare (To_String (Value), Upper) <= 0)));
            Append (Trace, "],""choice_nodes"":[");
            for K in Spec'Range loop
               if K > 1 then Append (Trace, ","); end if;
               if Spec (K).Is_Flag then
                  Append (Trace, "{""type"":""boolean"",""constraints"":{""p"":" &
                    To_String (Texts (K)) & "},""was_forced"":" &
                    Image (Spec (K).P = 0.0 or Spec (K).P = 1.0) &
                    ",""value"":" & Image (Values (K) = 1) & "}");
               else
                  Append (Trace, Node (Spec (K).Lo, Spec (K).Hi, Values (K)));
               end if;
            end loop;
            Append (Trace, "],""phase"":""" & (if Blob = "" then "generate" else "final")
                    & """,""verdict"":""" & (if Failed then "fail" else "pass") & """}");
         end Emit;
         function Property (TC : in out Test_Case) return Boolean is
            Values : Choices (Spec'Range);
         begin
            for I in Spec'Range loop
               Values (I) := (if Spec (I).Is_Flag then Boolean'Pos (Draw_Boolean (TC, Spec (I).P))
                              else Draw_Integer (TC, Spec (I).Lo, Spec (I).Hi));
            end loop;
            Emit (Values);
            return not Failed;
         end Property;
         Result : Hegel.Recordings.Run_Result;
      begin
         for K in Spec'Range loop
            Spec (K) := Fields (K);
         end loop;
         if Blob = "" then
            Generate_Product (R, Shape, Spec, Budget, Emit'Access);
         else
            Hegel.Recordings.Replay (Blob, Property'Access, Result);
            Trace := "{""event"":" & Trace & ",""blob"":""" & Result.Blob & """}";
         end if;
      end;
   end Product_History;

   function Replay_List_Event (P, Blob : String) return String is
      use Hegel.Recordings;
      Minimum : constant List_Size := List_Size'Value (Wire.Field (P, "minimum"));
      Maximum : constant List_Size := List_Size'Value (Wire.Field (P, "maximum"));
      Variable : constant Boolean := Minimum /= Maximum;
      package Real_IO is new Ada.Text_IO.Float_IO (Long_Long_Float);
      Probability : String (1 .. 32);
      Lo : constant Number := Parse (Wire.Field (P, "lo"));
      Hi : constant Number := Parse (Wire.Field (P, "hi"));
      Values, Nodes : Unbounded_String;
      Sum : Number := 0;
      Failed : Boolean;

      procedure Marker (Value, Forced : Boolean) is
      begin
         Append (Nodes, "{""type"":""boolean"",""constraints"":{""p"":" &
                 Ada.Strings.Fixed.Trim (Probability, Ada.Strings.Both) &
                 "},""was_forced"":" & Image (Forced) & ",""value"":" & Image (Value) & "}");
      end Marker;
   begin
      if Minimum > Maximum
        or Lo < -2**63 or Hi >= 2**63 or Lo > Hi
        or Wire.Field (P, "even_only") /= "" or Wire.Field (P, "multiple_of") /= ""
        or Wire.Field (P, "weights") /= "" or Wire.Field (P, "shrink_towards") /= ""
        or Wire.Field (P, "unique", "false") /= "false"
      then
         raise Unsupported;
      end if;
      if Variable then
         declare
            Extra : constant Long_Float := Long_Float'Min
              (Long_Float (Natural'Max (Minimum, 5)), Long_Float (Maximum - Minimum) / 2.0);
            P_Continue : constant Long_Float := 1.0 - 1.0 / (2.0 + Extra);
         begin
            Real_IO.Put (Probability, Long_Long_Float (P_Continue), Aft => 16, Exp => 3);
         end;
      end if;
      declare
         List : constant List_Recording := Replay_List
           (Blob, Ada.Strings.Fixed.Trim (Lo'Image, Ada.Strings.Both),
            Ada.Strings.Fixed.Trim (Hi'Image, Ada.Strings.Both), Minimum, Maximum);
      begin
         for I in List.Values'Range loop
            declare
               X : constant Number := Number'Value (To_String (List.Values (I)));
            begin
               if I > 1 then
                  Append (Values, ",");
                  Append (Nodes, ",");
               end if;
               if Variable then
                  Marker (True, I <= Minimum);
                  Append (Nodes, ",");
               end if;
               Sum := Sum + X;
               Append (Values, Image (X));
               Append (Nodes, Node (Lo, Hi, X));
            end;
         end loop;
         if Variable then
            if List.Size > 0 then Append (Nodes, ","); end if;
            Marker (False, List.Size = Maximum);
         end if;
         Failed := Wire.Field (P, "fail_at") /= "" and then Sum >= Parse (Wire.Field (P, "fail_at"))
           and then (Wire.Field (P, "fail_through") = "" or else Sum <= Parse (Wire.Field (P, "fail_through")));
         return "{""blob"":""" & To_String (List.Blob) & """,""event"":{""phase"":""final"","
           & """verdict"":""" & (if Failed then "fail" else "pass") & """,""draws"":[[" & To_String (Values)
           & "]],""choice_nodes"":[" & To_String (Nodes) & "]}}";
      end;
   end Replay_List_Event;

   function Counted_Event (P, Blob : String) return String is
      use Hegel.Recordings;
      Hi : constant Natural := Natural (Parse (Wire.Field (P, "hi")));
      Sized : constant Boolean := Boolean'Value (Wire.Field (P, "sized", "false"));
      List : constant List_Recording := Replay_Counted (Blob, Hi, Sized);
      N : constant Number := Number (List.Size - 1);
      Cap : constant Number := (if Sized and N > 0 then Number (Hi) / N else Number (Hi));
      Values : Unbounded_String := To_Unbounded_String (Image (N));
      Nodes : Unbounded_String := To_Unbounded_String (Node (0, Number (Hi), N));
      Failed : Boolean;
   begin
      if Parse (Wire.Field (P, "lo")) /= 0 or Wire.Field (P, "fail_at") = ""
        or Wire.Field (P, "weights") /= "" or Wire.Field (P, "shrink_towards") /= ""
      then
         raise Unsupported;
      end if;
      Failed := Counted_Fails
        (List, Parse (Wire.Field (P, "fail_at")),
         Fail_Through => (if Wire.Field (P, "fail_through") = "" then Number'Last
                          else Parse (Wire.Field (P, "fail_through"))),
         Multiple_Of => Parse (Wire.Field (P, "multiple_of", "1")),
         Even_Only => Boolean'Value (Wire.Field (P, "even_only", "false")),
         By_Total => Wire.Field (P, "kind") = """counted-sum""");
      for I in 2 .. List.Size loop
         declare
            X : constant Number := Number'Value (To_String (List.Values (I)));
         begin
            Append (Values, "," & Image (X));
            Append (Nodes, "," & Node (0, Cap, X));
         end;
      end loop;
      return "{""blob"":""" & To_String (List.Blob) & """,""event"":{""phase"":""final"","
        & """verdict"":""" & (if Failed then "fail" else "pass") & """,""draws"":[" & To_String (Values)
        & "],""choice_nodes"":[" & To_String (Nodes) & "]}}";
   end Counted_Event;

   function Replay_Verdict (P, Value : String; Observe : Boolean := False) return String is
      use Ada.Numerics.Big_Numbers.Big_Integers;
      use Hegel.Recordings;
      function Read (Name : String) return String is (Decimal_Field (P, Name));
      function Read_Divisor return Big_Integer is
      begin
         return From_String (Read ("multiple_of"));
      exception
         when Storage_Error => raise Unsupported;
      end Read_Divisor;
      Divisor : constant Big_Integer :=
        (if Wire.Field (P, "multiple_of") = "" then To_Big_Integer (1)
         else Read_Divisor);
      --  An unprojected recording can exceed the GNAT limb limit.
      function Divisible return Boolean is
         Remainder : Big_Integer := 0;
      begin
         if Divisor = 1 then return True; end if;
         for Digit of Value loop
            if Digit /= '-' then
               Remainder := (10 * Remainder +
                 To_Big_Integer (Character'Pos (Digit) - Character'Pos ('0'))) rem Divisor;
            end if;
         end loop;
         return Remainder = 0;
      exception
         when Storage_Error => raise Unsupported;
      end Divisible;
      Failed : constant Boolean :=
        Wire.Field (P, "fail_at") /= "" and then not Less (Value, Read ("fail_at"))
        and then (Wire.Field (P, "fail_through") = "" or else not Less (Read ("fail_through"), Value));
   begin
      if Wire.Field (P, "fail_at") = ""
        or Wire.Field (P, "weights") /= ""
        or Wire.Field (P, "shrink_towards") /= ""
      then
         raise Unsupported;
      end if;
      if Divisor <= To_Big_Integer (0) then raise Unsupported; end if;
      if not Divisible
        or else (Wire.Field (P, "even_only") = "true" and then
                 Value (Value'Last) not in '0' | '2' | '4' | '6' | '8')
      then
         if Observe then return "reject"; end if;
         raise Unsupported;
      end if;
      return (if Failed then "fail" else "pass");
   end Replay_Verdict;

   function Replay_Dependent (P, Blob : String; Observe : Boolean) return String is
      use Hegel.Recordings;
      Lo : constant String := Decimal_Field (P, "lo");
      Hi : constant String := Decimal_Field (P, "hi");
      Tape : constant List_Recording := Replay_List (Blob, Lo, Hi, 3);
      X : constant String := To_String (Tape.Values (1));
      Y : constant String := To_String (Tape.Values (2));
      Z : constant String := To_String (Tape.Values (3));
      A : constant String := (if Less (X, Y) then X else Y);
      B : constant String := (if Less (X, Y) then Y else X);
      function Choice (Low, High, V : String) return String is
        ("{""type"":""integer"",""value"":" & Encoded (V)
         & ",""was_forced"":false,""constraints"":{""min_value"":" & Encoded (Low)
         & ",""max_value"":" & Encoded (High) & ",""weights"":null,""shrink_towards"":0}}");
   begin
      if Less (Z, A) or Less (B, Z) then raise Invalid_Recording; end if;
      return "{""blob"":""" & To_String (Tape.Blob) & """,""event"":{""phase"":""final"","
        & """verdict"":""" & Replay_Verdict (P, Z, Observe) & """,""draws"":["
        & Encoded (X) & "," & Encoded (Y) & "," & Encoded (Z) & "],""choice_nodes"":["
        & Choice (Lo, Hi, X) & "," & Choice (Lo, Hi, Y) & "," & Choice (A, B, Z) & "]}}";
   end Replay_Dependent;

   function Replay (Line : String) return String is
      use Ada.Numerics.Big_Numbers.Big_Integers;
      P : constant String := Wire.Field (Line, "program");
      Kind : constant String := Unquote (Wire.Field (P, "kind"));
      use Hegel.Recordings;
      function Read (Name : String) return String is (Decimal_Field (P, Name));
      A : constant String := Read ("lo");
      B : constant String := Read ("hi");
      Choice : constant Decimal_Recording := Replay_Decimal (Unquote (Wire.Field (Line, "blob")), A, B);
      X : constant String := To_String (Choice.Value);
      function Project return String is
         Y : Big_Integer;
      begin
         if Kind /= "affine" then return X; end if;
         Y := From_String (X) * From_String (Read ("scale")) + From_String (Read ("offset"));
         return Ada.Strings.Fixed.Trim (To_String (Y), Ada.Strings.Both);
      exception
         when Storage_Error => raise Unsupported;
      end Project;
      Value : constant String := Project;
   begin
      if Kind /= "integer" and Kind /= "affine" then raise Unsupported; end if;
      return "{""blob"":""" & To_String (Choice.Blob) & """,""event"":{""phase"":""final"","
        & """verdict"":""" & Replay_Verdict (P, Value) & """,""draws"":[" & Encoded (Value)
        & "],""choice_nodes"":[{""type"":""integer"",""value"":" & Encoded (X)
        & ",""was_forced"":false,""constraints"":{""min_value"":" & Encoded (A)
        & ",""max_value"":" & Encoded (B) & ",""weights"":null,""shrink_towards"":0}}]}}";
   end Replay;

   function Run (Line : String) return String is
      P : constant String := Wire.Field (Line, "program");
      Kind : constant String := Unquote (Wire.Field (P, "kind"));
      Seed : constant Seed_Type := Seed_Type (Parse (Wire.Field (Line, "seed")));
      Budget : constant Positive := Positive'Value (Wire.Field (Line, "budget", "10"));
      Lo : constant Number := Parse (Wire.Field (P, "lo", "0"));
      Hi : constant Number := Parse (Wire.Field (P, "hi", "0"));
      Even : constant Boolean := Wire.Field (P, "even_only") = "true";
      Suppress_Filter : constant Boolean := Wire.Field (P, "suppress_filter") = "true";
      R : Runner := Start (Seed, Budget);
      TC : Test_Case;
      Valid, Invalid : Natural := 0;
      Trace : Unbounded_String;
      function Finish (Result : String) return String is
        ("{""trace"":[" & To_String (Trace) & "],""result"":" & Result & "}");
      Sized : constant Boolean := Wire.Field (P, "sized") = "true";
      By_Total : constant Boolean := Kind = "counted-sum";
      Status : Hegel.Counted.Status;
      Failure : Unbounded_String;
      function Scalar_Run return String is
         use Ada.Numerics.Big_Numbers.Big_Integers;
         use Scalar_Windows;
         function Read (Name : String; Fallback : String := "") return Big_Integer is
            Text : constant String := Decimal_Field (P, Name);
         begin
            return From_String (if Text = "" then Fallback else Text);
         end Read;
         Scale : constant Big_Integer := (if Kind = "affine" then Read ("scale") else 1);
         Offset : constant Big_Integer := (if Kind = "affine" then Read ("offset") else 0);
         Divisor : constant Big_Integer := Read ("multiple_of", "1");
         Has_Lower : constant Boolean := Wire.Field (P, "fail_at") /= "";
         Has_Upper : constant Boolean := Wire.Field (P, "fail_through") /= "";
         Lower : constant Big_Integer := Read ("fail_at", "0");
         Upper : constant Big_Integer := Read ("fail_through", "0");
         package Convert is new Signed_Conversions (Number);
         function Project (Raw : Number) return Big_Integer is
           (Convert.To_Big_Integer (Raw) * Scale + Offset);
         function Display (Raw : Number) return String is
           (Encoded (Ada.Strings.Fixed.Trim (To_String (Project (Raw)), Ada.Strings.Both)));
         function Evaluate (Raw : Number) return Verdict is
            Y : constant Big_Integer := Project (Raw);
         begin
            if (Even and then Y rem 2 /= 0) or else Y rem Divisor /= 0 then return Reject; end if;
            if Has_Lower and then Y >= Lower and then (not Has_Upper or else Y <= Upper) then
               return Fail;
            end if;
            return Pass;
         end Evaluate;

         procedure Emit (Raw : Number; Result : Verdict; Phase : String; Accepted : Boolean := False) is
         begin
            if Length (Trace) > 0 then Append (Trace, ","); end if;
            Append (Trace, "{""draws"":[" & Display (Raw) & "],""choice_nodes"":" &
              (if Phase = "unreported" then "null" else "[" & Node (Lo, Hi, Raw) & "]") &
              ",""phase"":""" & Phase & """,""verdict"":""" &
              (case Result is when Reject => "reject", when Fail => "fail", when Pass => "pass") & """");
            if Phase = "shrink" then Append (Trace, ",""accepted"":" & Image (Accepted)); end if;
            Append (Trace, "}");
         end Emit;
         procedure Observe (Raw : Number; Result : Verdict; Accepted : Boolean) is
         begin
            Emit (Raw, Result, "shrink", Accepted);
         end Observe;
         Raw, Final : Number;
         Outcome : Verdict;
      begin
         if Lo > Hi or Divisor <= 0 or Wire.Field (P, "weights") /= ""
           or Wire.Field (P, "shrink_towards") /= ""
         then
            raise Unsupported;
         end if;
         while Valid < Budget loop
            TC := Next_Case (R);
            Raw := Draw_Integer (TC, Lo, Hi);
            Outcome := Evaluate (Raw);
            Emit (Raw, Outcome, "generate");
            case Outcome is
               when Pass => Valid := Valid + 1;
               when Reject =>
                  Invalid := Invalid + 1;
                  if Invalid >= 50 and Valid < 10 and not Suppress_Filter then
                     return Finish ("{""status"":""health_check"",""check"":""filter_too_much""}");
                  elsif Invalid > 458 + 100 * Valid then
                     if Valid = 0 then return Finish ("{""status"":""unsatisfiable""}"); end if;
                     exit;
                  end if;
               when Fail =>
                  for I in 1 .. 5 loop Emit (Raw, Fail, "unreported"); end loop;
                  Reduce (Lo, Hi, Raw, Evaluate'Access, Observe'Access, Final);
                  Emit (Final, Fail, "final");
                  return Finish ("{""status"":""fail"",""draws"":[" & Display (Final) &
                    "],""blob"":""" & To_String (Hegel.Recordings.Save_Integer (Final)) & """}");
            end case;
         end loop;
         return Finish ("{""status"":""pass""}");
      end Scalar_Run;

      procedure Counted
        (Count : Hegel.Counted.Size; Values : Hegel.Counted.Readings;
         Stage : Hegel.Counted.Phase; Outcome : Hegel.Counted.Verdict; Improved : Boolean)
      is
         use Hegel.Counted;
         N : constant Number := Number (Count);
         Cap : constant Number := (if Sized and N > 0 then Hi / N else Hi);
      begin
         if Length (Trace) > 0 then Append (Trace, ","); end if;
         Append (Trace, "{""draws"":[" & Image (N));
         for X of Values loop Append (Trace, "," & Image (Number (X))); end loop;
         Append (Trace, "],""choice_nodes"":");
         if Stage = Final then
            declare
               Saved : Hegel.Recordings.Small_Choices (1 .. Count + 1);
            begin
               Saved (1) := Count;
               Failure := To_Unbounded_String ("{""status"":""fail"",""draws"":[" & Image (N));
               for I in 1 .. Count loop
                  Saved (I + 1) := Values (I);
                  Append (Failure, "," & Image (Number (Values (I))));
               end loop;
               Append (Failure, "],""blob"":""" & To_String (Hegel.Recordings.Save_Small (Saved)) & """}");
            end;
         end if;
         if Stage = Unreported then
            Append (Trace, "null");
         else
            Append (Trace, "[" & Node (0, Hi, N));
            for X of Values loop Append (Trace, "," & Node (0, Cap, Number (X))); end loop;
            Append (Trace, "]");
         end if;
         if Stage = Shrink then Append (Trace, ",""accepted"":" & Image (Improved)); end if;
         Append (Trace, ",""phase"":""" &
                 (case Stage is when Generating => "generate", when Shrink => "shrink",
                  when Unreported => "unreported", when Final => "final") &
                 """,""verdict"":""" &
                 (case Outcome is when Pass => "pass", when Reject => "reject",
                  when Fail => "fail", when Interrupted => "interrupted") & """}");
      end Counted;
      function Dependent (T : Triple) return Boolean is
         Divisor : constant Number := Parse (Wire.Field (P, "multiple_of", "1"));
         Accepted : constant Boolean := Divisor > 0 and then T (3) rem Divisor = 0
           and then (not Even or T (3) rem 2 = 0);
         X : constant Number := T (1);
         Y : constant Number := T (2);
      begin
         if Divisor <= 0 then raise Unsupported; end if;
         if Length (Trace) > 0 then Append (Trace, ","); end if;
         Append (Trace, "{""draws"":[" & Image (X) & "," & Image (Y) & "," & Image (T (3))
           & "],""choice_nodes"":[" & Node (Lo, Hi, X) & "," & Node (Lo, Hi, Y) & ","
           & Node (Number'Min (X, Y), Number'Max (X, Y), T (3))
           & "],""phase"":""generate"",""verdict"":""" & (if Accepted then "pass" else "reject") & """}");
         return Accepted;
      end Dependent;
   begin
      if Kind = "integer" or Kind = "affine" then
         begin
            return Scalar_Run;
         exception
            when Storage_Error => raise Unsupported;
         end;
      end if;
      if Wire.Field (P, "fail_at") /= "" and Kind /= "counted" and not By_Total then
         raise Unsupported;
      end if;
      if Kind = "boolean" or Kind = "weighted" or Kind = "tuple" then
         Product_History (R, P, Budget, Trace);
         return Finish ("{""status"":""pass""}");
      elsif Kind = "counted" or By_Total then
         if By_Total and (Wire.Field (P, "shrink") not in "false" | "true" or Wire.Field (P, "fail_at") = "") then
            raise Unsupported;
         end if;
         if Lo /= 0 or Wire.Field (P, "weights") /= "" or Wire.Field (P, "shrink_towards") /= "" then
            raise Unsupported;
         end if;
         declare
            Through : constant Integer :=
              (if By_Total and Wire.Field (P, "fail_through") = "" then -1
               else Natural (Parse (Wire.Field (P, "fail_through", Wire.Field (P, "hi")))));
         begin
            Hegel.Counted.Run (Seed, Budget, Hegel.Counted.Size (Hi), Sized, Counted'Access,
                               Status, Positive (Parse (Wire.Field (P, "multiple_of", "1"))), Even, Suppress_Filter,
                               (if Wire.Field (P, "fail_at") = "" then -1 else Through),
                               Natural (Parse (Wire.Field (P, "fail_at", "0"))),
                               (if By_Total and Wire.Field (P, "shrink") = "true" then
                                   (if Wire.Field (P, "fail_at") = "1" then Hegel.Counted.Total_To_Unit
                                    else Hegel.Counted.Total_To_Empty)
                                elsif By_Total then Hegel.Counted.Total_Without_Shrinking
                                else Hegel.Counted.Count_Window));
         end;
         case Status is
            when Hegel.Counted.Failed => return Finish (To_String (Failure));
            when Hegel.Counted.Complete => return Finish ("{""status"":""pass""}");
            when Hegel.Counted.Too_Many_Filters =>
               return Finish ("{""status"":""health_check"",""check"":""filter_too_much""}");
            when Hegel.Counted.Unsatisfiable => return Finish ("{""status"":""unsatisfiable""}");
         end case;
      elsif Kind = "dependent" then
         declare
            Status : Termination;
         begin
            Generate (R, Lo, Hi, Budget, Dependent'Access, Status, Suppress_Filter);
            case Status is
               when Complete => return Finish ("{""status"":""pass""}");
               when Too_Many_Filters =>
                  return Finish ("{""status"":""health_check"",""check"":""filter_too_much""}");
               when Unsatisfiable => return Finish ("{""status"":""unsatisfiable""}");
            end case;
         end;
      end if;
      raise Unsupported;
   end Run;
begin
   while not End_Of_File loop
      declare
         Line : constant String := Request_Line;
      begin
         if Wire.Field (Line, "op") /= """replay""" then
            Put_Line (Run (Line));
         elsif Wire.Field (Wire.Field (Line, "program"), "kind") in """counted""" | """counted-sum""" then
            Put_Line (Counted_Event (Wire.Field (Line, "program"), Unquote (Wire.Field (Line, "blob"))));
         elsif Wire.Field (Wire.Field (Line, "program"), "kind") = """tuple""" then
            declare
               Trace : Unbounded_String;
               R : Runner := Start (0, 1);
               Blob : constant String := Unquote (Wire.Field (Line, "blob"));
            begin
               if Blob = "" then raise Invalid_Recording; end if;
               Product_History (R, Wire.Field (Line, "program"), 1, Trace, Blob);
               Put_Line (To_String (Trace));
            end;
         elsif Wire.Field (Wire.Field (Line, "program"), "kind") = """dependent""" then
            Put_Line (Replay_Dependent (Wire.Field (Line, "program"), Unquote (Wire.Field (Line, "blob")),
                                        Wire.Field (Line, "observe_rejection") = "true"));
         elsif Wire.Field (Wire.Field (Line, "program"), "kind") = """list""" then
            Put_Line (Replay_List_Event (Wire.Field (Line, "program"), Unquote (Wire.Field (Line, "blob"))));
         else
            Put_Line (Replay (Line));
         end if;
      exception
         when Unsupported | Constraint_Error | Invalid_Recording => Put_Line ("{""error"":""unsupported Ada program""}");
      end;
      Flush;
   end loop;
end Worker;
