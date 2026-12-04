module me.timz.n64.mariogolf;

import me.timz.n64.game;
import std.algorithm;
import std.array;
import std.math;
import std.stdio;
import std.random;
import std.range;
import std.string;

enum ClubType : uint {
    PUTTER = 0xD
}

union Score {
    ubyte[0x02] _data;
    mixin Field!(0x00, ubyte, "strokes");
    mixin Field!(0x01, ubyte, "putts");
}

union Player {
    ubyte[0xB8] _data;
    mixin Field!(0x02, ubyte, "cpu");
    mixin Field!(0x0B, ubyte, "controller");
    mixin Field!(0x10, Arr!(Score, 18), "scores");
    mixin Field!(0x31, ubyte, "mulligansUsed");
    mixin Field!(0x36, Arr!(ushort, 14), "clubs");
}

union Club {
    ubyte[0x34] _data;
    mixin Field!(0x00, ushort, "distance");
    mixin Field!(0x08, ushort, "meetArea");
    mixin Field!(0x0C, uint, "powerSpeed");
    mixin Field!(0x10, uint, "normalSpeed");
}

// Where a build of the ROM keeps what the plugin uses, by the decomp's names: the original US ROM's, or one a build of
// the decomp (github.com/monde-lointain/mariogolf64) gives in its plugin layout table (see findLayout)
struct Layout {
    string name;

    // Functions: the heap (AllocMemory, FreeMemory, InitHeapRegions), and ReadControllers, which runs each frame in the
    // game's thread
    Address AllocMemory, FreeMemory, InitHeapRegions, ReadControllers;

    // Data
    Address g_Clubs, g_Players, g_FrameCount, g_CurrentShot, g_GameState, g_HoleSetup;
    Address f_ChosenPowerFill;                   // (club_panel.c, in the round's overlay)
    Address f_ChoiceBoxes, f_ChoiceBoxSelection; // (pause_menu.c, in the round's overlay)

    // Hooks in DrawRoundHud
    Address lieText;        // sprintf(g_PrintBuffer, "%3d-%3d", ...) of the lie's percentages: a1 is the format, a2
                            // and a3 the percentages
    Address lieTextDone;    // ... once sprintf returned
    Address lieTextDraw;    // Where a1 is the x of the DrawShadowedText that draws it
    Address[] shotDistance; // Where v0 is GetSelectedShotDistance()'s result, before the HUD prints it

    // A hook in UpdateTurns (in the round's overlay) as the impact is set, where the game copies g_CurrentShot's
    // gaugeFrame to its impactGaugeFrame: from the memory, or from impactRegister
    Address impact;
    Instruction impactInstruction; // The instruction there (other overlays run at the same address)
    ubyte impactRegister;          // The register that has gaugeFrame there

    bool known() const { return AllocMemory != 0; }
}

// The original US ROM (its hooks are where the plugin always had them)
enum Layout ORIGINAL_US = {
    name: "Mario Golf (U)",
    AllocMemory: 0x8004E2DC, FreeMemory: 0x8004E47C, InitHeapRegions: 0x8004E1E0, ReadControllers: 0x8002A310,
    g_Clubs: 0x800BB258, g_Players: 0x801B71D0, g_FrameCount: 0x800B67F0, g_CurrentShot: 0x800FBE48,
    g_GameState: 0x801B6088, g_HoleSetup: 0x800BA9D8, f_ChosenPowerFill: 0x80224B24,
    f_ChoiceBoxes: 0x80224928, f_ChoiceBoxSelection: 0x80224A9C,
    lieText: 0x8008B908, lieTextDone: 0x8008B910, lieTextDraw: 0x8008B934, shotDistance: [0x8008B9BC, 0x8008B9E4],
    impact: 0x8020AB78, impactInstruction: 0x8C42BE88 /* lw v0, gaugeFrame */, impactRegister: 2,
};

