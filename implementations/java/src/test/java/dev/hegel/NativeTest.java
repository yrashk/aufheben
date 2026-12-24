package dev.hegel;

import static org.junit.jupiter.api.Assertions.*;
import static dev.hegel.Generators.*;
import org.junit.jupiter.api.Test;
import java.math.BigInteger;
import com.google.gson.JsonParser;

class NativeTest {
    @Test void dependentPredicate() {
        var p = JsonParser.parseString("""
            {"kind":"dependent","lo":0,"hi":4,"multiple_of":2}
            """).getAsJsonObject();
        var trace = Check.run(p,0,11).getAsJsonArray("trace");
        assertEquals(17,trace.size());
        assertEquals("pass",trace.get(3).getAsJsonObject().get("verdict").getAsString());
        String blob = "AXicY2YAAi5GIMEMoRghFBMAAkUAKw==";
        p.addProperty("fail_at",2);
        assertEquals("fail",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        p.addProperty("fail_at",3);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
    }

    @Test void signedListPassOrder() {
        var p = JsonParser.parseString("""
            {"kind":"list","minimum":2,"maximum":2,"lo":-10,"hi":10,"multiple_of":2,
             "fail_at":1,"fail_through":4,"suppress_filter":true}
            """).getAsJsonObject();
        var trace = Check.run(p,3355328039777939958L,1).getAsJsonArray("trace");
        assertEquals("[[0,2]]",trace.get(13).getAsJsonObject().get("draws").toString());
        p.addProperty("lo",-15);
        p.addProperty("hi",15);
        p.addProperty("multiple_of",3);
        p.addProperty("fail_through",6);
        trace = Check.run(p,9L,3).getAsJsonArray("trace");
        assertEquals("[[-4,8]]",trace.get(39).getAsJsonObject().get("draws").toString());
    }

    @Test void signedListReprobesZero() {
        var p = JsonParser.parseString("""
            {"kind":"list","minimum":2,"maximum":2,"lo":-84,"hi":84,"multiple_of":3,
             "fail_at":37,"fail_through":79,"suppress_filter":true}
            """).getAsJsonObject();
        var run = Check.run(p,5868043997076834849L,31);
        var probe = run.getAsJsonArray("trace").get(67).getAsJsonObject();
        assertEquals("[[0,58]]",probe.get("draws").toString());
        assertEquals("reject",probe.get("verdict").getAsString());
        String blob = run.getAsJsonObject("result").get("blob").getAsString();
        assertEquals("fail",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        p.addProperty("fail_at",40);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
    }

    @Test void negativeWindowBetweenMultiples() {
        var p = JsonParser.parseString("""
            {"kind":"list","minimum":1,"maximum":3,"lo":-4,"hi":-1,"multiple_of":3,
             "fail_at":-5,"fail_through":-4}
            """).getAsJsonObject();
        var run = Check.run(p,0,10);
        p.remove("fail_at");
        p.remove("fail_through");
        assertEquals(Check.run(p,0,10),run);
        p.addProperty("fail_at",-6);
        p.addProperty("fail_through",-4);
        assertThrows(IllegalArgumentException.class, () -> Check.run(p,0,10));
        p.addProperty("fail_at",-5);
        p.addProperty("fail_through",-3);
        assertThrows(IllegalArgumentException.class, () -> Check.run(p,0,10));
    }

    @Test void filteredListBudget() {
        var p = JsonParser.parseString("""
            {"kind":"list","minimum":1,"maximum":2,"lo":-3,"hi":3,"multiple_of":2,"suppress_filter":true}
            """).getAsJsonObject();
        var trace = Check.run(p,0,11).getAsJsonArray("trace");
        assertEquals(20, trace.size());
        assertEquals("[[2,-3]]",trace.get(1).getAsJsonObject().get("draws").toString());
        assertEquals("reject",trace.get(1).getAsJsonObject().get("verdict").getAsString());
        p.remove("multiple_of");
        p.addProperty("even_only",true);
        assertEquals(trace,Check.run(p,0,11).getAsJsonArray("trace"));
        p.remove("even_only");
        assertEquals(11,Check.run(p,0,11).getAsJsonArray("trace").size());
    }

    @Test void countedSweepAfterInPlaceReduction() {
        var p = JsonParser.parseString("""
            {"kind":"counted","lo":0,"hi":4,"fail_at":3,"fail_through":3}
            """).getAsJsonObject();
        var trace = Check.run(p,0,1).getAsJsonArray("trace");
        assertEquals("[3,1,0,3]",trace.get(0).getAsJsonObject().get("draws").toString());
        assertEquals(42,trace.size());
        assertEquals("[3,0,0,0]",trace.get(41).getAsJsonObject().get("draws").toString());
    }

    @Test void countedCallbacks() {
        var calls = new java.util.ArrayList<Integer>();
        var report = Hegel.run(tc -> {
            calls.add(tc.choices.size());
            tc.drawCounted(11,false);
            throw new AssertionError();
        }, new Settings().seed(16).testCases(1));
        assertEquals(74,calls.size());
        assertEquals(BigInteger.ZERO,report.failures().getFirst().draws().get("draw_1"));
    }

    @Test void countedReplay() {
        java.util.function.Consumer<TestCase> body = tc -> {
            var xs=tc.drawCounted(6,true);
            tc.assume(xs.size()%3==0);
            if (!xs.isEmpty()) throw new AssertionError();
        };
        var failure=Hegel.run(body,new Settings().seed(55).testCases(32)).failures().getFirst();
        assertEquals(java.util.List.of(BigInteger.valueOf(3),BigInteger.ZERO,BigInteger.ZERO,BigInteger.ZERO),
            java.util.List.copyOf(failure.draws().values()));
        var replay=new Settings().reproduceFailure(failure.reproduceBlob().orElseThrow());
        assertEquals(failure.draws(),Hegel.run(body,replay).failures().getFirst().draws());
        assertThrows(DidNotReproduceException.class,() -> Hegel.run(tc -> tc.drawCounted(6,true),replay));
    }

    @Test void firstTotalAcrossCountBoundary() {
        var p = JsonParser.parseString("""
            {"kind":"counted-sum","lo":0,"hi":11,"shrink":false,"fail_at":1}
            """).getAsJsonObject();
        var run = Check.run(p,0,32);
        assertEquals(7,run.getAsJsonArray("trace").size());
        var blob = run.getAsJsonObject("result").get("blob").getAsString();
        assertEquals("AXicVcu5DQAwCARBY1nm679fkJaEC26ijdML6XO4IKDwwOAvpssCGfsAuA==",blob);
        p.addProperty("fail_at",122);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        assertEquals(32,Check.run(p,0,32).getAsJsonArray("trace").size());
    }

    @Test void firstTotalSurvivesFourConfirmations() {
        var p = JsonParser.parseString("""
            {"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}
            """).getAsJsonObject();
        var run = Check.run(p,275,1);
        assertEquals("[3,7,3,3]",run.getAsJsonObject("result").get("draws").toString());
        var trace = run.getAsJsonArray("trace");
        assertEquals(6,trace.size());
        for (int i=1;i<=4;i++)
            assertEquals("unreported",trace.get(i).getAsJsonObject().get("phase").getAsString());
        p.addProperty("sized",true);
        assertEquals("pass",Check.run(p,275,1).getAsJsonObject("result").get("status").getAsString());
        p.remove("shrink");
        assertThrows(IllegalArgumentException.class, () -> Check.run(p,275,1));
        p.addProperty("shrink",true);
        assertThrows(IllegalArgumentException.class, () -> Check.run(p,275,1));
        p.addProperty("sized",false);
        p.addProperty("fail_at",0);
        p.addProperty("multiple_of",13);
        assertEquals("[0]",Check.run(p,275,1).getAsJsonObject("result").get("draws").toString());
        p.remove("multiple_of");
        p.addProperty("fail_at",1);
        assertEquals("[1,1]",Check.run(p,38,1).getAsJsonObject("result").get("draws").toString());
        assertEquals("[1,1]",Check.run(p,275,1).getAsJsonObject("result").get("draws").toString());
    }

    @Test void countedSumSkipsLengthAndUnusedSuffix() {
        var p = JsonParser.parseString("""
            {"kind":"counted-sum","lo":0,"hi":8,"sized":true,"fail_at":7,"fail_through":7,"multiple_of":7}
            """).getAsJsonObject();
        var result = Check.replayProgram(p, "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg==");
        assertEquals("AXicY2YAAi5GIMEEoZghFAsAAkgALg==", result.get("blob").getAsString());
        assertEquals("[2,3,4]", result.getAsJsonObject("event").get("draws").toString());
        assertEquals("fail", result.getAsJsonObject("event").get("verdict").getAsString());
    }

    @Test void countedReplayUsesRecordedLength() {
        var p = JsonParser.parseString("""
            {"kind":"counted","lo":0,"hi":256,"sized":true,"fail_at":2}
            """).getAsJsonObject();
        // Count 2, then elements 1 and 128. The last element is exactly on the sized boundary.
        String blob = "AXicY2YAAi5GIMEEoRgZuJiAVAMDAANiAKk=";
        var result = Check.replayProgram(p,blob);
        assertEquals(blob,result.get("blob").getAsString());
        assertEquals("[2,1,128]",result.getAsJsonObject("event").get("draws").toString());
        p.addProperty("hi",255);
        assertThrows(DidNotReproduceException.class, () -> Check.replayProgram(p,blob));

        p.addProperty("hi",Integer.MAX_VALUE);
        p.addProperty("fail_at",3);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        p.addProperty("sized",false);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        // Both recordings exhaust the tape, including the one demanding Integer.MAX_VALUE elements.
        for (String truncated : new String[]{"AAIAAAAACgEAAAACAAoBAAAAAQ==","AAEAAAAACgQAAAD///9/"})
            assertThrows(DidNotReproduceException.class, () -> Check.replayProgram(p,truncated));
        assertThrows(IllegalArgumentException.class, () -> Check.run(p,42,1));
        assertThrows(InvalidArgument.class, () -> new TestCase(null,null).drawCounted(66,false));
    }

    @Test void monotoneAndDeterministic() {
        Hegel.test(tc -> {
            int k=0;
            for (int i=0;i<8;i++) k=2*k+(tc.draw(booleans()) ? 1 : 0);
            var low = weightedBooleans(k/256.);
            var high = weightedBooleans((k+1)/256.);
            var settings = new Settings().seed(k).testCases(16);
            var values = new java.util.ArrayDeque<Boolean>();
            Hegel.test(inner -> values.add(inner.draw(low)), settings);
            Hegel.test(inner -> {
                boolean a=values.remove(), b=inner.draw(high);
                assertFalse(a && !b);
            }, settings);
            assertTrue(values.isEmpty());
        }, new Settings().seed(42).testCases(128));
    }

    @Test void actualRustFailures() {
        // libhegel 0.53.8, seed 42, fail if any Boolean in a fixed tuple is true.
        for (int n : new int[]{1,32}) {
            String blob = n==1 ? "AAEAAAABAQ==" : "AXicpcEBDQAAAIIwaGL/lIZgH2DjAQzlAEI=";
            var settings = new Settings().reproduceFailure(blob);
            var result = Hegel.run(tc -> {
                boolean any=false;
                for (int i=0;i<n;i++) any |= tc.draw(booleans());
                if (any) throw new AssertionError("true");
            }, settings);
            assertEquals(RunStatus.FAILED, result.status());
            var failure = result.failures().getFirst();
            assertEquals(n, failure.draws().size());
            assertEquals(true, failure.draws().get("draw_"+n));
            assertEquals(blob, failure.reproduceBlob().orElseThrow());
            // DEFLATE streams can differ. Also verify newly encoded choices.
            var choices = new java.util.ArrayList<TestCase.Choice>();
            for (int i=0;i<n;i++) choices.add(new TestCase.Choice(.5,i==n-1,false));
            var decoded = new Tape(Tape.encode(choices));
            for (int i=0;i<n;i++) assertEquals(i==n-1, decoded.next(.5));
            decoded.finish();
            assertThrows(AssertionError.class,result::throwIfFailed);
        }
    }

    @Test void generatedIntegerTapes() {
        Hegel.test(tc -> {
            int bits = tc.draw(integers().min(1).max(1024));
            long distance = tc.draw(longs().min(0));
            BigInteger anchor = BigInteger.ONE.shiftLeft(bits);
            if (tc.draw(booleans())) anchor = anchor.negate();
            BigInteger lo = anchor.subtract(BigInteger.valueOf(distance));
            var gen = bigIntegers().min(lo).max(anchor);
            BigInteger value = tc.draw(gen);
            assertTrue(value.compareTo(lo)>=0 && value.compareTo(anchor)<=0);
            var tape = new Tape(Tape.encode(tc.choices));
            assertEquals(BigInteger.valueOf(bits), tape.integer(BigInteger.ONE, BigInteger.valueOf(1024)));
            assertEquals(BigInteger.valueOf(distance), tape.integer(BigInteger.ZERO,BigInteger.valueOf(Long.MAX_VALUE)));
            assertEquals(anchor.signum()<0, tape.next(.5));
            assertEquals(value, tape.integer(lo,anchor));
            tape.finish();
        },new Settings().seed(9).testCases(256));
    }

    @Test void listProperties() {
        Hegel.test(tc -> {
            int min = tc.draw(integers().min(0).max(4));
            int max = min + tc.draw(integers().min(0).max(6));
            long start = 1L<<53;
            var lists = lists(longs().min(start).max(start+2)).minSize(min).maxSize(max);
            var values = tc.draw(lists);
            assertTrue(values.size()>=min && values.size()<=max);
            assertTrue(values.stream().allMatch(x -> x>=start && x<=start+2));
            var tape = new Tape(Tape.encode(tc.choices));
            var replay = new TestCase(null,tape);
            assertEquals(min,replay.draw(integers().min(0).max(4)));
            assertEquals(max-min,replay.draw(integers().min(0).max(6)));
            assertEquals(values,replay.draw(lists));
            tape.finish();
        },new Settings().seed(32).testCases(128));
        assertThrows(IllegalArgumentException.class, () -> lists(integers()).minSize(2).maxSize(1));
        var impossible = lists(integers().min(0).max(0)).minSize(2).maxSize(2).unique();
        assertThrows(HealthCheckFailure.class, () ->
            Hegel.test(tc -> tc.draw(impossible),new Settings().seed(99)));
    }

    @Test void shrinkAndReplay() {
        Hegel.test(outer -> {
            int threshold = outer.draw(integers().min(1).max(30));
            int[] calls = {0};
            java.util.function.Consumer<TestCase> body = tc -> {
                calls[0]++;
                int x = tc.draw(integers().min(-255).max(255));
                tc.assume(x%2==0);
                if (x>=threshold) throw new AssertionError("even threshold");
            };
            var run = Hegel.run(body,new Settings().seed(threshold).testCases(128));
            assertEquals(RunStatus.FAILED,run.status());
            var first = run.failures().getFirst();
            assertEquals(threshold + threshold%2,first.draws().get("draw_1"));
            assertEquals(calls[0],run.statistics().total());
            var replay = Hegel.run(body,new Settings().reproduceFailure(first.reproduceBlob().orElseThrow()));
            assertEquals(first.draws(),replay.failures().getFirst().draws());
        },new Settings().seed(21).testCases(40));
    }

    @Test void unstableFailure() {
        int[] calls = {0};
        var report = Hegel.run(tc -> {
            tc.draw(integers());
            if (++calls[0]==1) throw new AssertionError();
        },new Settings().seed(1));
        assertEquals(RunErrorKind.FLAKY, report.errorKind().orElseThrow());
        assertThrows(FlakyTestException.class,report::throwIfFailed);
    }

    @Test void dependentBounds() {
        Hegel.test(tc -> {
            var source = bigIntegers().min(BigInteger.ONE.shiftLeft(63).subtract(BigInteger.TEN))
                .max(BigInteger.ONE.shiftLeft(63).add(BigInteger.TEN));
            var a = tc.draw(source);
            var b = tc.draw(source);
            var x = tc.draw(bigIntegers().min(a.min(b)).max(a.max(b)));
            assertTrue(a.min(b).compareTo(x)<=0 && x.compareTo(a.max(b))<=0);
        },new Settings().seed(42).testCases(128));
    }

    @Test void changedWideIntegerPredicate() {
        var p = JsonParser.parseString("""
            {"kind":"integer","lo":0,"hi":["integer","170141183460469231731687303715884105728"],
             "fail_at":1,"fail_through":1}
            """).getAsJsonObject();
        var blob = "AXicY2QAAi5BBgzQwAAAA3cAnQ==";
        var response = Check.replayProgram(p,blob);
        assertEquals(blob,response.get("blob").getAsString());
        var event = response.getAsJsonObject("event");
        assertEquals("pass",event.get("verdict").getAsString());
        assertEquals(p.get("hi"),event.getAsJsonArray("draws").get(0));
        assertThrows(IllegalArgumentException.class,()->Check.replayProgram(p,"AA=="));
        p.addProperty("multiple_of",3);
        assertThrows(DidNotReproduceException.class,()->Check.replayProgram(p,blob));
    }

    @Test void forcedListSlotsAreConsumedAndCanonicalized() {
        var gen = lists(integers().min(0).max(1)).minSize(1).maxSize(2);
        var yes = new TestCase.Choice(0.6,true,true);
        var no = new TestCase.Choice(0.6,false,true);
        var optional = new TestCase.Choice(0.6,true,false);
        var one = new TestCase.IntegerChoice(BigInteger.ZERO,BigInteger.ONE,BigInteger.ONE);
        var outside = new TestCase.IntegerChoice(BigInteger.ZERO,BigInteger.TWO,BigInteger.TWO);
        var expected = java.util.List.<TestCase.Node>of(yes,one,optional,one,no);
        var empty = new TestCase.Branch(new TestCase(null,null));
        for (var slot : java.util.List.<TestCase.Node>of(yes,no,outside,empty,
                new TestCase.ByteChoice(1,1,new byte[]{1}))) {
            for (boolean missing : new boolean[]{true,false}) {
                var fields = new java.util.ArrayList<>(expected);
                fields.set(0,slot);
                if (missing) fields.removeLast();
                else fields.set(4,slot);
                var tape = new Tape(Tape.encode(fields));
                var tc = new TestCase(null,tape);
                assertEquals(java.util.List.of(1,1),tc.draw(gen));
                tape.finish();
                assertEquals(expected,tc.choices);
            }
        }
        for (var bad : java.util.List.<java.util.List<TestCase.Node>>of(
                java.util.List.of(yes,one), java.util.List.of(yes,one,one),
                java.util.List.of(no), java.util.List.of(no,yes,no), java.util.List.of(no,outside,no))) {
            var tc = new TestCase(null,new Tape(Tape.encode(bad)));
            assertThrows(DidNotReproduceException.class,()->tc.draw(gen));
        }
    }

    @Test void listPriorityAndPassingReplay() {
        var gen = lists(integers().min(0).max(3)).minSize(3).maxSize(5);
        var calls = new java.util.ArrayList<java.util.List<Integer>>();
        Hegel.run(tc -> {
            var xs = tc.draw(gen);
            if (xs.stream().mapToInt(Integer::intValue).sum()>=9) throw new AssertionError(xs);
        }, new Settings().seed(1451900).testCases(3), (tc,phase,outcome,accepted) ->
            calls.add(tc.choices.stream().filter(TestCase.IntegerChoice.class::isInstance)
                .map(c -> ((TestCase.IntegerChoice)c).value().intValueExact()).toList()));
        assertEquals(198,calls.size());
        assertEquals(java.util.List.of(3,0,3),calls.get(131));
        assertEquals(java.util.List.of(1,1,1),calls.get(136));
        var p = JsonParser.parseString("""
            {"kind":"list","lo":0,"hi":3,"minimum":3,"maximum":5,"fail_at":10}
            """).getAsJsonObject();
        var event = Check.replayProgram(p,"AXicY2dgYGBkZOBiBNLMWBgMAAQZADk=").getAsJsonObject("event");
        assertEquals("pass",event.get("verdict").getAsString());
        assertEquals(7,event.getAsJsonArray("choice_nodes").size());
    }

    @Test void listSumWindowIncludesBothEndpoints() {
        var program = JsonParser.parseString("""
            {"kind":"list","lo":0,"hi":5,"minimum":2,"maximum":2,"fail_at":3,"fail_through":5}
            """).getAsJsonObject();
        var report = Check.run(program,15,12);
        var trace = report.getAsJsonArray("trace");
        assertEquals(24,trace.size());
        assertEquals("pass",trace.get(1).getAsJsonObject().get("verdict").getAsString()); // 2 + 4
        assertEquals("fail",trace.get(5).getAsJsonObject().get("verdict").getAsString()); // 0 + 5
        assertEquals("pass",trace.get(21).getAsJsonObject().get("verdict").getAsString()); // 3 + 3
        var result = report.getAsJsonObject("result");
        assertEquals("[[0,3]]",result.get("draws").toString());
        var blob = result.get("blob").getAsString();
        assertEquals("fail",Check.replayProgram(program,blob).getAsJsonObject("event").get("verdict").getAsString());
        program.addProperty("fail_at",1);
        program.addProperty("fail_through",2);
        assertEquals("pass",Check.replayProgram(program,blob).getAsJsonObject("event").get("verdict").getAsString());
    }

    @Test void sortingAPairDoesNotPromoteDeletionProbes() {
        var gen = lists(integers().min(0).max(9)).minSize(2).maxSize(2);
        var calls = new java.util.ArrayList<java.util.List<Integer>>();
        var report = Hegel.run(tc -> {
            var xs = tc.draw(gen);
            if (xs.getFirst()+xs.getLast()>=7) throw new AssertionError(xs);
        }, new Settings().seed(8802065995614469676L).testCases(3), (tc,phase,outcome,accepted) -> {
            if (calls.size()==34 || calls.size()==35) {
                assertEquals(CaseOutcome.OVERRUN,outcome);
                assertFalse(accepted);
            }
            calls.add(tc.choices.stream().map(c -> ((TestCase.IntegerChoice)c).value().intValueExact()).toList());
        });
        assertEquals(37,calls.size());
        assertEquals(java.util.List.of(0,1),calls.get(33));
        assertEquals(java.util.List.of(7),calls.get(34));
        assertEquals(java.util.List.of(7),calls.get(35));
        assertEquals(java.util.List.of(0,7),report.failures().getFirst().draws().get("draw_1"));
    }

    @Test void repeatedRequiredChoices() {
        var gen = lists(integers().min(0).max(2)).minSize(3).maxSize(4);
        for (int threshold : new int[]{1,2}) {
            var events = new java.util.ArrayList<CaseOutcome>();
            var result = Hegel.run(tc -> {
                var xs = tc.draw(gen);
                if (xs.stream().mapToInt(Integer::intValue).sum()>=threshold) throw new AssertionError(xs);
            }, new Settings().seed(1451875).testCases(1), (tc,phase,outcome,accepted) -> {
                if (events.size()>=36 && events.size()<39) {
                    assertEquals("shrink",phase);
                    assertEquals(CaseOutcome.OVERRUN,outcome);
                    assertFalse(accepted);
                    assertTrue(tc.draws.isEmpty());
                    assertEquals(5,tc.choices.size());
                    assertEquals(2,((TestCase.IntegerChoice)tc.choices.get(3)).value().intValueExact());
                }
                events.add(outcome);
            });
            assertEquals(threshold==1 ? 58 : 63,events.size());
            assertEquals(java.util.List.of(0,0,threshold),result.failures().getFirst().draws().get("draw_1"));
        }
    }

    @Test void interruptedList() {
        var gen = lists(integers().min(0).max(5)).maxSize(2);
        var events = new java.util.ArrayList<CaseOutcome>();
        var result = Hegel.run(tc -> {
            var xs = tc.draw(gen);
            if (xs.stream().mapToInt(Integer::intValue).sum()>=5) throw new AssertionError(xs);
        }, new Settings().seed(2321797716842530843L).testCases(32), (tc,phase,outcome,accepted) -> {
            if (events.size()==15) {
                assertEquals("shrink",phase);
                assertEquals(CaseOutcome.OVERRUN,outcome);
                assertTrue(tc.draws.isEmpty());
                assertFalse(accepted);
                assertEquals(4,tc.choices.size());
            }
            events.add(outcome);
        });
        assertEquals(46,events.size());
        assertEquals(events.size(),result.statistics().total());
        assertEquals(java.util.Collections.frequency(events,CaseOutcome.OVERRUN),
                     result.statistics().overrun());
        var failure = result.failures().getFirst();
        assertEquals(java.util.List.of(5),failure.draws().get("draw_1"));
        assertEquals("AAMAAAABAQAKAQAAAAUBAA==",failure.reproduceBlob().orElseThrow());
    }

    @Test void generatedListFailures() {
        for (int minimum : new int[]{0,2}) generatedListFailures(minimum);
    }

    private void generatedListFailures(int minimum) {
        Hegel.test(outer -> {
            int hi = outer.draw(integers().min(2).max(20));
            int threshold = hi + outer.draw(integers().min(1).max(hi/2));
            var gen = lists(integers().min(0).max(hi)).minSize(minimum).maxSize(2);
            java.util.function.Consumer<TestCase> body = tc -> {
                var xs = tc.draw(gen);
                if (xs.stream().mapToInt(Integer::intValue).sum()>=threshold) throw new AssertionError(xs);
            };
            var report = Hegel.run(body,new Settings().seed(hi).testCases(256));
            assertEquals(RunStatus.FAILED,report.status());
            var failure = report.failures().getFirst();
            assertEquals(java.util.List.of(threshold-hi,hi),failure.draws().get("draw_1"));
            var settings = new Settings().reproduceFailure(failure.reproduceBlob().orElseThrow());
            var replay = Hegel.run(body,settings);
            assertEquals(failure.draws(),replay.failures().getFirst().draws());
            assertThrows(DidNotReproduceException.class, () -> Hegel.test(tc -> tc.draw(gen),settings));
        },new Settings().seed(52).testCases(32));
    }

    @Test void filteredAndDependentCollections() {
        var gen = integers().min(0).max(12).filter(n -> n%3!=0).flatMap(n ->
            lists(booleans()).minSize(n).maxSize(n));
        var result = Hegel.test(tc -> {
            var flags = tc.draw(gen);
            assertNotEquals(0,flags.size()%3);
            assertTrue(flags.size()<=12);
            int attempts = tc.choices.size()-flags.size();
            assertTrue(attempts>=1 && attempts<=3);
            var last = (TestCase.IntegerChoice)tc.choices.get(attempts-1);
            assertEquals(flags.size(),last.value().intValueExact());
        },new Settings().seed(7).testCases(100));
        assertEquals(100,result.statistics().valid());
        assertTrue(result.statistics().invalid()>0);
    }

    @Test void exhaustedFilter() {
        var gen = integers().min(1).max(1).filter(x -> x%2==0);
        var settings = new Settings().seed(0).testCases(1)
            .suppressHealthCheck(HealthCheck.FILTER_TOO_MUCH);
        var result = Hegel.run(tc -> tc.draw(gen),settings,(tc,phase,status,accepted) -> {
            assertEquals(3,tc.choices.size());
            assertTrue(tc.draws.isEmpty());
            assertEquals(CaseOutcome.INVALID,status);
        });
        assertEquals(459,result.statistics().invalid());
        assertThrows(UnsatisfiableException.class,result::throwIfFailed);
    }

    @Test void nestedLimits() {
        var field = oneOf(booleans(),sampledFrom("red","green"));
        var shortList = lists(field).maxSize(1);
        var longList = lists(field).minSize(2).maxSize(4);
        var rows = lists(tuples(shortList,longList)).minSize(1).maxSize(4);
        assertEquals(shortList.label(),longList.label());
        Hegel.test(tc -> {
            for (var pair : tc.draw(rows)) {
                assertTrue(pair.value1().size()<=1);
                assertTrue(pair.value2().size()>=2 && pair.value2().size()<=4);
                for (Object x : pair.value2())
                    assertTrue(x instanceof Boolean || x.equals("red") || x.equals("green"));
            }
        },new Settings().seed(42).testCases(160));
    }

    @Test void selectionAndTupleLabels() {
        long ints = Label.of("hegel.integers");
        assertEquals(Label.SAMPLED_FROM,sampledFrom(1,2).label());
        assertEquals(Label.of("hegel.just"),just(1).label());
        assertEquals(Label.combine(Label.ONE_OF,ints,ints),oneOf(integers(),integers()).label());
        assertEquals(Label.combine(Label.TUPLE,ints,Label.of("hegel.booleans")),
                     tuples(integers(),booleans()).label());
        assertThrows(IllegalArgumentException.class, () -> sampledFrom(java.util.List.of()));
        assertThrows(IllegalArgumentException.class, () -> oneOf());
        var report = Hegel.test(tc -> {
            var row = tc.draw(tuples(just(4),just("x"),nulls()));
            assertEquals(4,row.value1());
            assertEquals("x",row.value2());
            assertNull(row.value3());
            assertTrue(tc.choices.isEmpty());
        },new Settings().seed(41));
        assertEquals(1,report.statistics().total());
    }

    @Test void finitePopulations() {
        var pool = java.util.List.of("a","a","c");
        Hegel.test(tc -> {
            var shuffled = tc.draw(permutations(pool));
            assertEquals(pool,shuffled.stream().sorted().toList());
            var sample = tc.draw(samples(pool).withoutReplacement().minSize(3));
            assertEquals(pool,sample.stream().sorted().toList());
            var ordered = tc.draw(subsequences(pool));
            assertEquals(ordered,ordered.stream().sorted().toList());
            var unique = tc.draw(lists(integers().min(0).max(2)).unique().maxSize(5));
            assertEquals(unique.size(),new java.util.HashSet<>(unique).size());
            var set = tc.draw(sets(integers().min(0).max(2)).maxSize(5));
            assertTrue(java.util.Set.of(0,1,2).containsAll(set));
        },new Settings().seed(11).testCases(120));
        assertThrows(IllegalArgumentException.class, () -> subsequences(pool).minSize(4));
        assertThrows(IllegalArgumentException.class, () -> samples(pool).minSize(4).withoutReplacement());
    }

    @Test void mapRetriesDuplicateKeys() {
        // Original Java JNA frontend d5c3c738, libhegel 0.53.8.
        var gen = maps(sampledFrom("a","b"),booleans()).minSize(2).maxSize(2);
        var results = new java.util.ArrayList<java.util.Map<String,Boolean>>();
        var run = Hegel.test(tc -> results.add(tc.draw(gen)),new Settings().seed(42).testCases(2));
        assertEquals(2,run.statistics().invalid());
        assertEquals(java.util.List.of(java.util.Map.of("b",false,"a",true),
                                      java.util.Map.of("a",false,"b",false)),results);
    }

    @Test void integerControls() {
        assertFalse(Check.same(JsonParser.parseString("[9007199254740992]"),
                               JsonParser.parseString("[9007199254740993]")));
        assertThrows(IllegalArgumentException.class, () -> integers().min(2).max(1));
        String blob = "AAEAAAAACgEAAAAN";
        var tape = new Tape(blob);
        new Tape(blob).finish();
        assertTrue(new Tape("AAEAAAABAg==").next(.5));
        assertThrows(DidNotReproduceException.class, () -> new Tape("AAIAAAABAf8B").finish());
        new Tape("AAEAAAAACgIAAAANAA==").finish();
        assertThrows(DidNotReproduceException.class, () -> new Tape(blob).next(.5));
        assertThrows(DidNotReproduceException.class, () -> tape.integer(BigInteger.ZERO, BigInteger.TEN));
        assertEquals(BigInteger.valueOf(13),
            new Tape("AAEAAAAACgIAAAANAA==").integer(BigInteger.ZERO,BigInteger.valueOf(15)));
        assertEquals(blob,Tape.encode(java.util.List.of(new TestCase.IntegerChoice(
            BigInteger.ZERO,BigInteger.valueOf(15),BigInteger.valueOf(13)))));
    }

    @Test void controls() {
        for (double p : new double[]{Double.NaN,-.01,1.01})
            assertThrows(IllegalArgumentException.class, () -> weightedBooleans(p));
        for (String blob : new String[]{"AAEAAAABAA==", "AAEAAAABAQ==", "AAEAAAABAg=="})
            assertThrows(DidNotReproduceException.class, () ->
                Hegel.test(tc -> tc.draw(booleans(0)),new Settings().reproduceFailure(blob)));
        assertThrows(IllegalArgumentException.class, () -> new Tape("AQID"));
        assertThrows(HealthCheckFailure.class, () ->
            Hegel.test(tc -> tc.draw(booleans(0).filter(b -> b)),new Settings().seed(1)));
        Hegel.test(tc -> assertTrue(tc.draw(booleans(0).map(x -> !x))),new Settings().seed(0));
    }

    @Test void filteredTransferPreservesRejectedProbes() {
        var p = JsonParser.parseString("""
            {"kind":"list","lo":0,"hi":7,"minimum":2,"maximum":4,
             "multiple_of":3,"fail_at":9,"fail_through":9}
            """).getAsJsonObject();
        var exact = Check.run(p,0,10);
        p.addProperty("fail_at",7);
        p.addProperty("fail_through",11);
        var wider = Check.run(p,0,10);
        assertEquals(exact, wider);
        var result = wider.getAsJsonObject("result");
        assertEquals("[[2,7]]",result.get("draws").toString());
        var blob = result.get("blob").getAsString();
        assertEquals("fail",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
        p.addProperty("fail_at",10);
        assertEquals("pass",Check.replayProgram(p,blob).getAsJsonObject("event").get("verdict").getAsString());
    }
}
