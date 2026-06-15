-- ---------------------------------------------------------------------------
-- Regression test for the editor sample's debugger breakpoint file matching.
--
-- It guards the path-normalization / open-document matching used when the
-- debugger breaks (see NormalizeDebugFileName / FindOpenDocumentForDebugFile
-- in editor.wx.lua): the same file must be recognized no matter how its path
-- is spelled, and an already-open document must be preferred over the file
-- chooser dialog.
--
-- The test loads those functions straight out of editor.wx.lua and exercises
-- them against a tiny pure-Lua 'wx' shim, so it runs under any plain Lua
-- interpreter (5.1+ / LuaJIT) with no wxWidgets build required.
--
--     lua wxLua/samples/editor_debug_filematch_test.lua
-- ---------------------------------------------------------------------------

local scriptPath = (arg and arg[0]) or "editor_debug_filematch_test.lua"
local scriptDir  = string.match(scriptPath, "^(.*[/\\])") or "./"
local sourcePath = scriptDir .. "editor.wx.lua"

-- ---- Pull the real functions out of editor.wx.lua --------------------------

local fh  = assert(io.open(sourcePath, "r"), "cannot open " .. sourcePath)
local src = fh:read("*a")
fh:close()

-- Extract a top-level "function NAME(...) ... end" block. Each target function
-- is terminated by a line that is exactly "end" (column 0); inner block ends
-- are indented, so the literal "\nend\n" reliably marks the function's end.
local function extractFunction(name)
    local startPat = "\nfunction " .. name .. "%("
    local s = assert(string.find(src, startPat), "function not found: " .. name)
    s = s + 1 -- step past the leading newline onto the 'function' keyword
    local _, e = string.find(src, "\nend\n", s, true)
    assert(e, "end-of-function not found for: " .. name)
    return string.sub(src, s, e)
end

local chunkSrc = table.concat({
    extractFunction("MakeDebugFileName"),
    extractFunction("NormalizeDebugFileName"),
    extractFunction("FindOpenDocumentForDebugFile"),
}, "\n")

-- ---- A faithful pure-Lua stand-in for the wx calls we rely on --------------
-- Mirrors wxFileName:Normalize(wxPATH_NORM_DOTS + wxPATH_NORM_ABSOLUTE + ...):
-- relative paths are made absolute against the working directory, and
-- '.'/'..'/duplicate separators are resolved.

local CWD = "/proj"

local wx = {
    wxPATH_NORM_DOTS     = 1,
    wxPATH_NORM_ABSOLUTE = 2,
    wxPATH_NORM_TILDE    = 4,
}

local function isAbsolute(p)
    return string.sub(p, 1, 1) == "/" or string.match(p, "^%a:") ~= nil
end

