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
   --  probabilities in the label: constraints are tested after selection.
   function Compile (Layout : String; Size : Natural) return Groups.Vector is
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
         if Layout (At_Char) = '?' then
            Add ("boolean", (At_Slot, 1));
            Add ("raw.bool", (At_Slot, 1));
            At_Slot := At_Slot + 1;
            At_Char := At_Char + 1;
            return;
         end if;
         if Layout (At_Char) /= '[' then raise Constraint_Error; end if;
         for I in At_Char .. Layout'Last loop
            case Layout (I) is
               when '[' => Level := Level+1;
               when ']' => Level := Level-1;
               when '?' => Count := Count+1;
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
      if At_Char /= Layout'Last+1 or At_Slot /= Size+1 then raise Constraint_Error; end if;
      for G of Labels loop
         if G.Slots.Last_Index >= 2 then Active.Append (G); end if;
      end loop;
      return Active;
   end Compile;

   procedure Generate
     (R : in out Runner; Layout : String; P : Probabilities; Budget : Positive;
      Visit : not null access procedure (Values : Flags))
   is
      subtype Tape is Flags (1 .. P'Length);
      package History is new Ada.Containers.Vectors (Positive, Tape);
      Weights : constant Probabilities (1 .. P'Length) := P;
      Active : constant Groups.Vector := Compile (Layout, P'Length);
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
         if Left.Width = 0 or else Weights (Left.First) /= Weights (Right.First) then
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
         --  callback restores forced sites inside a copied tuple.
         if Seen.Contains (Trial) then return; end if;
         TC := Next_Case (R);
         for K in Trial'Range loop
            if Weights (K) = 0.0 then Trial (K) := False;
            elsif Weights (K) = 1.0 then Trial (K) := True;
            end if;
         end loop;
         Emit (Trial);
      end Propose;
   begin
      while Seen.Last_Index < Budget loop
         TC := Next_Case (R);
         for I in Source'Range loop
            Source (I) := Draw_Boolean (TC, Weights (I));
         end loop;
         Emit (Source);
         exit when P'Length = 0;
         if Seen.Last_Index >= 10 and not Active.Is_Empty then
            for I in 1 .. 5 loop
               exit when Seen.Last_Index >= Budget;
               Propose;
            end loop;
         end if;
      end loop;
   end Generate;
end Hegel.Products;