enum ORIGINAL_US_MD5 = "903E6929666531D72D05D1E4C522E305";

// Where the game starts: the console's boot has copied its first megabyte (with the decomp's layout table) to the RAM
// before its first instruction runs
enum Address ENTRY_POINT = 0x80025C00;

// The decomp's plugin layout table (its include/system/plugin_layout.h): words, after the mark "MG64PLUGINLAYOUT" and
// its version and size, in Layout's order (shotDistance's count, then 4 of them), then the build's settings as text
enum uint[4] LAYOUT_MARK = [0x4D473634, 0x504C5547, 0x494E4C41, 0x594F5554];
enum LAYOUT_VERSION = 1, LAYOUT_WORDS = 62, LAYOUT_SHOT_DISTANCES = 4, LAYOUT_TEXT = 30;

// The layout in a decomp build's table in the RAM, or Layout.init if there's none (the RAM is still empty, or the ROM
// isn't such a build)
Layout findLayout() {
    import std.conv : to;
    auto end = cast(Address)(0x80000000 + memory.length - LAYOUT_WORDS * 4);
    for (Address a = 0x80000000; a <= end; a += 4) {
        if (a.val!uint != LAYOUT_MARK[0] || (a + 4).val!uint != LAYOUT_MARK[1] || (a + 8).val!uint != LAYOUT_MARK[2] ||
            (a + 12).val!uint != LAYOUT_MARK[3]) continue;
        uint word(size_t i) { return (a + cast(uint)i * 4).val!uint; }
        if (word(4) != LAYOUT_VERSION || word(5) != LAYOUT_WORDS) {
            warning("Mario Golf: the ROM's plugin layout (at ", a.to!string(16), ") is version ", word(4), " with ",
                    word(5), " words, and this plugin reads version ", LAYOUT_VERSION, ": its features are off");
            return Layout.init;
        }
        Layout layout;
        size_t i = 6;
        foreach (ref field; layout.tupleof) {
            alias F = typeof(field);
            static if (is(F == Address[])) {
                // (shotDistance comes last, after impactRegister: see below)
            } else static if (!is(F == string)) {
                field = cast(F)word(i++);
            }
        }
        auto count = word(i++);
        if (count > LAYOUT_SHOT_DISTANCES) count = LAYOUT_SHOT_DISTANCES;
        layout.shotDistance = iota(count).map!(j => word(i + j)).array;
        char[] text;
        foreach (j; LAYOUT_TEXT .. LAYOUT_WORDS) {
            foreach (shift; [24, 16, 8, 0]) {
                auto c = cast(char)(word(j) >> shift);
                if (!c) break;
                text ~= c;
            }
            if (text.length < (j - LAYOUT_TEXT + 1) * 4) break;
        }
        layout.name = "Mario Golf, built from the decomp (" ~ text.idup ~ ")";
        return layout;
    }
    return Layout.init;
}

// The game's memory, at the layout's addresses
final class Memory {
    immutable Layout layout;

    this(Layout layout) { this.layout = cast(immutable)layout; }

    @property {
        // (the plugin's Club starts at the decomp Club's distance, 0xC into it, and its Player 0x1C into Player)
        ref Arr!(Club, 192) clubs()      { return (layout.g_Clubs + 0xC).val!(Arr!(Club, 192)); }
        ref Arr!(Player, 4) players()    { return (layout.g_Players + 0x1C).val!(Arr!(Player, 4)); }
        ref uint time()                  { return layout.g_FrameCount.val!uint; }
        ref ClubType currentClubType()   { return (layout.g_CurrentShot + 0x10).val!ClubType; } // clubSlot
        ref uint terrainType()           { return (layout.g_CurrentShot + 0x28).val!uint; }     // surface
        ref ubyte currentPlayerId()      { return (layout.g_CurrentShot + 0x2F).val!ubyte; } // playerIndex (low byte)
        ref uint powerCursor()           { return (layout.g_CurrentShot + 0x40).val!uint; }     // gaugeFrame
        ref uint impactGaugeFrame()      { return (layout.g_CurrentShot + 0x08).val!uint; }
        ref uint shotPower()             { return layout.f_ChosenPowerFill.val!uint; }
        ref int mode()                   { return (layout.g_GameState + 0x04).val!int; }
        ref int holeSet()                { return (layout.g_GameState + 0x24).val!int; }
        ref uint isRaining()             { return (layout.g_HoleSetup + 0x20).val!uint; }
        ref uint mulliganMenuLength()    { return layout.f_ChoiceBoxes.val!uint; }
        ref uint mulliganMenuSelection() { return layout.f_ChoiceBoxSelection.val!uint; }
    }
}

