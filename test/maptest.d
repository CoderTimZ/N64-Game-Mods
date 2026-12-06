// Tests for custom Mario Party 3 boards (made with PartyPlanner64), run by the map test plugin (dub build -c
// mp3-map-test) in the map test copy of RMG (C:\Users\timzi\Code\RMG-MapTest: GLideN64, the dynamic recompiler, the
// speed limiter off). See test/run-map-test.ps1.
//
// The plugin is only the test driver (test/driver.d): it has none of the Mario Party 3 plugin's features, so the
// board runs as it would without plugins. Its WithMP3Plugin build (dub build -c mp3-map-test-plugin, MapTestMP3.dll)
// is the Mario Party 3 plugin with the driver on top, playing with RMG-MapTest's MarioParty3.json, for the board with
// the plugin's features. Tests start from a state at the start of a player's turn and end when the turn does.
module me.timz.n64.maptest;

version (TestDriver):

import me.timz.n64.game;
import me.timz.n64.testdriver;
version (WithMP3Plugin) import me.timz.n64.marioparty3 : MarioParty3;
import core.sys.windows.windows : GetProcAddress, HMODULE;
import std.algorithm;
import std.array;
import std.conv;
import std.format;
import std.random : uniform;
import std.range;
import std.string;

// Mario Party 3 (US) memory (see marioparty3.d and test/mp3test.d)
enum Address CURRENT_SCENE  = 0x800CE200; // u32
enum Address TOTAL_TURNS    = 0x800CD05A; // u8
enum Address HIDE_CPU_MINI_GAMES = 0x800CD06E; // u8: the "Hide Computer Mini-Games" setting (1) in the board's menu
enum Address CURRENT_TURN   = 0x800CD05B; // u8
enum Address CURRENT_PLAYER = 0x800CD067; // u8
enum Address MESSAGE_SPEED  = 0x800CD06C; // u8: 0 fast, 1 normal, 2 slow
enum Address PLAYERS        = 0x800D1108; // 0x38 bytes each: controller 0x02, flags 0x04 (1: computer), coins 0x0A,
                                          // stars 0x0E, chain and position 0x0F/0x10, next chain and position 0x11/0x12
enum Address STEPS_LEFT     = 0x800D41C0; // s32: steps left in the move (they land where it reaches 0)
enum Address SPACE_COUNT    = 0x80105210; // u16
enum Address CHAIN_COUNT    = 0x80105212; // u16
enum Address SPACES         = 0x80105214; // Pointer to the spaces (0x24 bytes each, type at 0x01)
enum Address CHAINS         = 0x80105218; // Pointer to the chains: per chain, s16 length, s16, pointer to s16 spaces

enum Address GET_RANDOM_BYTE = 0x8000B16C;
enum Address RANDOM_STATE    = 0x80097650; // u32: the game's random number state
enum Address SLEEP_V_PROCESS = 0x8004F074; // Sleep a frame: every process calls it, so the game is alive while it runs
enum Address SHOW_MESSAGE    = 0x800EC8EC; // ShowMessage(character, text, ...)
enum Address CLOSE_MESSAGE   = 0x800EC6C8;
enum Address WALK_STEP       = 0x800FD20C; // The walk, about to step to the next space (s2 = the player)

enum uint MINI_GAME_RULES = 0x70; // (Scene.MINI_GAME_RULES in marioparty3.d)

final class MapTestConfig { }

// The game, with no state of its own (the tests' fields, in MapTest, aren't the game's state: see usePlugin())
class MapTestGame : Game!MapTestConfig {
    this(string name, string hash) { super(name, hash); }

    // No config file: the map tests have no options (and RMG-MapTest's MarioParty3.json isn't theirs to rewrite)
    override MapTestConfig readConfig() { return new MapTestConfig; }
}

version (WithMP3Plugin) alias MapTestBase = MarioParty3; // (its features play with MarioParty3.json)
else alias MapTestBase = MapTestGame;

final class MapTest : MapTestBase {
    TestDriver driver;
    alias d = driver;

    this(string name, string hash) { super(name, hash); }

    override void onStart() {
        super.onStart();
        driver = new TestDriver(tests());
        watchGame();
    }

    override void onFrame() {
        super.onFrame();
        aliveFrames = sleeps > 0 ? 0 : aliveFrames + 1;
        sleeps = 0;
        driver.onFrame();
    }

    override void onInput(int port, InputData* input) {
        driver.onInput(port, input);
        super.onInput(port, input);
    }

    // --- Watching the game ---

    ulong sleeps;      // SleepVProcess calls this frame
    ulong aliveFrames; // Frames in a row with none (the game's processes stopped: it froze or crashed)
    string[] crashes;  // CPU exceptions (not interrupts) the game took
    string lastMessage;
    Address lastMessageCaller;
    ulong messageCount;

    alias GetCpuData = extern (C) void* function(int);
    GetCpuData getCpuData;

    uint cop0(int reg) {
        if (!getCpuData) getCpuData = cast(GetCpuData)GetProcAddress(cast(HMODULE)coreHandle, "DebugGetCPUDataPtr");
        if (!getCpuData) return 0;
        return (cast(uint*)getCpuData(5))[reg]; // M64P_CPU_REG_COP0
    }

    void watchGame() {
        SLEEP_V_PROCESS.onExec({ sleeps++; });
        // The general exception vector: interrupts come here all the time, anything else is the game crashing
        void exception(string vector) {
            auto cause = cop0(13), code = (cause >> 2) & 0x1F;
            // An interrupt, or the FPU's first use in a thread (the OS turns it on then), or the boot
            if (code == 0 || code == 11 || d.frame < 30) return;
            static immutable NAMES = ["Int", "Mod", "TLBL", "TLBS", "AdEL", "AdES", "IBE", "DBE", "Syscall", "Bp",
                                      "RI", "CpU", "Ov", "Tr", "?", "FPE"];
            auto text = format("%s exception %s (cause %08X) at EPC %08X, bad address %08X, ra %08X, scene %d",
                               vector, code < NAMES.length ? NAMES[code] : code.to!string, cause, cop0(14), cop0(8),
                               cast(uint)gpr.ra, scene);
            if (crashes.length < 10) d.note("CRASH ", text);
            crashes ~= text;
        }
        0x80000180.onExec({ exception("General"); });
        0x80000000.onExec({ exception("TLB refill"); });
        SHOW_MESSAGE.onExec({
            lastMessage = gameText(cast(Address)gpr.a1);
            lastMessageCaller = cast(Address)gpr.ra;
            messageCount++;
            d.note(format("Message %08X (from %08X): ", cast(uint)gpr.a1, lastMessageCaller), lastMessage);
        });
    }

    // Game text as ASCII, with its codes shown as {XX} (only what a pointer can be: a message index isn't read)
    static string gameText(Address p) {
        if (!(p >= 0x80000000 && p < 0x80800000)) return format("<message %X>", p);
        string s;
        foreach (i; 0..400) {
            ubyte c = (p + i).val!ubyte;
            if (c == 0) break;
            if (c == 0x0A) s ~= " / ";
            else if (c == 0x5C) s ~= "'";
            else if (c == 0x82) s ~= ",";
            else if (c == 0x85) s ~= ".";
            else if (c == 0xC2) s ~= "!";
            else if (c == 0xC3) s ~= "?";
            else if (c == 0x1A) { }
            else if (c >= 0x20 && c < 0x7F) s ~= cast(char)c;
            else s ~= format("{%02X}", c);
        }
        return s;
    }

    // --- The game's data ---

