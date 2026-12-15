-- rmg.json: JSON text for plain data, and plain data from JSON text (require "rmg.json"), for the messages scripts
-- exchange with a server. An object's keys are sorted, so the same data is always the same text; whole numbers have
-- no fraction (JSON has one kind of number), and other numbers have the fewest digits that read back as the same
-- number.
--
-- Lua has one table for both: a table whose keys are 1..n is an array (an empty table too), any other an object.
-- json.object(t) marks a table as an object, for an empty one (decode makes plain tables, which a script can keep in
-- its state: an empty object comes back as an empty array). json.object(t, first) also names keys to write first, in
-- that order, before the rest (still sorted): json.object({text = "hi", f = 9}, {"f"}) is {"f":9,"text":"hi"}.
-- json.null stands for null.
local M = {}

M.null = {}
local OBJECT = {}

function M.object(t, first)
  return setmetatable(t or {}, {json = OBJECT, first = first})
end

local function isObject(t)
  local mt = getmetatable(t)
  return mt ~= nil and mt.json == OBJECT
end

local ESCAPES = {['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f', ['\n'] = '\\n', ['\r'] = '\\r',
                 ['\t'] = '\\t'}

local function quote(s)
  -- Long hex or base64 payloads rarely contain a character to escape.
  -- Plain finds use the native byte search instead of the pattern engine.
  if #s > 4096 and not s:find('"', 1, true) and not s:find(string.char(92), 1, true) then
    local plain = true
    for c = 0, 31 do
      if s:find(string.char(c), 1, true) then plain = false; break end
    end
    if plain then return '"' .. s .. '"' end
  end
  return '"' .. s:gsub('[\0-\31"\\]', function(c)
    return ESCAPES[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function isArray(t)
  if isObject(t) then return false end
  local n = 0
  for k in pairs(t) do
    if math.type(k) ~= "integer" or k < 1 then return false end
    n = n + 1
  end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local function number(v)
  if math.type(v) == "integer" then return string.format("%d", v) end
  if v ~= v or v == math.huge or v == -math.huge then error("json: can't write " .. tostring(v)) end
  if v == math.floor(v) and math.abs(v) < 2^63 then return string.format("%d", math.tointeger(v)) end
  for digits = 15, 16 do
    local s = string.format("%." .. digits .. "g", v)
    if tonumber(s) == v then return s end
  end
  return string.format("%.17g", v)
end

local function encode(v, out)
  local t = type(v)
  if v == M.null or v == nil then
    out[#out + 1] = "null"
  elseif t == "boolean" then
    out[#out + 1] = v and "true" or "false"
  elseif t == "number" then
    out[#out + 1] = number(v)
  elseif t == "string" then
    out[#out + 1] = quote(v)
  elseif t == "table" then
    if isArray(v) then
      if #v == 0 and not isObject(v) then
        out[#out + 1] = "[]"
        return
      end
      out[#out + 1] = "["
      for i, e in ipairs(v) do
        if i > 1 then out[#out + 1] = "," end
        encode(e, out)
      end
      out[#out + 1] = "]"
    else
      local keys = {}
      for k in pairs(v) do
        if type(k) ~= "string" then k = tostring(k) end
        keys[#keys + 1] = k
      end
      table.sort(keys)
      -- (the keys json.object named first, those the object has, in their order)
      local mt = getmetatable(v)
      if mt and mt.json == OBJECT and mt.first then
        local named, ordered = {}, {}
        for _, k in ipairs(mt.first) do
          if v[k] ~= nil and not named[k] then named[k] = true; ordered[#ordered + 1] = k end
        end
        for _, k in ipairs(keys) do if not named[k] then ordered[#ordered + 1] = k end end
        keys = ordered
      end
      if #keys == 0 then
        out[#out + 1] = "{}"
        return
      end
      out[#out + 1] = "{"
      for i, k in ipairs(keys) do
        if i > 1 then out[#out + 1] = "," end
        out[#out + 1] = quote(k)
        out[#out + 1] = ":"
        local e = v[k]
        if e == nil then e = v[math.tointeger(tonumber(k)) or k] end
        encode(e, out)
      end
      out[#out + 1] = "}"
    end
  else
    error("json: can't write a " .. t)
  end
end

-- JSON text for a value
function M.encode(v)
  local out = {}
  encode(v, out)
  return table.concat(out)
end

-- The value of JSON text (objects and arrays as tables, null as json.null), or nil and an error
function M.decode(text)
  local pos = 1
  local function fail(what)
    error({json = "json: " .. what .. " at character " .. pos})
  end
  local function space()
    pos = text:find("[^ \t\r\n]", pos) or #text + 1
  end
  local value
  local function str()
    local out = {}
    pos = pos + 1
    while true do
      local c = text:sub(pos, pos)
      if c == "" then fail("an unfinished string") end
      if c == '"' then
        pos = pos + 1
        return table.concat(out)
      elseif c == "\\" then
        local e = text:sub(pos + 1, pos + 1)
        local simple = ({['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'})[e]
        if simple then
          out[#out + 1] = simple
          pos = pos + 2
        elseif e == "u" then
          local hex = text:sub(pos + 2, pos + 5)
          if not hex:match("^%x%x%x%x$") then fail("a bad \\u escape") end
          local code = tonumber(hex, 16)
          pos = pos + 6
          if code >= 0xD800 and code <= 0xDBFF and text:sub(pos, pos + 1) == "\\u" then
            local low = tonumber(text:sub(pos + 2, pos + 5), 16)
            if low and low >= 0xDC00 and low <= 0xDFFF then
              code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
              pos = pos + 6
            end
          end
          out[#out + 1] = utf8.char(code)
        else
          fail("a bad escape")
        end
      else
        local stop = text:find('["\\]', pos) or #text + 1
        out[#out + 1] = text:sub(pos, stop - 1)
        pos = stop
      end
    end
  end
  function value()
    space()
    local c = text:sub(pos, pos)
    if c == "{" then
      local t = {}
      pos = pos + 1
      space()
      if text:sub(pos, pos) == "}" then
        pos = pos + 1
        return t
      end
      while true do
        space()
        if text:sub(pos, pos) ~= '"' then fail("a key expected") end
        local k = str()
        space()
        if text:sub(pos, pos) ~= ":" then fail("':' expected") end
        pos = pos + 1
        t[k] = value()
        space()
        local d = text:sub(pos, pos)
        pos = pos + 1
        if d == "}" then return t end
        if d ~= "," then fail("',' or '}' expected") end
      end
    elseif c == "[" then
      local t = {}
      pos = pos + 1
      space()
      if text:sub(pos, pos) == "]" then
        pos = pos + 1
        return t
      end
      while true do
        t[#t + 1] = value()
        space()
        local d = text:sub(pos, pos)
        pos = pos + 1
        if d == "]" then return t end
        if d ~= "," then fail("',' or ']' expected") end
      end
    elseif c == '"' then
      return str()
    elseif text:sub(pos, pos + 3) == "true" then
      pos = pos + 4
      return true
    elseif text:sub(pos, pos + 4) == "false" then
      pos = pos + 5
      return false
    elseif text:sub(pos, pos + 3) == "null" then
      pos = pos + 4
      return M.null
    else
      local n = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not n or n == "" or n == "-" then fail("a value expected") end
      pos = pos + #n
      local v = n:find("[.eE]") and tonumber(n) or math.tointeger(tonumber(n))
      if v == nil then fail("a bad number") end
      return v
    end
  end
  local ok, result = pcall(function()
    local v = value()
    space()
    if pos <= #text then fail("text after the value") end
    return v
  end)
  if ok then return result end
  if type(result) == "table" and result.json then return nil, result.json end
  error(result, 0)
end

return M
