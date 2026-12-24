-- What the specs use of Lua 5.1 and the game's Lua lacks, for tools/kahlua.sh.
-- Only what runs the specs: a function the mod's code would miss in the game
-- (next, xpcall, ...) must be missing here too.
-- From Specs.java: runFile, fileExists, fileText, specFiles, random, exit.

_G = _G or getfenv()
package = { path = "", loaded = {}, preload = {} }

function dofile(path) return runFile(path) end

function require(name)
  local loaded = package.loaded[name]
  if loaded then return loaded end
  local value
  if package.preload[name] then
    value = package.preload[name](name)
  else
    local file
    package.path:gsub("[^;]+", function(template)
      local path = template:gsub("%?", name)
      if not file and fileExists(path) then file = path end
    end)
    if not file then error("module '" .. name .. "' not found") end
    value = runFile(file)
  end
  if value ~= nil then package.loaded[name] = value end
  if package.loaded[name] == nil then package.loaded[name] = true end
  return package.loaded[name]
end

-- To read only: the examples are written on lua5.1 (COA_WRITE_EXAMPLES).
io = {}
function io.open(path, mode)
  if mode and mode ~= "r" then error("only reads: " .. path) end
  if not fileExists(path) then return nil, path .. ": no such file" end
  return { read = function() return fileText(path) end, close = function() end }
end

-- run.lua lists the spec files with it.
function io.popen()
  local files = {}
  specFiles():gsub("[^\n]+", function(file) files[#files + 1] = file end)
  local i = 0
  return { lines = function() return function() i = i + 1; return files[i] end end, close = function() end }
end

os = os or {}
function os.getenv() return nil end
function os.exit(code) exit(code) end

-- The game has none, and the mod does not use it there (Child.lua wants a
-- random function of its own); many specs leave that out.
math.random = random