    uint scene() { return CURRENT_SCENE.val!uint; }
    bool isBoardScene() { auto s = scene; return s >= 72 && s <= 77; } // Every custom board replaces one of these
    uint currentPlayer() { return CURRENT_PLAYER.val!ubyte; }
    ref ubyte playerByte(uint p, uint offset) { return (PLAYERS + p * 0x38 + offset).val!ubyte; }
    bool isCPU(uint p) { return (playerByte(p, 0x04) & 1) != 0; }
    ushort coins(uint p) { return (PLAYERS + p * 0x38 + 0x0A).val!ushort; }
    ubyte controller(uint p) { return playerByte(p, 0x02); }
    ref int stepsLeft() { return STEPS_LEFT.val!int; }

    static bool valid(Address a) { return a >= 0x80000000 && a < 0x80800000; }
    Address chains() { return CHAINS.val!uint; }
    ushort chainCount() { return valid(chains) ? CHAIN_COUNT.val!ushort : 0; }
    ushort chainLength(uint c) { return c < chainCount ? (chains + c * 8).val!ushort : 0; }
    short chainSpace(uint c, uint i) {
        if (i >= chainLength(c)) return -1;
        auto spaces = (chains + c * 8 + 4).val!uint;
        return valid(spaces) ? Ptr!short(spaces)[i] : -1;
    }
    ubyte spaceType(short s) {
        return valid(SPACES.val!uint) && s >= 0 && s < SPACE_COUNT.val!ushort ? (SPACES.val!uint + s * 0x24 + 1).val!ubyte : 0xFF;
    }
    int[2] findInChains(short space) {
        foreach (c; 0..chainCount) foreach (i; 0..chainLength(c)) if (chainSpace(c, i) == space) return [c, i];
        return [-1, -1];
    }
    short spaceOf(uint p) { return chainSpace(playerByte(p, 0x0F), playerByte(p, 0x10)); }

    string describe() {
        return format("scene %d, turn %d/%d, P%d's turn: ", scene, CURRENT_TURN.val!ubyte, TOTAL_TURNS.val!ubyte,
                      currentPlayer + 1) ~
               iota(4).map!(p => format("P%d %dc%s on %d", p + 1, coins(p), isCPU(p) ? " CPU" : "", spaceOf(p))).join(", ");
    }

    // --- Moving ---

    // Puts a player on the space before `space` in its chain, so a one-step move lands on it
    void moveBefore(uint p, short space) {
        auto at = findInChains(space);
        d.check(at[0] >= 0, "Space " ~ space.to!string ~ " isn't in a chain");
        // (a space first in its chain: the player starts on it, and the walk steps onto it again)
        playerByte(p, 0x0F) = cast(ubyte)at[0];
        playerByte(p, 0x10) = cast(ubyte)(at[1] >= 1 ? at[1] - 1 : 0);
        playerByte(p, 0x11) = cast(ubyte)at[0];
        playerByte(p, 0x12) = cast(ubyte)at[1];
    }

    // Makes the current player's move land on `space`: puts them before it and makes their roll 1, when they roll
    // (a computer rolls by itself; a human's controller presses A). The walk works out its first step's space itself
    // (from START, its own next space), so that step's next space is set again as it's about to step.
    // With roll > 1, the move starts on `space` instead and goes on past it (for an event that runs on passing it).
    void forceLanding(short space, int roll = 1) {
        auto p = currentPlayer;
        moveBefore(p, space);
        bool rolled, stepped;
        STEPS_LEFT.val!int.onWrite((ref int steps) {
            if (rolled || steps <= 0 || steps == stepsLeft - 1) return; // Not a roll: a step's count down
            rolled = true;
            d.note("P", p + 1, " rolled ", steps, ", made ", roll, roll == 1 ? " to land on space " : " to pass space ", space);
            moveBefore(p, space);
            steps = roll;
        });
        void delegate() step = {
            if (!rolled || stepped || cast(Address)gpr.s2 != PLAYERS + p * 0x38) return;
            stepped = true;
            moveBefore(p, space);
        };
        WALK_STEP.onExec(step);
        scope (exit) WALK_STEP.clearExec();
        auto start = d.frame;
        while (!rolled) {
            if (!isCPU(p)) d.hold(controller(p), (d.frame - start) % 40 < 4 ? Pad.A : 0);
            d.check(d.frame - start < 60 * 60, "P" ~ (p + 1).to!string ~ " didn't roll");
            waitAlive();
        }
        if (!isCPU(p)) d.release(controller(p));
    }

    // Waits for the board's spaces and chains (a state from as a board scene starts has them a few frames later)
    void waitForBoard() {
        auto start = d.frame;
        while (!(isBoardScene && chainCount > 0 && valid(SPACES.val!uint) && SPACE_COUNT.val!ushort > 0 &&
                 spaceOf(currentPlayer) >= 0)) {
            d.check(d.frame - start < 600, "No board after the state loaded");
            waitAlive();
        }
    }

    // A frame, failing if the game froze or crashed
    void waitAlive(ulong frozenAfter = 120) {
        d.wait();
        if (!crashes.empty) throw new TestFailure("The game crashed: " ~ crashes[0]);
        if (aliveFrames > frozenAfter) throw new TestFailure(format("The game froze: no process ran for %d frames (%s)",
                                                            aliveFrames, describe()));
    }

    // --- Tests ---

    Test[] tests() {
        return [
            Test("trivia", &trivia, 60 * 60 * 5),
            Test("demo", &demo, 60 * 60 * 5),
            Test("triviaAll", &triviaAll, ulong.max),
            Test("triviaMatrix", &triviaMatrix, ulong.max),
            Test("boo", &boo, 60 * 60 * 30),
            Test("fullGame", &fullGame, ulong.max),
            Test("triviaVariants", &triviaVariants, ulong.max),
            Test("eventIntegrity", &eventIntegrity, ulong.max),
            Test("answerWrites", &answerWrites, 60 * 60 * 10),
            Test("junctionArrows", &junctionArrows, ulong.max),
            Test("itemAI", &itemAI, ulong.max),
            Test("serve", &serve, ulong.max),
        ];
    }

    string arg(string name, string fallback) {
        foreach (part; d.arg.split(" ")) if (part.startsWith(name ~ "=")) return part[name.length + 1 .. $];
        return fallback;
    }

    // One trivia question on a turn: N64TEST_ARG has state=<file> (at the start of a player's turn), space=<a trivia
    // space>, question=<0-131, or random> and answer=<0-2 (A B Z), none (let the timer run out), or random> (for a
    // human; a computer answers by itself)
    void trivia() {
        auto q = arg("question", "random");
        triviaTurn(arg("state", "TestStates/gff-p1-turn.st"), arg("space", "22").to!short,
                   q == "random" ? -1 : q.to!int, arg("answer", "0"), arg("cpu", "") == "1");
    }

    // trivia at the game's own speed, slowly enough to watch (run-map-test.ps1 -Demo, which turns the sound on), and
    // after a crash or freeze, the game left as it is for linger=<frames> (600)
    bool slow;
    void demo() {
        d.setSpeedLimiter(true);
        slow = true;
        try {
            trivia();
        } catch (TestFailure e) {
            d.note("Leaving the game as it is for a while: ", e.msg);
            d.wait(arg("linger", "600").to!ulong);
            throw e;
        }
    }

    // Turns with the game's own question picks, over every trivia space, coin amount and random seed given:
    // spaces=<a,b,...> coins=<a,b,...> seeds=<count> answer=<as trivia> state=<file> (whoever's turn it is)
    void triviaMatrix() {
        auto spaces = arg("spaces", "22,26,28,35,46,63,80,95").split(",").map!(v => v.to!short).array;
        auto coinAmounts = arg("coins", "10").split(",").map!(v => v.to!int).array;
        auto seeds = arg("seeds", "1").to!uint;
        string[] failures;
        int runs;
        foreach (space; spaces) foreach (c; coinAmounts) foreach (k; 0 .. seeds) {
            setCoins = c;
            seed = 0x9E3779B9 * (k + 1) + space * 7919 + c;
            runs++;
            try {
                triviaTurn(arg("state", "TestStates/gff-p1-turn.st"), space, -1, arg("answer", "random"), arg("cpu", "") == "1");
            } catch (TestFailure e) {
                auto what = format("space %d, %d coins, seed %08X", space, c, seed);
                d.note("RUN FAILED (", what, "): ", e.msg);
                d.screenshot(what);
                failures ~= what;
            }
        }
        setCoins = -1;
        seed = 0;
        d.note(runs, " runs, ", failures.length, " failed");
        d.check(failures.empty, "Failed: " ~ failures.join("; "));
    }

