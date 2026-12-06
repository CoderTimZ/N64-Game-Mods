// Mario Golf tests, run by the test build of the plugin (dub build -c mg64-test). See test/driver.d.
//
//   .\test\run-tests.ps1 -Game mg64 -Tests makeTeeState                     # once, to make the state the others load
//   .\test\run-tests.ps1 -Game mg64 -Tests expandMeetArea,improveMaple      # (test\mg64-config.json: both options on)
//   .\test\run-tests.ps1 -Game mg64 -Tests expandMeetArea,improveMaple -Config test\mg64-config-plain.json
module me.timz.n64.mg64test;

version (TestDriver):

import me.timz.n64.mariogolf;
import me.timz.n64.game;
import me.timz.n64.testdriver;
import std.algorithm;
import std.array;
import std.conv;
import std.format;
import std.range;
import std.string;

// The state the tests start from, in the test emulator's folder: Toad Tournament (one player, Plum, clubs 0 to 13),
// hole 1, the first shot with the driver, before the swing (made from boot by makeTeeState)
enum STATE_TEE = "TestStates/mg64-tee.st";

// From boot to STATE_TEE: the title, the main menu, one player, Plum, Toad Tournament
enum TO_TEE = "wait400 START wait60 START wait60 START wait90 A wait60 A wait60 A wait60 A wait60 A wait60 A wait300";

// A full swing: start, the power, the impact (each press is held for 10 frames, then 30 without it)
enum SWING = "A wait20 A wait15 A wait400";

class TestMarioGolf64 : MarioGolf64 {
    TestDriver driver;
    alias d = driver;

    this(string name, string hash) {
        super(name, hash);
    }

    Test[] tests() {
        return [
            Test("makeTeeState", &makeTeeState),
            Test("expandMeetArea", &testExpandMeetArea),
            Test("improveMaple", &testImproveMaple),
            Test("explore", &explore),
            Test("probe", &probe),
            Test("serve", &serve, ulong.max),
        ];
    }

    override void onStart() {
        super.onStart();
        driver = new TestDriver(tests());
    }

    override void onFrame() {
        super.onFrame();
        driver.onFrame();
    }

    override void onInput(int port, InputData* input) {
        driver.onInput(port, input);
        super.onInput(port, input);
    }

    // --- Tests ---

    void makeTeeState() {
        runSteps(TO_TEE, false);
        d.check(data.players[0].clubs[0] == 0 && data.players[0].clubs[13] == 13, "P1 isn't Plum (clubs 0 to 13)");
        d.saveEmulatorState(STATE_TEE);
    }

    // The game reads the clubs' fields itself during a shot (under every CPU emulator: the dynamic recompiler missed
    // these reads once Mario Golf had set up the TLB), and the plugin changes what it reads
    void testExpandMeetArea() {
        d.loadEmulatorState(STATE_TEE);
        auto reads = new Reads;
        foreach (i; 0..192) {
            expectRead(reads, data.clubs[i].meetArea, i, "meetArea",
                       (ushort m) => config.expandMeetArea ? cast(ushort)(m / 2 + 59) : m);
        }
        runSteps("A", false);
        d.screenshot("swing meter");
        runSteps("wait20 A wait15 A wait400", false);
        reads.check(d, "meetArea");
    }

    // Plum gets Maple's clubs (28 to 41), so the shot uses theirs
    void testImproveMaple() {
        d.loadEmulatorState(STATE_TEE);
        foreach (i; 0..14) data.players[0].clubs[i] = cast(ushort)(28 + i);
        auto reads = new Reads;
        foreach (i; 0..192) {
            bool maple = config.improveMaple && 28 <= i && i < 42;
            expectRead(reads, data.clubs[i].distance, i, "distance", scaled!ushort(maple ? 1.08 : 1));
            expectRead(reads, data.clubs[i].powerSpeed, i, "powerSpeed", scaled!uint(maple ? 1.125 : 1));
            expectRead(reads, data.clubs[i].normalSpeed, i, "normalSpeed", scaled!uint(maple ? 1.125 : 1));
        }
        runSteps("wait30", false);
        d.screenshot("Maple's driver");
        runSteps(SWING, false);
        d.screenshot("after the shot");
        reads.check(d, "distance");
        reads.check(d, "normalSpeed");
        d.check(reads.clubs.keys.all!(c => 28 <= c && c < 42), "Clubs other than Maple's were read: " ~ reads.clubs.keys.sort.to!string);
    }

