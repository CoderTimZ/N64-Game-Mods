-- AI Players: the characters set to AI stay CPUs, and at the CPU's decisions the game asks an AI instead (over its own
-- named server, "decide"), waiting inside the game (the deciding game process sleeps a frame at a time: music,
-- animations and everything else go on) until the answer comes. mario-party-ai/docs/research/cpu-decisions/survey.md lists the
-- decisions; this version covers the board's decisions (any board), item minigames and Game Guy's games.
-- Use the same fields for global settings and optional character overrides.
local services = {"ChatGPT", "OpenAI", "Anthropic"}
local function settings(id, override)
  local provider = id .. "_provider"
  return {
    {id = provider, name = "Service", type = "choice",
     options = override and {"Global", "ChatGPT", "OpenAI", "Anthropic", "CPU"} or {"ChatGPT", "OpenAI", "Anthropic", "CPU"},
     labels = override and {"Use Global Settings", "ChatGPT Account", "OpenAI API", "Anthropic API", "Built-In CPU"}
                       or {"ChatGPT Account", "OpenAI API", "Anthropic API", "Built-In CPU"},
     default = override and "Global" or "ChatGPT",
     description = "ChatGPT Account uses the server's signed-in account for personal play. API services use paid API keys. Built-In CPU lets the game decide."},
    {id = id .. "_cap", name = "Model", type = "choice", show_if = provider, show_values = services,
     options = {"Large", "Medium", "Small"}, default = "Large",
     labels = {"GPT-6.3 Astra", "GPT-6.2 Sol", "GPT-6 Luna"}, labels_by = provider,
     variants = {{value = "Anthropic", labels = {"Claude Opus 5.5", "Claude Sonnet 5.5", "Claude Haiku 5.5"}}},
     description = "Timed decisions and minigame levels may use smaller models."},
    {id = id .. "_effort", name = "Effort", type = "choice", show_if = provider, show_values = services,
     options = {"Extra high", "High", "Medium", "Low"}, default = "Medium",
     labels = {"Extra High", "High", "Medium (Default)", "Low"},
     description = "Timed decisions and minigame reviews never exceed this reasoning effort."},
  }
end

local players = settings("ai", false)
players[#players+1] = {id = "ai_customize", name = "Customize by Character", type = "toggle", default = false,
  description = "Override the global settings for individual CPU characters. Turning this off preserves your overrides."}
local function character(id, name)
  players[#players+1] = {name = name, type = "group", show_if = "ai_customize", settings = settings("ai_" .. id, true)}
end
character("mario", "Mario")
character("luigi", "Luigi")
character("peach", "Peach")
character("yoshi", "Yoshi")
character("wario", "Wario")
character("dk", "DK")
character("waluigi", "Waluigi")
character("daisy", "Daisy")

return {
  name = "AI Players",
  api = 7,
  version = 5,
  games = {{name = "MarioParty3"}},
  -- Load Automatic Marking above AI Players on the Bingo tab. Both switches remain independent.
  requires = {{"marioparty3", version = 3}, "event_log"},
  servers = {decide = "marioparty3/match_server/decide"},
  features = {
    {id = "ai_decide", name = "AI Players", on = false,
     description = "Use the match server for CPU decisions. Humans always play their own turns. Enable this with Connect to Bingo for human foe requests."},
  },
  settings = {
    {id = "ai_keys", name = "API Keys", type = "group",
     description = "Only the host connects in netplay. Keys stay out of the shared settings and go to the " ..
                   "match server, which keeps them in memory. Leave blank to use the server's own credentials.",
     settings = {
       {id = "openai_key", name = "OpenAI API", type = "text", default = "", host = false, sensitive = true,
        description = "An OpenAI API key (platform.openai.com), for OpenAI API players only."},
       {id = "anthropic_key", name = "Anthropic API", type = "text", default = "", host = false, sensitive = true,
        description = "An Anthropic API key (console.anthropic.com), for the characters on Anthropic."},
     }},
    {id = "ai_defaults", name = "All CPUs", type = "group", settings = players},
  },
  sections = {
    {name = "Bingo",
     items = {"ai_decide", "ai_defaults", "ai_keys"}}, -- Keep API Keys last.
  },
}