class Config {
    bool expandMeetArea = false;
    bool improveMaple = false;
    bool imperfectCPUMeetArea = false;
    bool autoSwing = false;
}

// The original US ROM's addresses are known from the start. A decomp build's are in its layout table, which is in the
// RAM only once the game is about to start: the game hooks the entry point, and its features are hooked there (or on
// the first frame, or once a save state is loaded, if the entry point already ran). Its parts of the state are the
// same either way (the features are made now), and every netplay machine sets them up at the same instruction.
class MarioGolf64 : Game!Config {
    @Fixed Memory data;
    @Fixed Layout layout;
    @Fixed bool searched; // Whether the RAM was searched for a layout table (and the features hooked if it had one)

    this(string name, string hash) {
        auto known = hash.toUpper == ORIGINAL_US_MD5;
        // (the heap: malloc, free, InitHeap, and the function that reads the controllers each frame, in the game's thread)
        super(name, hash, known ? heapOf(ORIGINAL_US) : Heap.init);
        useLayout(known ? ORIGINAL_US : Layout.init);

        feature(new Percentages);
        feature(new ExpandMeetArea);
        feature(new ImproveMaple);
        feature(new AutoSwing);
        feature(new ImperfectCPUMeetArea);
    }

    static Heap heapOf(const Layout layout) {
        return Heap(layout.AllocMemory, layout.FreeMemory, layout.InitHeapRegions, layout.ReadControllers, true);
    }

    void useLayout(Layout layout) {
        this.layout = layout;
        data = new Memory(layout);
        if (layout.known) heap = heapOf(layout);
    }

    override void onStart() {
        if (layout.known) {
            info("Mario Golf: ", layout.name);
            super.onStart();
        } else {
            hookExec!atEntryPoint(ENTRY_POINT);
        }
    }

    // The game starts: its layout table is in the RAM now. (Again after a reset, or after rollback to a frame before
    // it, which took the features' hooks away.)
    void atEntryPoint() {
        if (layout.known && layout.lieText in hooks.exec) return; // (hooked already)
        searched = false;
        setUpFromRAM();
    }

    void setUpFromRAM() {
        if (searched) return;
        searched = true;
        if (!layout.known) {
            auto found = findLayout();
            if (!found.known) {
                warning("Mario Golf: this ROM (", romHash, ") isn't the original US one, and has no plugin layout ",
                        "table (a build of the decomp would): its features are off");
                return;
            }
            useLayout(found);
        }
        info("Mario Golf: ", layout.name);
        activeFeatures = null;
        super.onStart();
    }

    // (the entry point already ran in a save state)
    override void onStateLoaded() {
        if (!layout.known) setUpFromRAM();
        super.onStateLoaded();
    }

    override void onFrame() {
        if (!searched && !layout.known) setUpFromRAM();
        super.onFrame();
    }

    ref Player currentPlayer() {
        return data.players[data.currentPlayerId];
    }

    // Whether the impact hook runs in the round's overlay (others run at the same address)
    bool atImpact() {
        return layout.impact.val!Instruction == layout.impactInstruction;
    }

