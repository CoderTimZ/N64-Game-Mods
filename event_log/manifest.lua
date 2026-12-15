-- Event Log: a log of the game's events. Each frame, the fields it watches (the scene, the turn, each player's coins,
-- stars, items, space, landings, the dice...) are compared with the last frame's, and the changes are sent, with the
-- events the game's own functions report (coin changes, menu answers, minigame knock-outs...), on its own named
-- server, "log", to whatever listens there (ai-match's scorer is one). It only reads the game: nothing here changes it.
return {
  name = "Event Log",
  api = 4,
  version = 2,
  games = {{name = "MarioParty3"}},
  requires = {{"marioparty3", version = 1}},
  servers = {log = "log_url"},
  features = {
    {id = "event_log", name = "Automatic Marking", on = false,
     description = "Sends the game's events (coins, stars, items, spaces, dice...) to the match server at the address below, which marks the bingo squares they achieve on the players' cards.",
     settings = {
       {id = "log_url", name = "Listener", type = "text", default = "ws://127.0.0.1:8770/log",
        description = "The WebSocket address the events are sent to: the match server's /log."},
     }},
  },
  -- (on Mario Party 3's Bingo tab: sections of the same name are one tab)
  sections = {
    {name = "Bingo", items = {"event_log"}},
  },
}
