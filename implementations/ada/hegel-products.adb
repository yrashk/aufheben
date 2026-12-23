with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
package body Hegel.Products is
   use Ada.Strings.Unbounded;
   use type Seed_Type;

   type Span is record
      First : Positive;
      Width : Natural;
   end record;
   package Ranges is new Ada.Containers.Vectors (Positive, Span);
   type Group is record
      Name : Unbounded_String;
      Slots : Ranges.Vector;
   end record;
   package Groups is new Ada.Containers.Vectors (Positive, Group);

   --  Group by shape in order of first occurrence. Do not include
   --  constraints in the label: constraints are tested after selection.
   function Compile (Layout : String; Fields : Sites) return Groups.Vector is
      Labels, Active : Groups.Vector;
      At_Char : Positive := Layout'First;
      At_Slot : Positive := 1;

      procedure Add (Name : String; S : Span) is
      begin
         for I in 1 .. Labels.Last_Index loop
            if Labels (I).Name = Name then
               Labels (I).Slots.Append (S);
               return;
            end if;
         end loop;
         Labels.Append (Group'(To_Unbounded_String (Name), Ranges.Empty_Vector));
         Labels (Labels.Last_Index).Slots.Append (S);
      end Add;

      procedure Read_Part (Depth : Natural) is
         Start : constant Positive := At_Char;
         First : constant Positive := At_Slot;
         Stop, Level, Count : Natural := 0;
      begin
         if Depth > 32 then raise Constraint_Error; end if;
         if Layout (At_Char) in '?' | '#' | '@' then
            if Fields (At_Slot).Is_Flag /= (Layout (At_Char) = '?') then
               raise Constraint_Error;
            end if;
            if Fields (At_Slot).Is_Flag then
               Add ("boolean", (At_Slot, 1));
               Add ("raw.bool", (At_Slot, 1));
            else
               --  Map is an outer generator span sharing the raw integer slot.
               if Layout (At_Char) = '@' then Add ("affine", (At_Slot, 1)); end if;
               Add ("integer", (At_Slot, 1));
               Add ("raw.int", (At_Slot, 1));
            end if;
            At_Slot := At_Slot + 1;
            At_Char := At_Char + 1;
            return;
         end if;
         if Layout (At_Char) /= '[' then raise Constraint_Error; end if;
         for I in At_Char .. Layout'Last loop
            case Layout (I) is
               when '[' => Level := Level+1;
               when ']' => Level := Level-1;
               when '?' | '#' | '@' => Count := Count+1;
               when others => null;
            end case;
            Stop := I;
            exit when Level = 0;
         end loop;
         Add (Layout (Start .. Stop), (First, Count));
         At_Char := At_Char+1;
         while At_Char < Stop loop
            Read_Part (Depth+1);
            exit when At_Char = Stop;
            if Layout (At_Char) /= ',' then raise Constraint_Error; end if;
            At_Char := At_Char+1;
         end loop;
         if Level /= 0 or At_Char /= Stop then raise Constraint_Error; end if;
         At_Char := Stop+1;
      end Read_Part;
   begin
      Read_Part (0);
      if At_Char /= Layout'Last+1 or At_Slot /= Fields'Length+1 then raise Constraint_Error; end if;
      for G of Labels loop
         if G.Slots.Last_Index >= 2 then Active.Append (G); end if;
      end loop;
      return Active;
   end Compile;

   procedure Generate_Product
     (R : in out Runner; Layout : String; Spec : Sites; Budget : Positive;
      Visit : not null access procedure (Values : Choices))
   is
      subtype Tape is Choices (1 .. Spec'Length);
      package History is new Ada.Containers.Vectors (Positive, Tape);
      Fields : constant Sites (1 .. Spec'Length) := Spec;
      Active : constant Groups.Vector := Compile (Layout, Fields);
      Seen : History.Vector;
      Source : Tape;
      TC : Test_Case;

      procedure Emit (T : Tape) is
      begin
         Seen.Append (T);
         Visit (T);
      end Emit;

      procedure Propose is
         Which : constant Positive := Index_Of (R.S, Active.Last_Index)+1;
         G : Group renames Active (Which);
         N : constant Positive := G.Slots.Last_Index;
         I : constant Positive := Index_Of (R.S, N)+1;
         J : Positive := Index_Of (R.S, N-1)+1;
         Left, Right, From, Dest : Span;
         Trial : Tape := Source;
      begin
         if J >= I then J := J+1; end if;
         Left := G.Slots (Positive'Min (I, J));
         Right := G.Slots (Positive'Max (I, J));
         if Left.Width = 0 or else Fields (Left.First) /= Fields (Right.First) then
            return;
         end if;
         if Word (R.S) >= 2**63 then
            From := Left;
            Dest := Right;
         else
            From := Right;
            Dest := Left;
         end if;
         Trial (Dest.First .. Dest.First+Dest.Width-1) :=
           Source (From.First .. From.First+From.Width-1);
         --  Suppression is on the proposed tape. Only the subsequent
         --  callback restores destination constraints inside a copied tuple.
         if Seen.Contains (Trial) then return; end if;
         TC := Next_Case (R);
         for K in Trial'Range loop
            declare
               F : Site renames Fields (K);
            begin
               if F.Is_Flag then
                  if F.P = 0.0 then Trial (K) := 0;
                  elsif F.P = 1.0 then Trial (K) := 1;
                  end if;
               elsif Trial (K) not in F.Lo .. F.Hi then
                  --  First non-simple choice around the clamped shrink target.
                  Trial (K) := Number'Max (F.Lo, Number'Min (0, F.Hi));
                  if Trial (K) < F.Hi then Trial (K) := Trial (K)+1;
                  elsif Trial (K) > F.Lo then Trial (K) := Trial (K)-1;
                  end if;
               end if;
            end;
         end loop;
         Emit (Trial);
      end Propose;
   begin
      while Seen.Last_Index < Budget loop
         TC := Next_Case (R);
         for I in Source'Range loop
            if Fields (I).Is_Flag then
               Source (I) := Boolean'Pos (Draw_Boolean (TC, Fields (I).P));
            else
               Source (I) := Draw_Integer (TC, Fields (I).Lo, Fields (I).Hi);
            end if;
         end loop;
         Emit (Source);
         exit when Spec'Length = 0;
         if Seen.Last_Index >= 10 and not Active.Is_Empty then
            for I in 1 .. 5 loop
               exit when Seen.Last_Index >= Budget;
               Propose;
            end loop;
         end if;
      end loop;
   end Generate_Product;

   procedure Generate
     (R : in out Runner; Layout : String; P : Probabilities; Budget : Positive;
      Visit : not null access procedure (Values : Flags))
   is
      Spec : Sites (P'Range);
      procedure Project (Values : Choices) is
         T : Flags (Values'Range);
      begin
         for I in T'Range loop T (I) := Values (I) = 1; end loop;
         Visit (T);
      end Project;
   begin
      for I in P'Range loop Spec (I) := (True, P (I)); end loop;
      Generate_Product (R, Layout, Spec, Budget, Project'Access);
   end Generate;
end Hegel.Products;