    // Sets the swing gauge's frame as the impact is set: where the game reads it (the memory, or a register in a
    // rebuilt ROM), and the impactGaugeFrame it's copied to
    void setImpactFrame(uint frame) {
        data.powerCursor = frame;
        data.impactGaugeFrame = frame;
        gpr.r[layout.impactRegister] = frame;
    }
}

// The shot's percentages: the meet area's and the power's, as the game would use them
final class Percentages : Feature!MarioGolf64 {
    Address format;   // The percentage's format string, while it's replaced
    char[] oldFormat; // ... and what it was

    @Exec("layout.lieText") void adjustPercentage() {
        gpr.a2 = cast(uint)round(data.currentClubType == ClubType.PUTTER
            ? (data.isRaining ? 0.80 : 1) * 100
            : (data.isRaining ? 0.95 : 1) * (0.25 * gpr.a2 + 0.75 * gpr.a3));

        format = gpr.a1;
        oldFormat = null;
        for (auto c = Ptr!char(format); *c; c++) oldFormat ~= *c;
        oldFormat ~= '\0';
        "%3d%%\0".each!((i, c) { Ptr!char(format)[i] = c; });
        hookExecOnce!restoreFormat(layout.lieTextDone);
    }

    void restoreFormat() {
        oldFormat.each!((i, c) { Ptr!char(format)[i] = c; });
    }

    @Exec("layout.lieTextDraw") void moveText() { gpr.a1 += 15; } // A bit to the right

    // The actual shot power
    @Exec("layout.shotDistance") void shotPower() {
        if (data.shotPower) gpr.v0 = gpr.v0 * data.shotPower / 30;
    }
}

final class ExpandMeetArea : Feature!MarioGolf64 {
    override bool enabled() { return config.expandMeetArea; }

    override void setUp() {
        foreach (ref club; data.clubs) hookRead!expand(club.meetArea);
    }

    void expand(ref ushort meetArea) { meetArea = meetArea / 2 + 59; }
}

// The maple clubs (28 to 41) go further and faster
final class ImproveMaple : Feature!MarioGolf64 {
    override bool enabled() { return config.improveMaple; }

    override void setUp() {
        foreach (i; 28..42) {
            hookRead!longer(data.clubs[i].distance);
            hookRead!faster(data.clubs[i].powerSpeed);
            hookRead!faster(data.clubs[i].normalSpeed);
        }
    }

    void longer(ref ushort distance) { distance = cast(ushort)(distance * 1.08); }
    void faster(ref uint speed) { speed = cast(uint)(speed * 1.125); }
}

final class AutoSwing : Feature!MarioGolf64 {
    override bool enabled() { return config.autoSwing; }

    @Exec("layout.impact") void swing() {
        if (atImpact && data.powerCursor == 69) {
            int offset = cast(int)round(random.normal * 0.75); // 0 ~ 50%, ≤1 ~ 95%, ≤2 ~ 99.9%, ≤3 ~ 100.0%
            setImpactFrame(clamp(60 + offset, 0, 69));         // 0 ~ 50%, ±1 ~ 45%, ±2 ~  4.9%, ±3 ~   0.1%
        }
    }
}

final class ImperfectCPUMeetArea : Feature!MarioGolf64 {
    override bool enabled() { return config.imperfectCPUMeetArea; }

    @Exec("layout.impact") void cpuSwing() {
        if (!atImpact || data.currentPlayerId >= 4 || !currentPlayer.cpu) return;
        int offset = cast(int)round(random.normal * 0.5);
        setImpactFrame(clamp(60 + offset, 0, 69));
    }
}

extern (C) {
    string getName() {
        return "Mario Golf";
    }

    int startup() {
        version (TestDriver) {
            import me.timz.n64.mg64test : TestMarioGolf64;
            usePlugin!(TestMarioGolf64, MarioGolf64); // The test build (test/mg64test.d)
        } else {
            usePlugin!MarioGolf64();
        }
        return 0;
    }
}

mixin NoMutableGlobals;
