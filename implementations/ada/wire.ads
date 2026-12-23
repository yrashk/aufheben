with Hegel;
package Wire is
   function Field (Source, Key : String; Fallback : String := "") return String;
   function Unquote (Value : String) return String;
   function Parse (Value : String) return Hegel.Number;
   function Image (X : Hegel.Number) return String;
   function Image (X : Boolean) return String;
end Wire;