    // What the game read from the club table, and the reads that weren't what the plugin should have made them
    static class Reads {
        int[string] count;
        string[] wrong;
        bool[int] clubs;

        void check(TestDriver d, string field) {
            d.note(field, ": ", count.get(field, 0), " reads");
            d.check(count.get(field, 0) > 0, "The game didn't read any club's " ~ field);
            d.check(wrong.empty, "Reads that weren't changed as expected: " ~ wrong.take(10).join("; "));
        }
    }

    static T delegate(T) scaled(T)(double factor) {
        return (T v) => cast(T)(v * factor);
    }

    // Checks the value the game reads from a club's field (after the plugin's hooks, which come first) against what it
    // is in memory. (A function of its own: closures made in a loop would share its variable.)
    void expectRead(T)(Reads reads, ref T field, int club, string name, T delegate(T) expected) {
        T* raw = &field;
        onRead(field, (ref T v) {
            reads.count[name]++;
            reads.clubs[club] = true;
            if (v != expected(*raw) && reads.wrong.length < 100) {
                reads.wrong ~= format!"club %d's %s is %d, read as %d, not %d"(club, name, *raw, v, expected(*raw));
            }
        });
    }

    // --- Tools ---

    // The steps in N64TEST_ARG, from boot, with a screenshot after each button press
    void explore() {
        runSteps(d.arg, true);
    }

    // Keeps the emulator open for commands: runs each batch of steps written to TestCommands/mg64.txt (by
    // test/send-command.ps1 -Game mg64; the first line is "# <id>"), logs "READY <id>" and pauses until the next batch.
    // "quit" ends it.
    void serve() {
        d.note("READY 0");
        while (true) {
            auto text = d.waitForCommand("TestCommands/mg64.txt");
            auto lines = text.splitLines;
            auto id = !lines.empty && lines[0].startsWith("# ") ? lines[0][2..$].strip : "?";
            auto steps = lines.filter!(l => !l.startsWith("#")).join(" ");
            d.note("COMMAND ", id, ": ", steps);
            if (steps.strip == "quit") return;
            try {
                runSteps(steps, false);
            } catch (TestFailure e) {
                d.note("STEP FAILED: ", e.msg);
            } catch (Exception e) {
                d.note("STEP FAILED: ", e.classinfo.name, ": ", e.msg);
            }
            d.note("READY ", id, " (frame ", d.frame, ")");
        }
    }

    // The clubs whose fields the game reads (2-byte reads), by the field's offset, during the steps in N64TEST_ARG
    void probe() {
        auto start = data.clubs[0].distance.addr;
        bool[uint][uint] clubs;
        for (Address a = start; a < start + 192 * Club.sizeof; a += 2) {
            addHandler(hooks.read[sizeIndex(2)], HookKind.READ, a, MemHandler([null, null], (void* v, Address p, Address at) {
                clubs[(at - start) % cast(uint)Club.sizeof][(at - start) / cast(uint)Club.sizeof] = true;
            }));
        }
        runSteps(d.arg, false);
        d.note("P1 clubs: ", iota(14).map!(i => cast(uint)data.players[0].clubs[i]).array);
        foreach (o; clubs.keys.sort) d.note(format!"  club+0x%02X read for clubs %s"(o, clubs[o].keys.sort));
    }

    // Logs a0-a3, sp, ra and the game's video frame count (0x80104E68) each time an address runs (the first `limit`)
    void logHits(Address address, int limit) {
        auto count = new int;
        address.onExec({
            if ((*count)++ >= limit) return;
            d.note("hit ", address.to!string(16), ": ", (cast(uint)gpr.a0).to!string(16), " ",
                   (cast(uint)gpr.a1).to!string(16), " ", (cast(uint)gpr.a2).to!string(16), " ",
                   (cast(uint)gpr.a3).to!string(16), " v0 ", (cast(uint)gpr.v0).to!string(16), " sp ",
                   (cast(uint)gpr.sp).to!string(16), " ra ", (cast(uint)gpr.ra).to!string(16), " vi ",
                   (cast(Address)0x80104E68).val!uint, " frame ", d.frame);
        });
    }

