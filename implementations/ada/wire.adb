package body Wire is
   use Hegel;

   function Unquote (Value : String) return String is
   begin
      if Value (Value'First) /= '"' or Value (Value'Last) /= '"' then
         raise Constraint_Error;
      end if;
      return Value (Value'First+1 .. Value'Last-1);
   end Unquote;

   --  Walk a protocol object at one level, skipping nested values without
   --  interpreting any of their numbers as binary floating point.
   function Field (Source, Key : String; Fallback : String := "") return String is
      I : Positive := Source'First;
      A, B, First : Positive;
      Depth : Natural;
      procedure Space is
      begin
         while I <= Source'Last and then Source (I) <= ' ' loop I := I+1; end loop;
      end Space;
      procedure Skip_Text is
      begin
         if Source (I) /= '"' then raise Constraint_Error; end if;
         I := I+1;
         while Source (I) /= '"' loop
            if Source (I) = '\' then I := I+1; end if;
            I := I+1;
         end loop;
         I := I+1;
      end Skip_Text;
   begin
      Space;
      if Source (I) /= '{' then raise Constraint_Error; end if;
      loop
         I := I+1;
         Space;
         exit when Source (I) = '}';
         A := I+1;
         Skip_Text;
         B := I-2;
         Space;
         if Source (I) /= ':' then raise Constraint_Error; end if;
         I := I+1;
         Space;
         First := I;
         Depth := 0;
         loop
            exit when Depth = 0 and then Source (I) in ',' | '}';
            case Source (I) is
               when '"' => Skip_Text;
               when '{' | '[' => Depth := Depth+1; I := I+1;
               when '}' | ']' => Depth := Depth-1; I := I+1;
               when others => I := I+1;
            end case;
         end loop;
         if Source (A .. B) = Key then
            B := I-1;
            while Source (B) <= ' ' loop B := B-1; end loop;
            return Source (First .. B);
         end if;
         exit when Source (I) = '}';
      end loop;
      return Fallback;
   end Field;

   --  Split both tuple generators and bounds. Match subtrees before
   --  descending so commas and braces inside children stay local.
   procedure For_Each_Part
     (Parts : String; Visit : not null access procedure (Part : String)) is
      I : Positive := Parts'First;
      First : Positive;
      Depth : Natural := 0;
      Quoted : Boolean := False;
      procedure Space is
      begin
         while I <= Parts'Last and then Parts (I) <= ' ' loop I := I+1; end loop;
      end Space;
   begin
      if Parts (I) /= '[' then raise Constraint_Error; end if;
      I := I+1;
      Space;
      if Parts (I) = ']' then return; end if;
      loop
         if Parts (I) in ',' | ']' then raise Constraint_Error; end if;
         First := I;
         loop
            exit when not Quoted and Depth = 0 and Parts (I) in ',' | ']';
            if Parts (I) = '"' then
               Quoted := not Quoted;
            elsif Quoted then
               if Parts (I) = '\' then I := I+1; end if;
            elsif Parts (I) in '{' | '[' then
               Depth := Depth+1;
            elsif Parts (I) in '}' | ']' then
               Depth := Depth-1;
            end if;
            I := I+1;
         end loop;
         declare
            Last : Positive := I-1;
         begin
            while Parts (Last) <= ' ' loop Last := Last-1; end loop;
            Visit (Parts (First .. Last));
         end;
         Space;
         exit when Parts (I) = ']';
         if Parts (I) /= ',' then raise Constraint_Error; end if;
         I := I+1;
         Space;
      end loop;
   end For_Each_Part;

   function Parse (Value : String) return Number is
      I : Positive := Value'First;
      J : Positive := Value'Last;
   begin
      if Value (I) = '[' then
         while Value (I) /= ',' loop I := I+1; end loop;
         while Value (I) /= '"' loop I := I+1; end loop;
         while Value (J) /= '"' loop J := J-1; end loop;
         return Number'Value (Value (I+1 .. J-1));
      end if;
      return Number'Value (Value);
   end Parse;

   function Image (X : Number) return String is
      Raw : constant String := X'Image;
      Text : constant String := Raw ((if X < 0 then 1 else 2) .. Raw'Last);
   begin
      return (if X <= -2**63 or X >= 2**63 then "[""integer"",""" & Text & """]" else Text);
   end Image;
   function Image (X : Boolean) return String is (if X then "true" else "false");
end Wire;
