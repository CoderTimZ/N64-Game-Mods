-- Checks the packages' manifests (each given as an argument): each loads (with no libraries, as in RMG), returns a
-- table with a name, and declares the Game Mods API it needs (api = N, a whole number, 1 or more). Prints the highest
-- API they need; fails (exit code 1) if one isn't right.
--
--   lua5.4 tools/check.lua */manifest.lua
local highest, failed = 0, false
for _, path in ipairs(arg) do
  local chunk, why = loadfile(path, "t", {})
  local ok, m = false, why
  if chunk then ok, m = pcall(chunk) end
  if not ok then
    io.stderr:write(path, ": ", tostring(m), "\n")
    failed = true
  elseif type(m) ~= "table" or type(m.name) ~= "string" then
    io.stderr:write(path, ": it doesn't return a table with a name\n")
    failed = true
  elseif math.type(m.api) ~= "integer" or m.api < 1 then
    io.stderr:write(path, ": it doesn't declare the Game Mods API it needs (api = N, a whole number, 1 or more)\n")
    failed = true
  else
    highest = math.max(highest, m.api)
  end
end
if failed or highest == 0 then os.exit(1) end
print(highest)
