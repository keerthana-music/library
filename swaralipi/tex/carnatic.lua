-- carnatic.lua : shorthand -> LaTeX for Carnatic notation (used by carnatic.sty)
carnatic = carnatic or {}
local C = carnatic

-- Talam structures: anga lengths in aksharas
C.talas = {
  ["adi"]          = {4, 2, 2},
  ["rupaka"]       = {2, 4},
  ["misra chapu"]  = {3, 2, 2},
  ["khanda chapu"] = {2, 3},
  ["triputa"]      = {3, 2, 2},
  ["jhampa"]       = {7, 1, 2},
  ["ata"]          = {5, 5, 2, 2},
  ["dhruva"]       = {4, 2, 4, 4},
  ["eka"]          = {4},
}
C.tala = { name = "Adi", angas = {4, 2, 2}, kalai = 1, nadai = 4 }
C.specfixed = false

function C.settala(name)
  C.tala.name = name
  local t = C.talas[string.lower(name)]
  if t and not C.specfixed then C.tala.angas = t end
end

function C.setspec(angas, kalai, nadai)
  local a = {}
  for n in tostring(angas):gmatch("%d+") do a[#a + 1] = tonumber(n) end
  if #a == 0 then tex.error("carnatic: bad talam structure '" .. angas .. "'"); return end
  C.tala.angas = a
  C.tala.kalai = tonumber(kalai) or 1
  C.tala.nadai = tonumber(nadai) or 4
  C.specfixed = true
end

local function beats()
  local n = 0
  for _, a in ipairs(C.tala.angas) do n = n + a end
  return n * C.tala.kalai
end

local swarachars = "srgmpdnSRGMPDN"
local function is_swara(c) return c ~= "" and swarachars:find(c, 1, true) ~= nil end

local function closing(s, i, open, close)
  -- index of the matching close for an opener at i (handles nesting)
  local depth, k = 0, i
  while k <= #s do
    if s:sub(k, k + #open - 1) == open then depth = depth + 1; k = k + #open
    elseif s:sub(k, k + #close - 1) == close then
      depth = depth - 1
      if depth == 0 then return k end
      k = k + #close
    else k = k + 1 end
  end
  return #s + 1
end

-- Parse a cell's content into TeX:
--   [..] 2nd speed, (..) tisra (3 per beat), [[..]] 4 per beat, <..> highlight
local function parse(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:sub(i, i)
    if s:sub(i, i + 1) == "[[" then
      local j = s:find("]]", i + 2, true) or (n + 1)
      out[#out + 1] = "\\kalaiiii{" .. parse(s:sub(i + 2, j - 1)) .. "}"
      i = j + 2
    elseif c == "[" then
      local j = s:find("]", i + 1, true) or (n + 1)
      out[#out + 1] = "\\kalaii{" .. parse(s:sub(i + 1, j - 1)) .. "}"
      i = j + 1
    elseif c == "(" then
      local j = s:find(")", i + 1, true) or (n + 1)
      out[#out + 1] = "\\kalaiii{" .. parse(s:sub(i + 1, j - 1)) .. "}"
      i = j + 1
    elseif c == "<" then
      local j = s:find(">", i + 1, true) or (n + 1)
      out[#out + 1] = "\\swdiff{" .. parse(s:sub(i + 1, j - 1)) .. "}"
      i = j + 1
    elseif is_swara(c) then
      local sw, k = c, i + 1
      local sub = s:sub(k, k):match("%d")
      if sub then k = k + 1 end
      local oct = s:sub(k, k)
      local cmd = "\\swmadhya"
      if oct == "'" then cmd = "\\swtara"; k = k + 1
      elseif oct == "." then cmd = "\\swmandra"; k = k + 1 end
      local body = sw
      if sub then body = sw .. "\\swvar{" .. sub .. "}" end
      out[#out + 1] = cmd .. "{" .. body .. "}"
      i = k
    elseif c == "," then out[#out + 1] = "\\karvai{}"; i = i + 1
    elseif c == ";" then out[#out + 1] = "\\karvai\\karvai{}"; i = i + 1
    elseif c == "-" then i = i + 1
    else
      out[#out + 1] = c; i = i + 1
    end
  end
  return table.concat(out)
end
C.parse = parse

-- Split on whitespace, but not inside brackets; drop typed | and || dividers
local function cells(line)
  local res, cur, depth = {}, {}, 0
  for ch in line:gmatch(".") do
    if ch == "[" or ch == "<" or ch == "(" then depth = depth + 1
    elseif ch == "]" or ch == ">" or ch == ")" then depth = depth - 1 end
    if ch:match("%s") and depth <= 0 then
      if #cur > 0 then res[#res + 1] = table.concat(cur); cur = {} end
    else
      cur[#cur + 1] = ch
    end
  end
  if #cur > 0 then res[#res + 1] = table.concat(cur) end
  local clean = {}
  for _, t in ipairs(res) do
    if not t:match("^|+$") then clean[#clean + 1] = t end
  end
  return clean
end

local function texescape(s)
  return (s:gsub("[\\&%%$#_{}^]", function(c)
    if c == "\\" then return "\\textbackslash{}" end
    if c == "^" then return "\\textasciicircum{}" end
    return "\\" .. c
  end))
end

-- A sahityam cell: syllables of the cell's swaras joined by ~ ; _ = empty;
-- a trailing - marks a word continuing into the next syllable (not printed)
local function sahitya_cell(t)
  if t == "_" then return "" end
  local parts = {}
  for piece in (t .. "~"):gmatch("([^~]*)~") do
    if piece ~= "_" and piece ~= "" then
      piece = piece:gsub("%-$", "")
      parts[#parts + 1] = texescape(piece)
    end
  end
  return table.concat(parts, "\\ ")
end

local function sahitya_cells(line)
  local res = {}
  for t in line:gmatch("%S+") do
    if not t:match("^|+$") then res[#res + 1] = sahitya_cell(t) end
  end
  return res
end

-- One avartanam: swara line + optional sahitya line
function C.avartanam(sw, sa)
  local nb = beats()
  local sc = cells(sw)
  local yc = sahitya_cells(sa or "")
  local spec, row1, row2 = {}, {}, {}
  local idx = 0
  for a, len in ipairs(C.tala.angas) do
    for _ = 1, len * C.tala.kalai do
      idx = idx + 1
      spec[#spec + 1] = "P"
      row1[#row1 + 1] = sc[idx] and parse(sc[idx]) or ""
      row2[#row2 + 1] = yc[idx] or ""
    end
    spec[#spec + 1] = "D"
    local div = (a == #C.tala.angas) and "\\swdivend" or "\\swdiv"
    row1[#row1 + 1] = div
    row2[#row2 + 1] = ""
  end
  tex.sprint("\\par\\noindent\\begin{carnaticrow}{" .. nb .. "}{" ..
             table.concat(spec) .. "}{" .. #C.tala.angas .. "}")
  tex.sprint(table.concat(row1, "&") .. "\\\\")
  if sa and sa:match("%S") then
    tex.sprint("\\swsahityarow " .. table.concat(row2, "&\\swsahityarow ") .. "\\\\")
  end
  tex.sprint("\\end{carnaticrow}")
  if #sc ~= nb then
    tex.sprint("\\swbeatwarning{" .. #sc .. "}{" .. nb .. "}")
    texio.write_nl("term and log", "Carnatic warning on input line " ..
      (C.srcline or tex.inputlineno) .. ": " .. #sc .. " of " .. nb .. " beats (" ..
      C.tala.name .. ")")
    texio.write_nl("term and log", "")
  end
  tex.sprint("\\par")
end

function C.inline(s) tex.sprint(parse(s)) end
function C.talaname() tex.sprint(C.tala.name) end

local nadainames = { [3] = "ti\\'{s}ra", [4] = "catu\\'{s}ra", [5] = "kha\\d{n}\\d{d}a",
                     [7] = "mi\\'{s}ra", [9] = "sa\\.{n}k\\={\\i}r\\d{n}a" }
function C.talastructure()
  local t = {}
  for _, a in ipairs(C.tala.angas) do t[#t + 1] = tostring(a) end
  local s = table.concat(t, "+")
  if C.tala.kalai > 1 then s = s .. " \\texttimes\\ " .. C.tala.kalai .. " ka\\d{l}ai" end
  s = s .. " = " .. beats() .. " beats"
  if C.tala.nadai ~= 4 then
    s = s .. ", " .. (nadainames[C.tala.nadai] or tostring(C.tala.nadai)) .. " na\\d{d}ai"
  end
  tex.sprint(s)
end

return C
