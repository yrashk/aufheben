package dev.hegel;

/** Minimal value printer with rollback for discarded filter attempts. */
public final class PrettyPrinter {
    private final StringBuilder output;

    PrettyPrinter(boolean printing) { output = printing ? new StringBuilder() : null; }
    public static PrettyPrinter noop() { return new PrettyPrinter(false); }
    public boolean shouldPrint() { return output != null; }
    public void separator() { text(", "); }
    public void text(String value) { if (shouldPrint()) output.append(value); }
    public void repr(Object value) {
        if (!shouldPrint()) return;
        if (value instanceof byte[] bytes) {
            output.append("new byte[] {");
            for (int i=0; i<bytes.length; i++) {
                if (i>0) separator();
                output.append(bytes[i]);
            }
            output.append('}');
        } else output.append(value);
    }
    public void beginGroup(String open) { text(open); }
    public void endGroup(String close) { text(close); }
    public String toString() { return shouldPrint() ? output.toString() : ""; }
    public Speculation speculate() { return new Speculation(); }
    public final class Speculation implements AutoCloseable {
        private final int mark = shouldPrint() ? output.length() : 0;
        private boolean committed;
        public void commit() { committed = true; }
        public void abort() { committed = false; }
        public void close() { if (!committed && shouldPrint()) output.setLength(mark); }
    }
}