    // The Boo's Grunty question on a turn (the event on passing the Boo, space 101): state=<file>, question=<0-29 or
    // random>, coins=<n> (5 at least, for the quiz), and the current player answers with A (a human picks the first
    // answer, "Bring it" to the quiz before it)
    void boo() {
        if (arg("question", "random") != "all") return booTurn();
        string[] failures;
        foreach (q; 0 .. 30) {
            booQuestion = q;
            try booTurn();
            catch (TestFailure e) { d.note("BOO QUESTION ", q, " FAILED: ", e.msg); failures ~= q.to!string; }
        }
        booQuestion = -2;
        d.check(failures.empty, "Boo questions that failed: " ~ failures.join(", "));
    }
    int booQuestion = -2; // (-2: the question argument)

    // A whole game of computers, from the board-select state to the final results: state=<file> (the board-select
    // screen, before the board's first turn), turns=<n> (50). Mini-games are skipped (see skipMiniGames()). A state is
    // saved at the start of each player's turn (TestStates/fullgame/tTT-pP.st), to go back to just before a crash.
    void fullGame() {
        import std.file : mkdirRecurse;
        mkdirRecurse("TestStates/fullgame");
        auto turns = arg("turns", "50").to!ubyte;
        crashes = null;
        d.loadEmulatorState(arg("state", "TestStates/gff-boardselect.st"));
        aliveFrames = 0;
        skipMiniGames();

        // To the board's first turn, pressing A through the setup screens and the board's introduction
        auto start = d.frame;
        while (!(isBoardScene && CURRENT_TURN.val!ubyte >= 1 && chainCount > 0)) {
            d.hold(0, (d.frame - start) % 60 < 6 ? Pad.A : 0);
            d.check(d.frame - start < 60 * 60 * 5, "The game didn't start (scene " ~ scene.to!string ~ ")");
            waitAlive(600);
        }
        d.release(0);
        foreach (p; 0 .. 4) playerByte(p, 0x04) = playerByte(p, 0x04) | 1;
        TOTAL_TURNS.val!ubyte = turns;
        HIDE_CPU_MINI_GAMES.val!ubyte = 1; // (the game's own setting: computers' item mini-games aren't shown)
        d.note("Game started: ", describe());

        uint lastScene = scene;
        int lastTurn = -1, lastPlayer = -1;
        ulong progress = d.frame; // When the game last got to a new turn or scene
        while (scene != 85) { // FINAL_RESULTS
            if (scene != lastScene) {
                d.note("Scene ", lastScene, " -> ", scene);
                lastScene = scene;
                progress = d.frame;
            }
            if (isBoardScene && chainCount > 0 && (CURRENT_TURN.val!ubyte != lastTurn || currentPlayer != lastPlayer)) {
                lastTurn = CURRENT_TURN.val!ubyte;
                lastPlayer = currentPlayer;
                progress = d.frame;
                d.note("Turn ", lastTurn, "/", TOTAL_TURNS.val!ubyte, ", P", lastPlayer + 1, ": ", describe());
                d.saveEmulatorState(format("TestStates/fullgame/t%02d-p%d.st", lastTurn, lastPlayer + 1));
            }
            // A off the board, for screens that wait for it (the results), and on it for messages that wait for a
            // human (all the players are computers, so there's no one else to press it)
            d.hold(0, (d.frame - progress) % 60 < 4 ? Pad.A : 0);
            if (d.frame - progress > 60 * 60 * 3) {
                d.screenshot("stuck");
                throw new TestFailure(format("Stuck: no new turn or scene in 3 minutes (%s)", describe()));
            }
            waitAlive(600);
        }
        d.release(0);
        d.wait(120);
        d.screenshot("final results");
        d.note(format("Final results after %d frames: %s", d.frame - start, describe()));
    }

