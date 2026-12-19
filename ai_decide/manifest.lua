-- AI Players: the characters set to AI stay CPUs, and at the CPU's decisions the game asks an AI instead (over its own
-- named server, "decide"), waiting inside the game (the deciding game process sleeps a frame at a time: music,
-- animations and everything else go on) until the answer comes. mario-party-ai/docs/research/cpu-decisions/survey.md lists the
-- decisions; this version covers the board's decisions (any board), item minigames and Game Guy's games.
--   Each character has its own settings (by character, not by controller or turn order): whether the AI plays it,
-- which provider's models, and the largest model it may use. The match server's AI players (mario-party-ai/ai/players.mjs) use
-- them, with the API keys below.

-- Each character's settings, in a group of its own
local function character(id, name)
  return {id = "ai_" .. id, name = name, type = "group",
          description = "Whether the AI plays " .. name .. ", and with which models.",
          settings = {
            {id = "ai_" .. id .. "_on", name = "AI-Controlled", type = "toggle", default = false,
             description = "The AI makes " .. name .. "'s decisions. " .. name .. " must be a computer player in " ..
                           "the game; a person playing " .. name .. " decides for themselves."},
            {id = "ai_" .. id .. "_provider", name = "Provider", type = "choice", options = {"OpenAI", "Anthropic"},
             default = "Anthropic",
             description = "Whose models play " .. name .. ": OpenAI's GPT or Anthropic's Claude. Its API key " ..
                           "is in API Keys."},
            {id = "ai_" .. id .. "_cap", name = "Model", type = "choice",
             options = {"Large", "Medium", "Small"}, default = "Large",
             description = "The model for " .. name .. "'s main questions (junctions, items, menus). Timed " ..
                           "questions and minigame levels use the same or a smaller one. Large uses GPT Astra or " ..
                           "Claude Opus, Medium uses GPT Sol or Claude Sonnet, and Small uses GPT Luna or Claude Haiku."},
            {id = "ai_" .. id .. "_effort", name = "Effort", type = "choice",
             options = {"Default", "Extra high", "High", "Medium", "Low"}, default = "Default",
             description = "How hard " .. name .. "'s model thinks on its main questions (junctions, items, " ..
                           "menus). Explicit effort limits also cap timed and minigame requests. Default uses " ..
                           "the server settings, with Medium for difficulty and High for disagreements."},
          }}
end

return {
  name = "AI Players",
  api = 5,
  version = 3,
  games = {{name = "MarioParty3"}},
  requires = {{"marioparty3", version = 1}},
  servers = {decide = "decide_url"},
  features = {
    {id = "ai_decide", name = "AI Players", on = false,
     description = "At a decision of a character set to AI below, the game asks the match server's AI players " ..
                   "at the address below and waits for the answer. Enable this with Connect to Bingo for human foe requests, even if all characters are human.",
     settings = {
       {id = "decide_url", name = "Match Server", type = "text", default = "ws://127.0.0.1:8770/decide",
        description = "The match server's WebSocket address for the AI players: its /decide."},
       {id = "decide_wait", name = "Wait for the AI", type = "toggle", default = true,
        description = "The game waits for each answer. Off: the CPU decides, and the questions are only sent."},
       {id = "decide_levels", name = "Ask About Minigame Levels", type = "toggle", default = true,
        description = "On each minigame's rules screen, each AI player may choose to play it at a lower level " ..
                      "(never higher)."},
     }},
  },
  settings = {
    {id = "ai_keys", name = "API Keys", type = "group",
     description = "Only the host connects in netplay. Keys stay out of the shared settings and go to the " ..
                   "match server, which keeps them in memory. Leave blank to use the server's own credentials.",
     settings = {
       {id = "openai_key", name = "OpenAI", type = "text", default = "", host = false, sensitive = true,
        description = "An OpenAI API key (platform.openai.com), for the characters on OpenAI."},
       {id = "anthropic_key", name = "Anthropic", type = "text", default = "", host = false, sensitive = true,
        description = "An Anthropic API key (console.anthropic.com), for the characters on Anthropic."},
     }},
    character("mario", "Mario"), character("luigi", "Luigi"), character("peach", "Peach"),
    character("yoshi", "Yoshi"), character("wario", "Wario"), character("dk", "DK"),
    character("waluigi", "Waluigi"), character("daisy", "Daisy"),
  },
  sections = {
    {name = "AI Players",
     items = {"ai_decide", "ai_mario", "ai_luigi", "ai_peach", "ai_yoshi", "ai_wario", "ai_dk", "ai_waluigi",
              "ai_daisy", "ai_keys"}},
  },
}
