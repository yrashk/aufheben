package dev.hegel;

import static dev.hegel.Generators.ipAddresses;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;

class AddressTest {
    @Test void endpointReplays() {
        endpoint(ipAddresses().v4(), "AXicY2YAAi5GIMEIocQhFAMAAtUAPQ==", "255.255.255.255");
        endpoint(ipAddresses().v6(), "AXicY2YAAi5GIMEIoYQYuASA1H9UwAgAjZsPOQ==",
                 "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff");
    }

    private static void endpoint(PrintableGenerator<String> gen, String blob, String expected) {
        var result = Hegel.run(tc -> {
            tc.draw(gen);
            throw new AssertionError("endpoint");
        },new Settings().reproduceFailure(blob));
        assertEquals(RunStatus.FAILED,result.status());
        assertEquals(expected,result.failures().getFirst().draws().get("draw_1"));
        assertEquals(blob,result.failures().getFirst().reproduceBlob().orElseThrow());
    }

    @Test void mixedAddressReplay() {
        Hegel.test(tc -> {
            String ip = tc.draw(ipAddresses());
            var family = (TestCase.IntegerChoice)tc.choices.getFirst();
            assertEquals(family.value().signum()==0,ip.contains("."));
            var tape = new Tape(Tape.encode(tc.choices));
            var replay = new TestCase(null,tape);
            assertEquals(ip,replay.draw(ipAddresses()));
            tape.finish();
            assertEquals(tc.choices,replay.choices);
        },new Settings().seed(42).testCases(512));
    }
}