    // junctionArrows: plays a game of computers from a board select state (state=<file>, turns=<n>), and at each
    // junction a computer passes, checks that the way its arrow pointed is the way it goes: the space's events (its
    // ExecSpaceEvents loop) don't set another next space after the arrow is chosen. Logs whether the junction's
    // AI decision ran or a board event had already picked the way.
    void junctionArrows() {
        auto turns = arg("turns", "10").to!ubyte;
        crashes = null;
        d.loadEmulatorState(arg("state", "TestStates/sw-after-boardselect.st"));
        aliveFrames = 0;
        skipMiniGames();

        auto keys = arg("keys", ""); // "all": every computer has a Skeleton Key at its junctions, "none": none does

        bool inEvents, selected, treeRan;
        int arrow = -1, last = -1;
        uint junctions, mismatches, preChosen;
        // The decision tree's pick, read the way the game reads it: the way, its chance, the condition, the first
        // way's chain (the caller's s3), and the situation
        int treeWay = -1, treeChance, firstChain = -1;
        string treeReason, situation;
        uint[2] followed, decided; // Per tree pick being a coin flip (0) or not (1): picks followed, picks
        uint expected;             // Sum of the chances of the picks that aren't coin flips (%)
        bool landingPending;
        0x800EBBA0.onExec({ // ExecSpaceEvents' loop
            inEvents = true; selected = treeRan = false; arrow = last = -1; treeWay = -1;
            auto p = currentPlayer;
            if (!isCPU(p) || !isBoardScene) return;
            if (keys == "all" && !iota(3).any!(i => playerByte(p, 0x18 + i) == 1)) playerByte(p, 0x18) = 1;
            if (keys == "none") foreach (i; 0 .. 3) if (playerByte(p, 0x18 + i) == 1) playerByte(p, 0x18 + i) = 0xFF;
        });
        0x800DA190.onExec({ // The AI decision (MBComTreeExec(tree))
            if (!inEvents) return;
            treeRan = true;
            auto p = currentPlayer;
            firstChain = (cast(Address)gpr.s3).val!short;
            auto star = (0x800CD05E + 0x800CD05D.val!byte).val!byte;
            bool hasKey = iota(3).any!(i => playerByte(p, 0x18 + i) == 1);
            situation = format("%d coins%s, star at spot %d, %d steps left, difficulty %d", coins(p),
                               hasKey ? ", a key" : "", star, stepsLeft, playerByte(p, 0x01));
            static string name(int type) {
                switch (type) {
                    case 0: return "always";
                    case 2: return "the star";
                    case 3: return "steps left";
                    case 8: return "has an item";
                    case 12: return "fewer coins";
                    default: return "?";
                }
            }
            Address node = gpr.a0;
            foreach (k; 0 .. 100) {
                auto type = node.val!ubyte;
                uint data = (node + 4).val!uint, leaf = (node + 8).val!uint;
                bool holds;
                switch (type) {
                    case 0: holds = true; break;
                    case 2: holds = star >= 0 && ((data >> star) & 1); break;
                    case 3: holds = stepsLeft >= 1 && stepsLeft <= 32 && ((data >> (stepsLeft - 1)) & 1); break;
                    case 8: holds = iota(3).any!(i => playerByte(p, 0x18 + i) == data); break;
                    case 12: holds = coins(p) < data; break;
                    default: treeReason = format("a condition this test doesn't read (%d)", type); return;
                }
                if (!holds) { node += 12; continue; }
                if (leaf & 0x80000000) { node = leaf; continue; }
                treeWay = (leaf >> 28) & 1;
                treeChance = (leaf >> (7 * playerByte(p, 0x01))) & 0x7F;
                treeReason = name(type);
                return;
            }
        });
        0x800D7518.onExec({ if (inEvents) selected = true; }); // The arrow chosen
        0x800ED998.onExec({                                    // SetNextChainAndSpace(player, chain, index)
            if (!inEvents) return;
            auto v = (cast(ubyte)gpr.a1 << 8) | cast(ubyte)gpr.a2;
            if (selected && arrow < 0) arrow = v;
            last = v;
        });
        0x800EBC84.onExec({ // The loop's end
            if (!inEvents) return;
            inEvents = false;
            auto p = currentPlayer;
            if (arrow < 0 || !isCPU(p) || !isBoardScene) return;
            junctions++;
            if (!treeRan) preChosen++;
            if (last != arrow) mismatches++;
            d.note(format("Junction at space %d: P%d's arrow %d,%d, goes %d,%d (%s)%s", spaceOf(p), p + 1, arrow >> 8,
                          arrow & 0xFF, last >> 8, last & 0xFF, treeRan ? "AI decision" : "a board event chose",
                          last != arrow ? " MISMATCH" : ""));
            if (treeRan && treeWay >= 0) {
                auto way = (arrow >> 8) == firstChain ? 0 : 1;
                auto flip = treeChance == 50 ? 0 : 1;
                decided[flip]++;
                if (way == treeWay) followed[flip]++;
                if (flip) expected += treeChance;
                d.note(format("  (%s) the tree: way %d at %d%%, by %s; went way %d", situation, treeWay, treeChance,
                              treeReason, way));
                landingPending = treeReason == "steps left";
            } else if (treeRan) {
                d.note("  the tree: ", treeReason);
            }
        });

        auto start = d.frame;
        while (!(isBoardScene && CURRENT_TURN.val!ubyte >= 1 && chainCount > 0)) {
            d.hold(0, (d.frame - start) % 60 < 6 ? Pad.A : 0);
            d.check(d.frame - start < 60 * 60 * 5, "The game didn't start (scene " ~ scene.to!string ~ ")");
            waitAlive(600);
        }
        d.release(0);
        foreach (p; 0 .. 4) playerByte(p, 0x04) = playerByte(p, 0x04) | 1;
        TOTAL_TURNS.val!ubyte = turns;
        HIDE_CPU_MINI_GAMES.val!ubyte = 1;
        d.note("Game started: ", describe());

        ulong progress = d.frame;
        int lastTurn = -1, lastPlayer = -1;
        while (scene != 85) { // FINAL_RESULTS
            if (isBoardScene && chainCount > 0 && (CURRENT_TURN.val!ubyte != lastTurn || currentPlayer != lastPlayer)) {
                lastTurn = CURRENT_TURN.val!ubyte;
                lastPlayer = currentPlayer;
                progress = d.frame;
            }
            if (landingPending && isBoardScene && stepsLeft == 0) {
                landingPending = false;
                auto s = spaceOf(currentPlayer);
                d.note(format("  landed on space %d (type %d)", s, spaceType(s)));
            }
            d.hold(0, (d.frame - progress) % 60 < 4 ? Pad.A : 0);
            if (d.frame - progress > 60 * 60 * 3) {
                d.screenshot("stuck");
                throw new TestFailure(format("Stuck: no new turn in 3 minutes (%s)", describe()));
            }
            waitAlive(600);
        }
        d.release(0);
        // The scene starts with the screen black. The results are up from about 220 frames in, with "A...Continue" by
        // 340, and with only computers playing the game leaves them by itself at about 405: wait for them
        // (resultsWait=<frames>), so a serve test pauses on the results rather than the black screen.
        foreach (i; 0 .. arg("resultsWait", "340").to!uint) if (scene == 85) waitAlive(600);
        if (arg("resultsWait", "340") != "0") d.screenshot("final results");
        d.note(format("Junctions passed by computers: %d, a board event chose the way at %d, mismatched arrows: %d",
                      junctions, preChosen, mismatches));
        d.note(format("Tree picks followed: %d of %d (expected about %d by their chances); coin flips: %d of %d",
                      followed[1], decided[1], (expected + 50) / 100, followed[0], decided[0]));
        d.check(junctions > 0, "No computer passed a junction");
        d.check(mismatches == 0, format("%d computers walked the other way from their arrow", mismatches));
    }

    // itemAI: plays a game of computers from a board select state (state=<file>, turns=<n>) and logs the computers'
    // item and shop decisions: each decision tree the board's code runs (trees=<name>:<hex address>+..., from
    // PartyPlanner64's assembly), what it found (the condition that decided: the player's or a target's position as a
    // chain run, the star's spot, coins...) and what the game answered (0: use, buy, go in), and the items each player
    // gained and lost.
    void itemAI() {
        auto turns = arg("turns", "10").to!ubyte;
        string[Address] trees;
        foreach (t; arg("trees", "").split("+").filter!(t => t.canFind(":"))) {
            auto kv = t.split(":");
            trees[cast(Address)kv[1].to!uint(16)] = kv[0];
        }
        crashes = null;
        d.loadEmulatorState(arg("state", "TestStates/sw-items-boardselect.st"));
        aliveFrames = 0;
        skipMiniGames();

        uint[string] runs, used;
        0x800DA190.onExec({ // MBComTreeExec(tree)
            auto name = trees.get(cast(Address)gpr.a0, null);
            if (!name || !isBoardScene) return;
            auto p = currentPlayer;
            auto target = 0x80102BC2.val!short;
            auto star = (0x800CD05E + 0x800CD05D.val!byte).val!byte;
            bool at(uint player, uint data) {
                auto c = (data >> 16) & 0xFF, lo = (data >> 8) & 0xFF, hi = data & 0xFF;
                return playerByte(player, 0x0F) == c && playerByte(player, 0x10) >= lo && playerByte(player, 0x10) <= hi;
            }
            string found = "?";
            Address node = gpr.a0;
            foreach (k; 0 .. 2000) {
                auto type = node.val!ubyte;
                uint data = (node + 4).val!uint, leaf = (node + 8).val!uint;
                bool holds;
                string what;
                switch (type) {
                    case 0: holds = true; what = "otherwise"; break;
                    case 1: holds = coins(p) >= data; what = format("%d+ coins", data); break;
                    case 2: holds = star >= 0 && ((data >> star) & 1); what = format("star spots %02X", data); break;
                    case 8: holds = iota(3).any!(i => playerByte(p, 0x18 + i) == data); what = format("has item %d", data); break;
                    case 10: holds = at(p, data); what = format("self at %d:%d-%d", (data >> 16) & 0xFF, (data >> 8) & 0xFF, data & 0xFF); break;
                    case 11: holds = iota(4).any!(o => o != p && at(o, data)); what = format("other at %d:%d-%d", (data >> 16) & 0xFF, (data >> 8) & 0xFF, data & 0xFF); break;
                    case 12: holds = coins(p) < data; what = format("under %d coins", data); break;
                    case 15: holds = target >= 0 && target < 4 && at(target, data); what = format("P%d at %d:%d-%d", target + 1, (data >> 16) & 0xFF, (data >> 8) & 0xFF, data & 0xFF); break;
                    default: holds = false; what = format("type %d", type); break;
                }
                if (!holds) { node += 12; continue; }
                if (leaf & 0x80000000) { node = leaf; continue; }
                found = format("%s -> %s %d%%", what, (leaf >> 28) & 1 ? "no" : "yes", (leaf >> (7 * playerByte(p, 0x01))) & 0x7F);
                break;
            }
            auto s = spaceOf(p);
            auto situation = format("P%d on space %d (%d:%d), %d coins, star spot %d%s", p + 1, s, playerByte(p, 0x0F),
                                    playerByte(p, 0x10), coins(p), star,
                                    name.canFind("target") ? format(", target P%d on space %d", target + 1, spaceOf(target)) : "");
            (cast(Address)gpr.ra).onExecOnce({
                runs[name]++;
                if ((gpr.v0 & 0xFFFF) == 0) used[name]++;
                d.note(format("AI %s: %s: %s; answered %s", name, situation, found, (gpr.v0 & 0xFFFF) == 0 ? "yes" : "no"));
            });
        });

        auto start = d.frame;
        while (!(isBoardScene && CURRENT_TURN.val!ubyte >= 1 && chainCount > 0)) {
            d.hold(0, (d.frame - start) % 60 < 6 ? Pad.A : 0);
            d.check(d.frame - start < 60 * 60 * 5, "The game didn't start (scene " ~ scene.to!string ~ ")");
            waitAlive(600);
        }
        d.release(0);
        foreach (p; 0 .. 4) playerByte(p, 0x04) = playerByte(p, 0x04) | 1;
        TOTAL_TURNS.val!ubyte = turns;
        HIDE_CPU_MINI_GAMES.val!ubyte = 1;
        d.note("Game started: ", describe());

        byte[3][4] items;
        foreach (p; 0 .. 4) foreach (i; 0 .. 3) items[p][i] = cast(byte)playerByte(p, 0x18 + i);
        uint gained, lost;
        ulong progress = d.frame;
        int lastTurn = -1, lastPlayer = -1;
        while (scene != 85) { // FINAL_RESULTS
            if (isBoardScene && chainCount > 0 && (CURRENT_TURN.val!ubyte != lastTurn || currentPlayer != lastPlayer)) {
                lastTurn = CURRENT_TURN.val!ubyte;
                lastPlayer = currentPlayer;
                progress = d.frame;
                d.note("Turn ", lastTurn, ", P", lastPlayer + 1, ": ", describe());
                // give=<item>.<item>.<item>: the player starts each turn with these items (to try their trees)
                auto give = arg("give", "").split(".").filter!(x => !x.empty).map!(x => x.to!ubyte).array;
                foreach (i, item; give.take(3)) {
                    playerByte(lastPlayer, 0x18 + cast(uint)i) = item;
                    items[lastPlayer][i] = cast(byte)item;
                }
            }
            if (isBoardScene) foreach (p; 0 .. 4) {
                byte[3] now;
                foreach (i; 0 .. 3) now[i] = cast(byte)playerByte(p, 0x18 + i);
                if (now == items[p]) continue;
                auto before = items[p][].filter!(x => x >= 0).array.sort.array;
                auto after = now[].filter!(x => x >= 0).array.sort.array;
                foreach (x; setDifference(before, after)) { lost++; d.note(format("  P%d lost item %d (%d coins)", p + 1, x, coins(p))); }
                foreach (x; setDifference(after, before)) { gained++; d.note(format("  P%d gained item %d (%d coins)", p + 1, x, coins(p))); }
                items[p] = now;
            }
            d.hold(0, (d.frame - progress) % 60 < 4 ? Pad.A : 0);
            if (d.frame - progress > 60 * 60 * 3) {
                d.screenshot("stuck");
                throw new TestFailure(format("Stuck: no new turn in 3 minutes (%s)", describe()));
            }
            waitAlive(600);
        }
        d.release(0);
        d.note(format("Items gained: %d, lost: %d", gained, lost));
        foreach (name; runs.keys.sort) d.note(format("Tree %s: ran %d times, yes %d", name, runs[name], used.get(name, 0)));
        d.check(runs.length > 0, "No item or shop tree ran");
    }