    // The survey: words of 0x800B6000 to 0x80240000 the extra draw changes, how often, and examples (before and after
    // it, before and after the next normal draw)
    enum SURVEY_START = 0x800B6000, SURVEY_END = 0x80240000;
    static struct Seen { uint offChanges, onChangesToo, persisted; uint[4][4] examples; }
    Seen[uint] survey;
    uint[] snapA, snapB, snapC;
    bool surveyOffDone;
    uint surveyOffs;

    uint[] snapshot() {
        auto words = cast(uint*)memory.ptr;
        return words[(SURVEY_START - 0x80000000) / 4 .. (SURVEY_END - 0x80000000) / 4].dup;
    }

    void startSurvey(Address offPre, Address offPost, Address onPre, Address onPost) {
        offPre.onExec({ snapA = snapshot(); });
        offPost.onExec({ snapB = snapshot(); surveyOffDone = true; surveyOffs++; });
        onPre.onExec({ if (surveyOffDone) snapC = snapshot(); });
        onPost.onExec({
            if (!surveyOffDone || snapC is null) return;
            surveyOffDone = false;
            auto snapD = snapshot();
            foreach (i; 0 .. snapA.length) {
                if (snapA[i] == snapB[i]) continue;
                auto a = cast(uint)(SURVEY_START + 4 * i);
                auto s = a in survey;
                if (!s) { survey[a] = Seen(); s = a in survey; }
                s.offChanges++;
                if (snapC[i] != snapD[i]) s.onChangesToo++;
                if (snapB[i] == snapC[i]) s.persisted++;
                if (s.offChanges <= 4) s.examples[s.offChanges - 1] = [snapA[i], snapB[i], snapC[i], snapD[i]];
            }
            snapC = null;
        });
        d.note("Survey started");
    }

    void surveyReport() {
        d.note("Survey of ", surveyOffs, " extra draws, ", survey.length, " words changed by them");
        foreach (a; survey.keys.sort) {
            auto s = survey[a];
            string ex;
            foreach (k; 0 .. min(s.offChanges, 3)) ex ~= format!" [%08X>%08X | %08X>%08X]"(s.examples[k][0], s.examples[k][1], s.examples[k][2], s.examples[k][3]);
            d.note(format!"SURVEY %08X off %d on %d kept %d%s"(a, s.offChanges, s.onChangesToo, s.persisted, ex));
        }
    }

    void logWrites(Address address, int limit) {
        auto count = new int;
        address.val!uint.onWrite((ref uint x, Address pc) {
            if ((*count)++ < limit) d.note("Write ", address.to!string(16), " = ", x.to!string(16), " from ", pc.to!string(16),
                                           " ra ", (cast(uint)gpr.ra).to!string(16), " frame ", d.frame);
        });
    }

    void logReads(Address address, int limit) {
        auto count = new int;
        address.val!uint.onRead((ref uint x, Address pc) {
            if ((*count)++ < limit) d.note("Read ", address.to!string(16), " = ", x.to!string(16), " from ", pc.to!string(16),
                                           " ra ", (cast(uint)gpr.ra).to!string(16), " frame ", d.frame);
        });
    }

    void dumpAt(Address address, string file) {
        address.onExecOnce({
            import std.file : write;
            auto bytes = new ubyte[0x800000];
            foreach (i; 0..0x200000) {
                auto w = (0x80000000 + i * 4).val!uint;
                bytes[4 * i] = cast(ubyte)(w >> 24); bytes[4 * i + 1] = cast(ubyte)(w >> 16);
                bytes[4 * i + 2] = cast(ubyte)(w >> 8); bytes[4 * i + 3] = cast(ubyte)w;
            }
            write(file, bytes);
            d.note("Dumped RDRAM at ", address.to!string(16), " to ", file, " frame ", d.frame);
        });
    }

