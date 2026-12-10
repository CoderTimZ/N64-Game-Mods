-- Checks the packages' manifests (each given as an argument): each loads (with no libraries, as in RMG), returns a
-- table with a name, and declares the Game Mods API it needs (api = N, a whole number, 1 or more); its version, if it
-- has one, is a whole number, 1 or more; and each of its requires is a package's folder, or {folder, version = N}
-- (which needs API 3). Prints the highest API they need; fails (exit code 1) if one isn't right.
--
--   lua5.4 tools/check.lua */manifest.lua samples/*/manifest.lua
local highest, failed = 0, false
local function whole(x) return math.type(x) == "integer" and x >= 1 end
local function fail(path, why)
  io.stderr:write(path, ": ", why, "\n")
  failed = true
end
for _, path in ipairs(arg) do
  local chunk, why = loadfile(path, "t", {})
  local ok, m = false, why
  if chunk then ok, m = pcall(chunk) end
  if not ok then
    fail(path, tostring(m))
  elseif type(m) ~= "table" or type(m.name) ~= "string" then
    fail(path, "it doesn't return a table with a name")
  elseif not whole(m.api) then
    fail(path, "it doesn't declare the Game Mods API it needs (api = N, a whole number, 1 or more)")
  elseif m.version ~= nil and not whole(m.version) then
    fail(path, "its version isn't a whole number, 1 or more")
  else
    for i, r in ipairs(m.requires or {}) do
      if type(r) == "table" then
        if type(r[1]) ~= "string" or not whole(r.version) then
          fail(path, "requires[" .. i .. "] isn't {folder, version = N}")
        elseif m.api < 3 then
          fail(path, "requires[" .. i .. "] needs a version, which needs api = 3 or more")
        end
      elseif type(r) ~= "string" then
        fail(path, "requires[" .. i .. "] isn't a package's folder")
      end
    end
    highest = math.max(highest, m.api)
  end
end
if failed or highest == 0 then os.exit(1) end
print(highest)