    // Mini-games are skipped: at their rules screen, the game goes straight to the results (as the plugin's
    // Superstars results do), with a random winner: a random player, or team (by panel color), gets 10 coins; a
    // battle's ranks are shuffled; a duel's winner is one of the two. Item and Game Guy mini-games are played (fullGame hides the computers' item mini-games, as the game's setting can).
    void skipMiniGames() {
        import std.random : randomShuffle;
        auto game = new int(-1);
        auto duelists = new uint[](0);
        0x80035AA8.onExec({ *game = cast(byte)gpr.a0; }); // GWMgNoSet: the roulette landed on a mini-game
        0x800E11C0.onExec({ duelists.length = 0; duelists ~= cast(uint)gpr.a0; duelists ~= cast(uint)gpr.a1; });
        0x80048128.onExec({ // omOvlCallEx(overlay, ...)
            if (gpr.a0 != 112 || *game < 0) return; // MINI_GAME_RULES
            auto g = *game;
            *game = -1;
            void setCoins(uint p, ushort extra, ushort main) {
                (PLAYERS + p * 0x38 + 0x06).val!ushort = extra;
                (PLAYERS + p * 0x38 + 0x08).val!ushort = main;
            }
            string result;
            if (g >= 1 && g <= 40 || g == 44) { // 1 vs 3, 2 vs 2, 4-player
                uint[] winners;
                if (g <= 20) { // A team: the players of one panel color
                    auto color = [1, 2][uniform(0, 2)]; // BLUE, RED
                    winners = iota(4u).filter!(p => playerByte(p, 0x1C) == color).array;
                    if (winners.empty) winners = [uniform(0u, 4u)];
                } else {
                    winners = [uniform(0u, 4u)];
                }
                foreach (p; 0 .. 4) setCoins(p, 0, winners.canFind(p) ? 10 : 0);
                result = format("P%(%d, P%) won 10 coins", winners.map!(p => p + 1));
                gpr.a0 = 113; // MINI_GAME_RESULTS
            } else if (g >= 41 && g <= 48) { // Battle
                auto ranks = [0, 1, 2, 3];
                ranks.randomShuffle();
                foreach (p; 0 .. 4) setCoins(p, 0, cast(ushort)ranks[p]);
                result = format("ranks %s", ranks.map!(r => r + 1));
                gpr.a0 = 116; // BATTLE_GAME_RESULTS
            } else if (g >= 49 && g <= 58) { // Duel: the board pays the winner itself
                auto winner = duelists.length == 2 ? duelists[uniform(0, 2)] : uniform(0u, 4u);
                foreach (p; 0 .. 4) setCoins(p, 0, p == winner ? 10 : 0);
                result = format("P%d won the duel", winner + 1);
                gpr.a0 = 72 + 0x800CD059.val!ubyte; // The board (currentBoard)
                gpr.a1 = 2;
                gpr.a2 = 0x192;
                0x800D4196.val!short = 0;
            } else {
                d.note("Mini-game ", g, " played (not skipped)");
                return;
            }
            d.note("Skipped mini-game ", g, ": ", result);
        });
    }