    // Steps separated by spaces: a button (A, B, Z, START, L, R, UP, DOWN, LEFT, RIGHT, CUP, CDOWN, CLEFT, CRIGHT, or
    // several joined with +) pressed on controller 1, "wait<frames>", "shot", "save:<file>" or "load:<file>" (an
    // emulator state)
    void runSteps(string stepText, bool shotAfterPress) {
        ushort[string] BUTTONS = ["A": Pad.A, "B": Pad.B, "Z": Pad.Z, "START": Pad.START, "UP": Pad.UP, "DOWN": Pad.DOWN,
                                  "LEFT": Pad.LEFT, "RIGHT": Pad.RIGHT, "L": Pad.L, "R": Pad.R, "CUP": Pad.C_UP,
                                  "CDOWN": Pad.C_DOWN, "CLEFT": Pad.C_LEFT, "CRIGHT": Pad.C_RIGHT];
        foreach (step; stepText.split(" ").filter!(s => !s.empty)) {
            if (step.startsWith("wait")) {
                d.wait(step[4..$].to!ulong);
            } else if (step.startsWith("upd")) { // upd<n>: waits for n game updates (0x800B67F0 counts them), so inputs
                // happen at the same point of the game whatever its frame rate
                auto start = (cast(Address)0x800B67F0).val!uint;
                while ((cast(Address)0x800B67F0).val!uint - start < step[3..$].to!uint) d.wait(1);
            } else if (step == "shot") {
                d.screenshot("shot");
            } else if (step.startsWith("shots:")) { // shots:<count>,<frames>: screenshots that many frames apart
                auto v = step[6..$].split(",").map!(x => x.to!int).array;
                foreach (i; 0..v[0]) { d.screenshot("shots"); d.wait(v[1]); }
            } else if (step.startsWith("stick:")) { // stick:<x>,<y>[,frames]: holds the control stick there (10 frames)
                auto v = step[6..$].split(",").map!(x => x.to!int).array;
                d.hold(0, 0, cast(byte)v[0], cast(byte)v[1]);
                d.wait(v.length > 2 ? v[2] : 10);
                d.hold(0, 0);
                d.wait(2);
                d.release(0);
            } else if (step.startsWith("stickburst:")) { // stickburst:<x>,<y>,<frames>: holds the stick there, a screenshot every frame
                auto v = step[11..$].split(",").map!(x => x.to!int).array;
                d.hold(0, 0, cast(byte)v[0], cast(byte)v[1]);
                foreach (i; 0..v[2]) {
                    d.requestScreenshot();
                    d.wait(1);
                }
                d.hold(0, 0);
                d.wait(3);
                d.release(0);
            } else if (step.startsWith("rects:")) { // rects:<x>,<y>,<frames>: each frame, logs new RDP rectangles (texture or fill) covering that pixel, found anywhere in RAM
                auto v = step[6..$].split(",").map!(x => x.to!int).array;
                bool[string] seen;
                foreach (f; 0..v[2]) {
                    for (Address a = 0x80000000; a < 0x80800000; a += 8) {
                        uint w0 = a.val!uint, w1 = (a + 4).val!uint;
                        auto op = w0 >> 24;
                        if (op != 0xE4 && op != 0xE5 && op != 0xF6) continue;
                        int xh = (w0 >> 12) & 0xFFF, yh = w0 & 0xFFF, xl = (w1 >> 12) & 0xFFF, yl = w1 & 0xFFF;
                        if (xl > v[0] * 4 || xh < v[0] * 4 || yl > v[1] * 4 || yh < v[1] * 4 || xh - xl > 64 * 4 && yh - yl > 64 * 4) continue;
                        auto key = format!"%08X %08X %08X"(a, w0, w1);
                        if (key in seen) continue;
                        seen[key] = true;
                        d.note(format!"rect at %08X (frame %d): %02X x %.2f-%.2f y %.2f-%.2f next %08X %08X %08X %08X"(a, d.frame, op,
                               xl / 4.0, xh / 4.0, yl / 4.0, yh / 4.0, cast(uint)(a + 8).val!uint, cast(uint)(a + 12).val!uint,
                               cast(uint)(a + 16).val!uint, cast(uint)(a + 20).val!uint));
                    }
                    d.wait(1);
                }
            } else if (step.startsWith("press:")) { // press:<button>: pressed for 2 frames, and released (no wait after)
                d.hold(0, BUTTONS[step[6..$]]);
                d.wait(2);
                d.release(0);
            } else if (step.startsWith("hold:")) { // hold:<button>,<frames>: held that long, then released (no wait after)
                auto v = step[5..$].split(",");
                d.hold(0, BUTTONS[v[0]]);
                d.wait(v[1].to!ulong);
                d.release(0);
            } else if (step.startsWith("tap:")) { // tap:<button>: pressed for 2 frames, then 20 without
                d.hold(0, BUTTONS[step[4..$]]);
                d.wait(2);
                d.hold(0, 0);
                d.wait(20);
                d.release(0);
            } else if (step.startsWith("burst:")) { // burst:<frames>: a screenshot every frame
                foreach (i; 0..step[6..$].to!int) {
                    d.requestScreenshot();
                    d.wait(1);
                }
                d.wait(3);
                d.note("Burst of ", step[6..$], " screenshots done");
            } else if (step.startsWith("survey:")) { // survey:<hex>,<hex>,<hex>,<hex>: what the 60 fps patch's extra
                // draw changes (between its first two addresses) that the next normal draw (its last two) changes too
                auto v = step[7..$].split(",").map!(x => x.to!uint(16)).array;
                startSurvey(v[0], v[1], v[2], v[3]);
            } else if (step == "surveyreport") {
                surveyReport();
            } else if (step.startsWith("dumpat:")) { // dumpat:<hex address>,<file>: dumps RDRAM the next time the address runs
                auto v = step[7..$].split(",");
                dumpAt(v[0].to!uint(16), v[1]);
            } else if (step.startsWith("dumpram:")) { // dumpram:<file>: writes the 8 MB of RDRAM (big-endian)
                import std.file : write;
                auto bytes = new ubyte[0x800000];
                foreach (i; 0..0x200000) {
                    auto w = (0x80000000 + i * 4).val!uint;
                    bytes[4 * i] = cast(ubyte)(w >> 24); bytes[4 * i + 1] = cast(ubyte)(w >> 16);
                    bytes[4 * i + 2] = cast(ubyte)(w >> 8); bytes[4 * i + 3] = cast(ubyte)w;
                }
                write(step[8..$], bytes);
                d.note("Dumped RDRAM to ", step[8..$]);
            } else if (step.startsWith("watchwrite:")) { // watchwrite:<hex address>[,count]: logs writes to a word, with pc and ra
                auto v = step[11..$].split(",");
                logWrites(v[0].to!uint(16), v.length > 1 ? v[1].to!int : 6);
            } else if (step.startsWith("watchread:")) { // watchread:<hex address>[,count]: logs reads of a word, with pc and ra
                auto v = step[10..$].split(",");
                logReads(v[0].to!uint(16), v.length > 1 ? v[1].to!int : 6);
            } else if (step.startsWith("hit:")) { // hit:<hex address>[,count]: logs a0-a3, sp and ra each time the address runs
                auto v = step[4..$].split(",");
                logHits(v[0].to!uint(16), v.length > 1 ? v[1].to!int : 20);
            } else if (step.startsWith("poke:")) { // poke:<hex address>,<hex word>: writes a word
                auto v = step[5..$].split(",");
                (cast(Address)v[0].to!uint(16)).val!uint = v[1].to!uint(16);
            } else if (step.startsWith("fill:")) { // fill:<hex address>,<hex bytes>,<hex word>: fills memory with a word
                auto v = step[5..$].split(",");
                Address a = v[0].to!uint(16);
                foreach (i; 0..v[1].to!uint(16) / 4) (a + 4 * i).val!uint = v[2].to!uint(16);
            } else if (step.startsWith("peek:")) { // peek:<hex address>,<words>: logs words
                auto v = step[5..$].split(",");
                Address a = v[0].to!uint(16);
                string s;
                foreach (i; 0..(v.length > 1 ? v[1].to!int : 1)) s ~= format!"%08X "(cast(uint)(a + 4 * i).val!uint);
                d.note("peek ", a.to!string(16), ": ", s);
            } else if (step.startsWith("save:")) {
                d.saveEmulatorState(step[5..$]);
            } else if (step.startsWith("load:")) {
                d.loadEmulatorState(step[5..$]);
            } else {
                ushort buttons;
                foreach (b; step.split("+")) {
                    d.check((b in BUTTONS) !is null, "Unknown button " ~ b);
                    buttons |= BUTTONS[b];
                }
                d.hold(0, buttons);
                d.wait(10);
                d.hold(0, 0);
                d.wait(30);
                d.release(0);
                if (shotAfterPress) d.screenshot(step);
            }
        }
    }
}
