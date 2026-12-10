-- Mario Party: the code the Mario Party games' packages share (marioparty1, marioparty2, marioparty3 list it in
-- their requires). A library: no games of its own, and no features or settings (each game's manifest has them).
return {
  name = "mp_lib",
  api = 3, -- (config_of)
  version = 1, -- (what other packages can rely on: see init.lua's header)
}