    void booTurn() {
        crashes = null;
        d.loadEmulatorState(arg("state", "TestStates/gff-p1-turn.st"));
        aliveFrames = 0;
        waitForBoard();
        auto p = currentPlayer;
        if (arg("human", "") == "1") playerByte(p, 0x04) = playerByte(p, 0x04) & ~1; // (P1-P3: no mini-game after the turn)
        (PLAYERS + p * 0x38 + 0x0A).val!ushort = arg("coins", "30").to!ushort;
        auto q = arg("question", "random");
        auto question = booQuestion != -2 ? booQuestion : q == "random" ? -1 : q.to!int;
        auto booSpace = arg("space", "101").to!short;
        // wrong=1: the player's stored answer (0x800CD096 + player) made 1, so A (the first answer) is wrong;
        // stars=<n>; full=1: on to the end of the turn (the wrong answer's coin or star loss and warp) instead of
        // ending after the quiz
        if (arg("wrong", "") == "1") (cast(Address)(0x800CD096 + p)).val!ubyte = 1;
        if (arg("right", "") == "1") (cast(Address)(0x800CD096 + p)).val!ubyte = 0;
        if (arg("stars", "") != "") playerByte(p, 0x0E) = arg("stars", "0").to!ubyte;
        auto full = arg("full", "") == "1";
        // SetPlayerOntoChain (the warp after a wrong answer): what it's given, and its code
        0x800ED91C.onExec({
            d.note(format("SetPlayerOntoChain(a0 %08X, a1 %d, a2 %d) from %08X", cast(uint)gpr.a0, cast(int)gpr.a1,
                          cast(int)gpr.a2, cast(uint)gpr.ra));
            foreach (i; 0 .. 32) d.note(format("  %08X: %08X", 0x800ED91C + i * 4, (cast(Address)(0x800ED91C + i * 4)).val!uint));
        });
        scope (exit) (cast(Address)0x800ED91C).clearExec();
        d.note("Boo: question ", q, ", ", describe());

        Address eventCode;
        bool picked;
        void delegate() pick = {
            if (picked || !eventCode || gpr.ra < eventCode || gpr.ra > eventCode + 0x100) return;
            Address ret = gpr.ra;
            ret.onExecOnce({
                auto v = gpr.v0 & 0xFF;
                if (question >= 0) gpr.v0 = question;
                picked = true;
                d.note("Question picked: ", v, question >= 0 ? ", made " ~ question.to!string : "");
            });
        };
        GET_RANDOM_BYTE.onExec(pick);
        scope (exit) GET_RANDOM_BYTE.clearExec();

        forceLanding(booSpace, 2);
        auto human = !isCPU(p);
        auto port = controller(p);
        auto start = d.frame;
        // Ends 30 frames after the message that follows the question (the quiz is over then: what follows is the
        // Boo's own menu, which can be stuck when nobody has anything to steal), or when the turn does
        ulong since, questionMessage, afterQuestion, menuDown;
        bool quizzed;
        while (isBoardScene && currentPlayer == p) {
            if (!eventCode && lastMessage.startsWith("Get this wrong for Grunty")) {
                eventCode = lastMessageCaller;
                since = d.frame;
            }
            if (picked && !quizzed) {
                quizzed = true;
                questionMessage = messageCount;
            }
            if (quizzed && !afterQuestion && messageCount > questionMessage) afterQuestion = d.frame;
            if (afterQuestion && d.frame - afterQuestion >= 30 && !full) break;
            auto t = d.frame - since;
            // The Boo's opponent menu (message 0x5C02) starts on the player themself, who can't be picked: down once
            if (human && lastMessage == "<message 5C02>" && !menuDown) {
                menuDown = d.frame;
            }
            if (human && menuDown) { // (the stick: then A, every second, until a player who can be picked is)
                auto m = (d.frame - menuDown) % 60;
                if (m >= 20 && m < 28) d.hold(port, 0, 0, -80);
                else d.hold(port, m >= 45 && m < 48 ? Pad.A : 0);
            } else if (human && eventCode) d.hold(port, t >= 30 && (t - 30) % 30 < 3 ? Pad.A : 0);
            else if (full && afterQuestion) d.hold(0, (d.frame - afterQuestion) % 30 < 3 ? Pad.A : 0);
            d.check(d.frame - start < 60 * 60, format("The quiz didn't end in a minute (last message %s, %s)",
                                                     lastMessage, describe()));
            waitAlive();
        }
        d.release(port);
        d.note(format("Quiz over in %d frames: %s; %s", d.frame - start, quizzed ? "quizzed" : "NOT QUIZZED", describe()));
        d.check(quizzed, "The Boo's quiz didn't run");
    }

    int setCoins = -1; // Coins the player is given after the state loads (-1: as they are)
    uint seed;         // The game's random state after the state loads (0: as it is)

    int setCharacter = -1, setSpeed = -1;
    bool holdA, taunt;

    // Question 0 (whose answer is B) for a human with each character (the event plays their voice), message speed and
    // way of answering: right, wrong, the timer running out, buttons together, and A held from the introduction on.
    // state=<file> (P1-P3's turn; made a human), speeds=<0,1,2> characters=<0,...,7> ways=<right,wrong,...>
    void triviaVariants() {
        auto speeds = arg("speeds", "0,1,2").split(",").map!(v => v.to!int).array;
        auto characters = arg("characters", "0,1,2,3,4,5,6,7").split(",").map!(v => v.to!int).array;
        auto ways = arg("ways", "right,wrong,none,A+B,B+Z,A+B+Z,hold").split(",");
        auto state = arg("state", "TestStates/gff-p1-turn.st");
        string[] failures;
        int runs;
        scope (exit) { setCharacter = -1; setSpeed = -1; setCoins = -1; holdA = false; taunt = false; }
        foreach (speed; speeds) foreach (c; characters) foreach (wayArg; ways) {
            auto way = wayArg;
            setSpeed = speed;
            setCharacter = c;
            holdA = way == "hold";
            taunt = way.startsWith("taunt"); // taunt-right, taunt-wrong, taunt-none: taunts, then that answer
            if (taunt) way = way.split("-")[1];
            // A right answer near the most coins, a wrong one with fewer than it takes
            setCoins = way == "right" ? 997 : way == "wrong" ? 3 : 10;
            auto answer = way == "right" ? "1" : way == "wrong" ? "0" : way == "hold" ? "none" : way;
            runs++;
            auto what = format("speed %d, character %d, %s", speed, c, wayArg);
            d.note("VARIANT ", what);
            try {
                triviaTurn(state, arg("space", "22").to!short, 0, answer, false);
            } catch (TestFailure e) {
                d.note("RUN FAILED (", what, "): ", e.msg);
                d.screenshot(what);
                failures ~= what;
            }
        }
        d.note(runs, " runs, ", failures.length, " failed");
        d.check(failures.empty, "Failed: " ~ failures.join("; "));
    }

    // The board's event code (PP64's blob at 0x807B0000) in each state of states=<folder>, against the blob in
    // rom=<file> (its "PP64" header, address and size): anything that wrote over it would corrupt the trivia's code or
    // text
    void eventIntegrity() {
        import std.file : dirEntries, SpanMode, read;
        auto rom = cast(ubyte[])read(arg("rom", "Roms/gff-user.z64"));
        static immutable ubyte[8] HEADER = [0x50, 0x50, 0x36, 0x34, 0x80, 0x7B, 0x00, 0x00];
        auto at = rom.length - rom.find(HEADER[]).length;
        d.check(at < rom.length, "No event blob in the ROM");
        uint size = rom[at + 8] << 24 | rom[at + 9] << 16 | rom[at + 10] << 8 | rom[at + 11];
        auto first = rom[at .. at + size];
        d.note(format("The blob: ROM %X, %X bytes", at, size));
        auto files = dirEntries(arg("states", "TestStates/fullgame"), "*.st", SpanMode.shallow).map!(e => e.name).array.sort.array;
        string[] differ;
        foreach (f; files) {
            d.loadEmulatorState(f);
            d.wait(2);
            // peek=<hex address>,<bytes>: memory to log in each state
            if (auto peek = arg("peek", "")) {
                auto v = peek.split(",");
                auto a = v[0].to!uint(16), n = v[1].to!uint;
                d.note(format("%s: %08X: %(%02X %)", f, a, iota(n).map!(i => (cast(Address)(a + i)).val!ubyte)));
            }
            auto blob = iota(size).map!(i => (cast(Address)(0x807B0000 + i)).val!ubyte).array;
            auto diffs = iota(size).filter!(i => blob[i] != first[i]).array;
            if (!diffs.empty) {
                d.note(format("%s: %d bytes differ, first at %08X (%02X, was %02X), last at %08X", f, diffs.length,
                              0x807B0000 + diffs[0], blob[diffs[0]], first[diffs[0]], 0x807B0000 + diffs[$ - 1]));
                differ ~= f;
            }
        }
        d.note(files.length, " states, ", differ.length, " with different event code");
        d.check(differ.empty, "The event code changed in: " ~ differ.join(", "));
    }

