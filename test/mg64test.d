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
            } else if (step == "shot") {
                d.screenshot("shot");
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