function wx.wxFileName(path)
    local self = { _path = path }
    function self:Normalize(_flags)
        local p = self._path
        if not isAbsolute(p) then
            p = CWD .. "/" .. p
        end
        local drive = string.match(p, "^(%a:)") or ""
        if drive ~= "" then
            p = string.sub(p, #drive + 1)
        end
        local parts = {}
        for seg in string.gmatch(p, "[^/]+") do
            if seg == "." then
                -- current dir: drop
            elseif seg == ".." then
                if #parts > 0 then table.remove(parts) end
            else
                parts[#parts + 1] = seg
            end
        end
        self._path = drive .. "/" .. table.concat(parts, "/")
    end
    function self:GetFullPath()
        return self._path
    end
    return self
end

-- ---- Load the extracted functions into a sandbox using the shim ------------

local env = {
    wx       = wx,
    string   = string,
    pairs    = pairs,
    tostring = tostring,
    type     = type,
}

local function defineInto(chunk, environment)
    if setfenv and loadstring then          -- Lua 5.1 / LuaJIT
        local f = assert(loadstring(chunk, "=debugfns"))
        setfenv(f, environment)
        return f
    end
    return assert(load(chunk, "=debugfns", "t", environment)) -- Lua 5.2+
end

defineInto(chunkSrc, env)()

local NormalizeDebugFileName        = env.NormalizeDebugFileName
local FindOpenDocumentForDebugFile  = env.FindOpenDocumentForDebugFile
local MakeDebugFileName             = env.MakeDebugFileName

-- ---- Tiny assertion harness ------------------------------------------------

local failures = 0
local function check(cond, msg)
    if cond then
        print("  ok   - " .. msg)
    else
        failures = failures + 1
        print("  FAIL - " .. msg)
    end
end
local function eq(actual, expected, msg)
    check(actual == expected,
          msg .. "  (got: " .. tostring(actual) .. ", want: " .. tostring(expected) .. ")")
end
local function up(s) return string.upper(s) end

-- ---- Group A: every spelling of one file collapses to one canonical path ---

print("Group A: cross-format normalization collapses to one canonical path")
local canonical = "/proj/foo.lua"
local sameFile = {
    "@/proj/foo.lua",         -- Lua '@' file-chunk marker
    "/proj/foo.lua",          -- plain absolute
    "/proj/./foo.lua",        -- '.' segment
    "/proj/sub/../foo.lua",   -- '..' segment
    "\\proj\\foo.lua",        -- Windows separators
    "@\\proj\\.\\foo.lua",    -- '@' + backslashes + '.'
    "foo.lua",                -- relative -> resolved against CWD
    "./foo.lua",              -- relative with leading './'
    "//proj//foo.lua",        -- duplicate separators
}
for _, v in ipairs(sameFile) do
    eq(NormalizeDebugFileName(v), canonical, "normalize " .. string.format("%q", v))
end

print("Group A2: Windows drive paths normalize equal ignoring case/separators")
local winVariants = { "C:\\work\\a.lua", "c:/work/./a.lua", "@C:\\work\\sub\\..\\a.lua" }
for _, v in ipairs(winVariants) do
    eq(up(NormalizeDebugFileName(v)), up("C:/work/a.lua"),
       "win-normalize " .. string.format("%q", v))
end

-- ---- Group B: an already-open document is matched across formats -----------

print("Group B: matches an already-open document across path formats")
local openDocs = {
    [101] = { index = 0, editor = "EDfoo", filePath = "/proj/foo.lua" },
    [102] = { index = 1, editor = "EDa",   filePath = "C:\\work\\a.lua" },
    [103] = { index = 2, editor = "EDbar", filePath = "/proj/bar.lua" },
}
for _, v in ipairs(sameFile) do
    local doc = FindOpenDocumentForDebugFile(openDocs, v)
    check(doc == openDocs[101], "open-match foo.lua via " .. string.format("%q", v))
end
for _, v in ipairs(winVariants) do
    local doc = FindOpenDocumentForDebugFile(openDocs, v)
    check(doc == openDocs[102], "open-match a.lua via " .. string.format("%q", v))
end

-- ---- Group C: an unopened file must NOT match (would prompt to load) -------

print("Group C: an unopened file does not match (would prompt to load)")
local notOpen = { "@/proj/missing.lua", "/elsewhere/foo.lua", "@/proj/foo.luax" }
for _, v in ipairs(notOpen) do
    local doc = FindOpenDocumentForDebugFile(openDocs, v)
    check(doc == nil, "no-match for " .. string.format("%q", v))
end

-- ---- Group D: unsaved buffer matches its synthetic token, not real files ---

print("Group D: unsaved buffer matches its debugger token, not real files")
local unsavedDocs = {
    [201] = { index = 0, editor = "EDscratch", filePath = nil },
}
local token = MakeDebugFileName("EDscratch", nil) -- "fileEDscratch"
eq(token, "fileEDscratch", "synthetic token for an unsaved buffer")
check(FindOpenDocumentForDebugFile(unsavedDocs, token) == unsavedDocs[201],
      "unsaved buffer matches its own token")
check(FindOpenDocumentForDebugFile(unsavedDocs, "@/proj/foo.lua") == nil,
      "a real file does not collide with an unsaved buffer")

-- ---- Summary ---------------------------------------------------------------

print("")
if failures == 0 then
    print("ALL TESTS PASSED")
    os.exit(0)
else
    print(tostring(failures) .. " TEST(S) FAILED")
    os.exit(1)
end