    // What writes the players' Boo answers (0x800CD096-0x800CD099) from the board-select screen to turn 1
    void answerWrites() {
        d.loadEmulatorState(arg("state", "TestStates/gff-boardselect.st"));
        aliveFrames = 0;
        foreach (i; 0 .. 4) {
            auto a = cast(Address)(0x800CD096 + i);
            a.val!ubyte.onWrite((ref ubyte v, Address pc) {
                d.note(format("P%d's answer <- %d at %08X (ra %08X), scene %d", i + 1, v, cast(uint)pc, cast(uint)gpr.ra, scene));
            });
        }
        auto start = d.frame;
        while (!(isBoardScene && CURRENT_TURN.val!ubyte >= 1 && chainCount > 0) || d.frame - start < 60) {
            d.hold(0, (d.frame - start) % 60 < 6 ? Pad.A : 0);
            waitAlive(600);
        }
        d.release(0);
        d.note(format("Turn 1: %(%02X %)", iota(4).map!(i => (cast(Address)(0x800CD096 + i)).val!ubyte)));
    }

    // Every question in turn (from first=<n>, to last=<n>), each from the state, as trivia
    void triviaAll() {
        auto first = arg("first", "0").to!int, last = arg("last", "131").to!int;
        string[] failures;
        foreach (q; first .. last + 1) {
            try {
                triviaTurn(arg("state", "TestStates/gff-p1-turn.st"), arg("space", "22").to!short, q,
                           arg("answer", "0"), arg("cpu", "") == "1");
            } catch (TestFailure e) {
                d.note("QUESTION ", q, " FAILED: ", e.msg);
                d.screenshot("question " ~ q.to!string);
                failures ~= q.to!string;
            }
        }
        d.check(failures.empty, "Questions that failed: " ~ failures.join(", "));
    }

    void triviaTurn(string state, short space, int question, string answer, bool cpu) {
        crashes = null;
        d.loadEmulatorState(state);
        aliveFrames = 0;
        waitForBoard();
        auto p = currentPlayer;
        if (cpu) playerByte(p, 0x04) = playerByte(p, 0x04) | 1;
        if (arg("human", "") == "1") playerByte(p, 0x04) = playerByte(p, 0x04) & ~1; // (P1-P3: no mini-game after the turn)
        if (setCoins >= 0) (PLAYERS + p * 0x38 + 0x0A).val!ushort = cast(ushort)setCoins;
        if (seed) RANDOM_STATE.val!uint = seed;
        if (setCharacter >= 0) playerByte(p, 0x03) = cast(ubyte)setCharacter; // (the voice the event plays is by this)
        if (setSpeed >= 0) MESSAGE_SPEED.val!ubyte = cast(ubyte)setSpeed;
        // poke=<hex address>:<hex byte>[;...]: bytes written after the state loads (like a character in a message)
        foreach (poke; arg("poke", "").split(";").filter!(x => !x.empty)) {
            auto v = poke.split(":");
            (cast(Address)v[0].to!uint(16)).val!ubyte = v[1].to!ubyte(16);
            d.note("Poked ", v[0], " = ", v[1]);
        }
        d.note("Trivia: question ", question, ", answer ", answer, ", ", describe());
        d.check(isBoardScene, "Not on a board");
        d.check(spaceType(space) == 4, "Space " ~ space.to!string ~ " isn't a happening space");

        // The event's first message is its introduction: the next random byte it asks for picks the question
        Address eventCode;
        bool picked;
        void delegate() pick = {
            if (picked || !eventCode || gpr.ra < eventCode || gpr.ra > eventCode + 0x100) return;
            Address ret = gpr.ra;
            ret.onExecOnce({
                auto v = gpr.v0 & 0xFF;
                if (question >= 0) gpr.v0 = question;
                picked = question >= 0 || v < 132; // (132 and up: the event picks again)
                d.note("Question picked: ", v, question >= 0 ? ", made " ~ question.to!string : v < 132 ? "" : " (again)");
            });
        };
        GET_RANDOM_BYTE.onExec(pick);
        scope (exit) GET_RANDOM_BYTE.clearExec();

        auto coinsBefore = coins(p);
        forceLanding(space);

        auto human = !isCPU(p);
        auto port = controller(p);
        enum Phase { walking, intro, question, answered }
        auto phase = Phase.walking;
        ulong since = d.frame;
        auto start = d.frame;
        ulong introMessage; // The event's messages: its introduction, the question, then the result
        bool shot = arg("shot", "") == "1";
        while (isBoardScene && currentPlayer == p) {
            if (phase == Phase.walking && lastMessage.startsWith("A little answer")) {
                eventCode = lastMessageCaller;
                introMessage = messageCount;
                phase = Phase.intro;
                since = d.frame;
            } else if (phase == Phase.intro && messageCount == introMessage + 1) {
                phase = Phase.question;
                since = d.frame;
            } else if (phase == Phase.question && messageCount == introMessage + 2) {
                phase = Phase.answered;
                since = d.frame;
            }
            if (shot && phase == Phase.question && d.frame - since == 25) d.screenshot("question");
            ushort button = 0;
            if (human) {
                auto t = d.frame - since;
                // Frames before pressing A, and before answering (pause=<n> and think=<n> for button timing tests)
                ulong pause = arg("pause", slow ? "120" : "20").to!ulong, think = arg("think", slow ? "180" : "30").to!ulong;
                final switch (phase) {
                    case Phase.walking: break;
                    case Phase.intro:
                        button = holdA ? Pad.A : t >= pause && (t - pause) % 20 < 3 ? Pad.A : 0;
                        break;
                    case Phase.question:
                        if (holdA) button = Pad.A;
                        // Taunts (the plugin's enhancedTaunts: L, the D-pad and C buttons each play a sound) while
                        // the question is up, from this player and the other humans
                        if (taunt && t < think && t % 6 < 2) {
                            static immutable ushort[] TAUNTS = [Pad.L, Pad.C_LEFT, Pad.RIGHT, Pad.C_DOWN, Pad.UP,
                                                                 Pad.C_RIGHT, Pad.LEFT, Pad.DOWN, Pad.C_UP];
                            button = TAUNTS[(t / 6) % TAUNTS.length];
                            foreach (o; 0 .. 4) if (o != p && !isCPU(o)) d.hold(controller(o), button);
                        } else if (taunt) {
                            foreach (o; 0 .. 4) if (o != p && !isCPU(o)) d.hold(controller(o), 0);
                        }
                        if (t >= think && t < think + 4 && answer != "none") {
                            // answer=<0-2>, random, or buttons pressed together (A+B, A+B+Z, A+START...)
                            if (answer.canFind("+")) {
                                ushort[string] names = ["A": Pad.A, "B": Pad.B, "Z": Pad.Z, "START": Pad.START,
                                                        "R": Pad.R, "L": Pad.L];
                                foreach (b; answer.split("+")) button |= names[b];
                            } else {
                                auto a = answer == "random" ? uniform(0, 3) : answer.to!int;
                                button |= [Pad.A, Pad.B, Pad.Z][a];
                            }
                        }
                        break;
                    case Phase.answered: button = t >= pause && (t - pause) % 20 < 3 ? Pad.A : 0; break;
                }
                d.hold(port, button);
            } else if (phase == Phase.answered) {
                d.hold(0, (d.frame - since) % 20 < 3 ? Pad.A : 0); // (in case a message waits for a human)
            }
            d.check(d.frame - start < 60 * 60 * 2, format("The turn didn't end in 2 minutes (phase %s, last message %s, %s)",
                                                         phase, lastMessage, describe()));
            waitAlive();
        }
        d.release(port);
        d.release(0);
        d.note(format("Turn over in %d frames: phase %s, coins %d -> %d; %s", d.frame - start, phase, coinsBefore,
                      coins(p), describe()));
        d.check(phase == Phase.answered, "The trivia event didn't run to its end (phase " ~ phase.to!string ~ ")");
    }

    // Takes batches of steps from TestCommands/mp3.txt (see test/send-command.ps1 -Game mp3; the first line is
    // "# <id>"), logs "READY <id>" and pauses until the next batch. "quit" ends it.
    void serve() {
        d.note("READY 0");
        while (true) {
            auto text = d.waitForCommand("TestCommands/mp3.txt");
            auto lines = text.splitLines;
            auto id = !lines.empty && lines[0].startsWith("# ") ? lines[0][2..$].strip : "?";
            auto steps = lines.filter!(l => !l.startsWith("#")).join(" ");
            d.note("COMMAND ", id, ": ", steps);
            if (steps.strip == "quit") return;
            try {
                runSteps(steps);
            } catch (TestFailure e) {
                d.note("STEP FAILED: ", e.msg);
            } catch (Exception e) {
                d.note("STEP FAILED: ", e.classinfo.name, ": ", e.msg);
            }
            d.note("READY ", id, " (", describe(), ")");
        }
    }

    // Steps: a button (A, B, Z, START, UP, DOWN, LEFT, RIGHT, L, R, CUP, CDOWN, CLEFT, CRIGHT, or several joined
    // with +) pressed on controller 1, "wait<frames>", "shot", "save:<file>", "load:<file>", "stick:<x>,<y>",
    // "until:<scene>" (presses A, START on rules screens, until a scene), "untilboard" (presses A until a board's turn
    // 1), "turn:<player>" (waits for a player's, 1-4, turn), "cpu:<player>", "human:<player>", "spaces",
    // "poke:<hex address>,<byte>", "peek:<hex address>" (logs a word) and "trivia:<key=value,...>" (see trivia()).
    void runSteps(string stepText) {
        ushort[string] BUTTONS = ["A": Pad.A, "B": Pad.B, "Z": Pad.Z, "START": Pad.START, "UP": Pad.UP, "DOWN": Pad.DOWN,
                                  "LEFT": Pad.LEFT, "RIGHT": Pad.RIGHT, "L": Pad.L, "R": Pad.R, "CUP": Pad.C_UP,
                                  "CDOWN": Pad.C_DOWN, "CLEFT": Pad.C_LEFT, "CRIGHT": Pad.C_RIGHT];
        auto lastScene = scene;
        void watch(ulong frames) {
            foreach (i; 0..frames) {
                if (scene != lastScene) {
                    d.note("Scene ", lastScene, " -> ", scene);
                    lastScene = scene;
                }
                d.wait();
            }
        }
        foreach (step; stepText.split(" ").filter!(s => !s.empty)) {
            if (step.startsWith("wait")) {
                watch(step[4..$].to!ulong);
            } else if (step == "shot") {
                d.screenshot(describe());
            } else if (step.startsWith("save:")) {
                d.saveEmulatorState(step[5..$]);
            } else if (step.startsWith("load:")) {
                d.loadEmulatorState(step[5..$]);
                d.note("Loaded: ", describe());
            } else if (step.startsWith("stick:")) {
                auto xy = step[6..$].split(",").map!(v => v.to!byte).array;
                d.hold(0, 0, xy[0], xy[1]);
                watch(10);
                d.hold(0, 0);
                watch(20);
                d.release(0);
            } else if (step.startsWith("until:")) {
                auto target = step[6..$].to!uint;
                auto start = d.frame;
                while (scene != target) {
                    auto button = scene == MINI_GAME_RULES ? Pad.START : Pad.A;
                    d.hold(0, (d.frame - start) % 60 < 6 ? button : 0);
                    watch(1);
                    d.check(d.frame - start < 60 * 60 * 6, "Timed out waiting for scene " ~ target.to!string);
                }
                d.release(0);
                d.note("Reached scene ", target, ": ", describe());
            } else if (step == "untilboard") {
                ulong onBoard;
                auto start = d.frame;
                while (onBoard < 60) {
                    onBoard = isBoardScene && CURRENT_TURN.val!ubyte >= 1 ? onBoard + 1 : 0;
                    d.hold(0, onBoard == 0 && (d.frame - start) % 60 < 6 ? Pad.A : 0);
                    watch(1);
                    d.check(d.frame - start < 60 * 60 * 6, "Timed out waiting for the board");
                }
                d.release(0);
                d.note("On the board: ", describe());
            } else if (step.startsWith("turn:")) {
                auto p = step[5..$].to!int - 1;
                auto start = d.frame;
                while (!(isBoardScene && currentPlayer == p)) {
                    watch(1);
                    d.check(d.frame - start < 60 * 60 * 10, "Timed out waiting for P" ~ (p + 1).to!string ~ "'s turn");
                }
                d.note("Turn: ", describe());
            } else if (step.startsWith("cpu:")) {
                auto p = step[4..$].to!int - 1;
                playerByte(p, 0x04) = playerByte(p, 0x04) | 1;
            } else if (step.startsWith("human:")) {
                auto p = step[6..$].to!int - 1;
                playerByte(p, 0x04) = playerByte(p, 0x04) & ~1;
            } else if (step.startsWith("roll:")) { // The next roll is that many steps (wherever the player is)
                auto count = step[5..$].to!int;
                auto done = new bool;
                STEPS_LEFT.val!int.onWrite((ref int steps) {
                    if (*done || steps <= 0 || steps == stepsLeft - 1) return; // Not a roll: a step's count down
                    *done = true;
                    d.note("Rolled ", steps, ", made ", count);
                    steps = count;
                });
            } else if (step.startsWith("land:")) { // The current player's roll lands them on a space
                waitForBoard();
                forceLanding(step[5..$].to!short);
            } else if (step == "spaces") {
                foreach (i; 0..SPACE_COUNT.val!ushort) {
                    auto s = cast(short)i;
                    d.note("Space ", s, ": type ", spaceType(s), ", at ", findInChains(s));
                }
            } else if (step == "walklog") { // Logs each step of a move (as mp3test.d's walklog)
                0x800FD4DC.onExec({
                    if (!isBoardScene) return;
                    Address pl = gpr.s2;
                    string at(int o) {
                        auto c = (pl + o).val!byte, k = (pl + o + 1).val!byte;
                        return format("%d (%d,%d)", chainSpace(c, k), c, k);
                    }
                    d.note("Walk P", currentPlayer + 1, ": at ", at(0x0F), " from ", at(0x15), " next ", at(0x11),
                           format(" flags %02X", (pl + 0x17).val!ubyte), " steps ", stepsLeft);
                });
            } else if (step.startsWith("poke:")) {
                auto v = step[5..$].split(",");
                (cast(Address)v[0].to!uint(16)).val!ubyte = v[1].to!ubyte;
            } else if (step.startsWith("peek:")) {
                auto a = cast(Address)step[5..$].to!uint(16);
                d.note(format("%08X: %08X", a, a.val!uint));
            } else if (step.startsWith("items:")) { // itemAI() with its key=value,... arguments
                auto saved = d.arg;
                d.arg = step[6..$].replace(",", " ");
                scope (exit) d.arg = saved;
                itemAI();
            } else if (step.startsWith("junctions:")) { // junctionArrows() with its key=value,... arguments
                auto saved = d.arg;
                d.arg = step[10..$].replace(",", " ");
                scope (exit) d.arg = saved;
                junctionArrows();
            } else if (step.startsWith("trivia:")) {
                auto saved = d.arg;
                d.arg = step[7..$].replace(",", " ");
                scope (exit) d.arg = saved;
                trivia();
            } else {
                auto buttons = step.split("+");
                d.check(buttons.all!(b => (b in BUTTONS) !is null), "Unknown step " ~ step);
                ushort pressed = 0;
                foreach (b; buttons) pressed |= BUTTONS[b];
                d.hold(0, pressed);
                watch(4);
                d.hold(0, 0);
                watch(4);
                d.release(0);
            }
        }
    }
}

extern (C) {
    string getName() {
        return "Map Test";
    }

    int startup() {
        usePlugin!(MapTest, MapTestBase)();
        return 0;
    }
}
