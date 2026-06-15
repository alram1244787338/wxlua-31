-----------------------------------------------------------------------------
-- Name:        test_debug_path_normalize.wx.lua
-- Purpose:     Regression tests for NormalizeDebugFilePath and the debug
--              break-event file-matching logic used by editor.wx.lua.
-- How to run:  wxlua test_debug_path_normalize.wx.lua
--              (or load inside the editor sample and call RunTests())
-----------------------------------------------------------------------------

-- Load the wxLua module if running standalone
package.cpath = package.cpath..";./?.dll;./?.so;../lib/?.so;../lib/vc_dll/?.dll;../lib/bcc_dll/?.dll;../lib/mingw_dll/?.dll;"
local has_wx, wx = pcall(require, "wx")

local tests_run    = 0
local tests_passed = 0
local tests_failed = 0

local function PrintResult(ok, label)
    tests_run = tests_run + 1
    if ok then
        tests_passed = tests_passed + 1
        print(string.format("  PASS  %s", label))
    else
        tests_failed = tests_failed + 1
        print(string.format("  FAIL  %s", label))
    end
end

---------------------------------------------------------------------------
-- Standalone mock layer – allows running without a real wxLua runtime.
-- When wx is available the real NormalizeDebugFilePath (loaded from
-- editor.wx.lua) is tested instead.
---------------------------------------------------------------------------

if not has_wx then
    -- Minimal wx shim
    wx = {}
    wx.wxIsAbsolutePath = function(p)
        -- Unix absolute
        if p:sub(1,1) == "/" then return true end
        -- Windows absolute  C:/ or C:\
        if p:match("^%a:[/\\]") then return true end
        return false
    end
    wx.wxGetCwd = function() return "/home/user/project" end
    wx.wxFileName = function(path)
        local obj = {}
        obj._path = path
        function obj:Normalize()
            -- Resolve ".." and "."
            local parts = {}
            -- Normalise separators first
            local p = self._path:gsub("\\", "/")
            for segment in p:gmatch("[^/]+") do
                if segment == "." then
                    -- skip
                elseif segment == ".." then
                    if #parts > 0 then table.remove(parts) end
                else
                    table.insert(parts, segment)
                end
            end
            -- Rebuild
            if p:sub(1,1) == "/" then
                self._path = "/" .. table.concat(parts, "/")
            else
                self._path = table.concat(parts, "/")
            end
        end
        function obj:GetFullPath()
            return self._path
        end
        return obj
    end
    -- Make it a global so NormalizeDebugFilePath can see it
    _G.wx = wx
end

---------------------------------------------------------------------------
-- Load NormalizeDebugFilePath from editor.wx.lua.
-- We extract just the function definition to avoid running the entire
-- editor script (which creates GUI objects).
---------------------------------------------------------------------------

local function LoadNormalizeFunction()
    -- Try the global first (might already be defined if loaded in-editor)
    if type(_G.NormalizeDebugFilePath) == "function" then
        return _G.NormalizeDebugFilePath
    end

    -- Otherwise, read the source and extract the function
    local handle = io.open("editor.wx.lua", "r")
    if not handle then
        -- Try relative to samples/
        handle = io.open("samples/editor.wx.lua", "r")
    end
    if not handle then
        handle = io.open("../samples/editor.wx.lua", "r")
    end
    if not handle then
        print("WARNING: Could not locate editor.wx.lua to extract NormalizeDebugFilePath")
        print("         Defining inline copy for testing.")
        -- Inline fallback copy of the function (kept in sync manually)
        return function(path)
            if not path or path == "" then return nil end
            local stripped = path:match("^@*(.*)$")
            if stripped == "" then return nil end
            stripped = string.gsub(stripped, "\\", "/")
            local cygDrive, cygRest = stripped:match("^/cygdrive/([%a])/(.*)$")
            if cygDrive then
                stripped = string.upper(cygDrive) .. ":/" .. cygRest
            end
            if wx.wxIsAbsolutePath(stripped) == false then
                local cwd = wx.wxGetCwd()
                cwd = string.gsub(cwd, "\\", "/")
                if cwd:sub(-1) ~= "/" then cwd = cwd .. "/" end
                stripped = cwd .. stripped
            end
            local fn = wx.wxFileName(stripped)
            fn:Normalize(2 + 8 + 16)
            local full = fn:GetFullPath()
            full = string.gsub(full, "\\", "/")
            full = string.lower(full)
            if full:len() > 3 and full:sub(-1) == "/" then
                full = full:sub(1, -2)
            end
            return full
        end
    end

    local source = handle:read("*a")
    handle:close()

    -- Extract the NormalizeDebugFilePath function body
    local funcSource = source:match(
        "(function NormalizeDebugFilePath%(path%).*?^end)")
    if funcSource then
        local fn, err = loadstring(funcSource)
        if fn then
            fn()
            return _G.NormalizeDebugFilePath
        else
            print("ERROR compiling extracted function: " .. tostring(err))
        end
    else
        print("ERROR: Could not extract NormalizeDebugFilePath from source")
    end
    return nil
end

local Normalize = LoadNormalizeFunction()
if not Normalize then
    print("FATAL: Cannot run tests without NormalizeDebugFilePath")
    os.exit(1)
end

---------------------------------------------------------------------------
-- Test suite
---------------------------------------------------------------------------

print("\n=== NormalizeDebugFilePath regression tests ===\n")

-- 1. Basic: @ prefix stripping
PrintResult(
    Normalize("@/home/user/test.lua") == "/home/user/test.lua",
    "Strip single @ prefix from absolute Unix path"
)

PrintResult(
    Normalize("@@/home/user/test.lua") == "/home/user/test.lua",
    "Strip multiple @ prefixes"
)

PrintResult(
    Normalize("/home/user/test.lua") == "/home/user/test.lua",
    "No @ prefix – absolute Unix path unchanged"
)

-- 2. Empty / nil inputs
PrintResult(
    Normalize(nil) == nil,
    "nil input returns nil"
)

PrintResult(
    Normalize("") == nil,
    "Empty string returns nil"
)

PrintResult(
    Normalize("@") == nil,
    "Lone @ returns nil"
)

-- 3. Relative path resolution
PrintResult(
    Normalize("scripts/test.lua") == "/home/user/project/scripts/test.lua",
    "Relative path resolved against cwd"
)

PrintResult(
    Normalize("@scripts/test.lua") == "/home/user/project/scripts/test.lua",
    "@ prefix + relative path resolved"
)

-- 4. Backslash normalisation
PrintResult(
    Normalize("/home/user\\project\\test.lua") == "/home/user/project/test.lua",
    "Mixed backslashes converted to forward slashes"
)

PrintResult(
    Normalize("C:\\Users\\dev\\test.lua") == "c:/users/dev/test.lua",
    "Windows backslash path normalised and lowercased"
)

-- 5. Dot / dotdot resolution
PrintResult(
    Normalize("/home/user/project/../project/test.lua") == "/home/user/project/test.lua",
    "Parent directory (..) resolved"
)

PrintResult(
    Normalize("/home/user/./project/test.lua") == "/home/user/project/test.lua",
    "Current directory (.) resolved"
)

-- 6. Case insensitivity
PrintResult(
    Normalize("/Home/User/Test.lua") == "/home/user/test.lua",
    "Path lowercased for case-insensitive matching"
)

PrintResult(
    Normalize("/HOME/USER/TEST.LUA") == Normalize("/home/user/test.lua"),
    "Different case inputs produce identical normalised output"
)

-- 7. Cygwin path handling
PrintResult(
    Normalize("/cygdrive/c/Users/dev/test.lua") == "c:/users/dev/test.lua",
    "Cygwin /cygdrive/c/ path converted to C:/"
)

PrintResult(
    Normalize("/cygdrive/d/project/test.lua") == "d:/project/test.lua",
    "Cygwin /cygdrive/d/ path converted to D:/"
)

-- 8. Trailing separator
PrintResult(
    Normalize("/home/user/project/") == "/home/user/project",
    "Trailing slash stripped"
)

-- 9. Same file, different representations produce same output
local abs1  = Normalize("/home/user/project/test.lua")
local abs2  = Normalize("@/home/user/project/test.lua")
local rel1  = Normalize("test.lua")  -- resolved against cwd /home/user/project
PrintResult(
    abs1 == abs2,
    "Same file: absolute and @-prefixed absolute match"
)
-- Note: rel1 resolves to /home/user/project/test.lua which matches abs1
PrintResult(
    abs1 == rel1,
    "Same file: absolute and relative (from cwd) match"
)

-- 10. Windows path with forward slashes
PrintResult(
    Normalize("C:/Users/dev/test.lua") == "c:/users/dev/test.lua",
    "Windows path with forward slashes normalised"
)

-- 11. Mixed separators in Cygwin context
PrintResult(
    Normalize("C:\\Users\\dev/project\\test.lua") == "c:/users/dev/project/test.lua",
    "Mixed Windows/Unix separators normalised"
)

---------------------------------------------------------------------------
-- Integration-level tests: simulate the break-event matching logic
---------------------------------------------------------------------------

print("\n=== Break-event matching simulation tests ===\n")

-- Simulated open documents table (mimics editor.wx.lua's openDocuments)
local mockOpenDocuments = {
    [1001] = {
        editor   = { GetId = function() return 1001 end },
        filePath = "/home/user/project/main.lua",
        index    = 0,
    },
    [1002] = {
        editor   = { GetId = function() return 1002 end },
        filePath = "/home/user/project/utils.lua",
        index    = 1,
    },
    [1003] = {
        editor   = { GetId = function() return 1003 end },
        filePath = nil,  -- untitled document
        index    = 2,
    },
}

local function MakeDebugFileName(editor, filePath)
    if not filePath then
        return "file" .. tostring(editor)
    end
    return filePath
end

-- Replicates FindOpenDocumentByPath from editor.wx.lua
local function FindOpenDocumentByPath(eventNormPath)
    if not eventNormPath then return nil end
    for id, document in pairs(mockOpenDocuments) do
        local docPath = MakeDebugFileName(document.editor, document.filePath)
        local docNorm = Normalize(docPath)
        if docNorm and docNorm == eventNormPath then
            return document
        end
    end
    -- basename fallback
    local eventBaseName = eventNormPath:match("[^/]*$") or ""
    if eventBaseName ~= "" then
        local candidates = {}
        for id, document in pairs(mockOpenDocuments) do
            local docNorm = Normalize(
                MakeDebugFileName(document.editor, document.filePath))
            if docNorm then
                local docBase = docNorm:match("[^/]*$") or ""
                if docBase == eventBaseName then
                    table.insert(candidates, document)
                end
            end
        end
        if #candidates == 1 then
            return candidates[1]
        end
    end
    return nil
end

-- Test: absolute path matches open document
local doc = FindOpenDocumentByPath(Normalize("/home/user/project/main.lua"))
PrintResult(
    doc ~= nil and doc.index == 0,
    "Absolute path finds open document (main.lua)"
)

-- Test: @-prefixed path matches open document
doc = FindOpenDocumentByPath(Normalize("@/home/user/project/main.lua"))
PrintResult(
    doc ~= nil and doc.index == 0,
    "@-prefixed path finds open document (main.lua)"
)

-- Test: relative path matches open document (cwd = /home/user/project)
doc = FindOpenDocumentByPath(Normalize("main.lua"))
PrintResult(
    doc ~= nil and doc.index == 0,
    "Relative path finds open document (main.lua from cwd)"
)

-- Test: different case matches open document
doc = FindOpenDocumentByPath(Normalize("/Home/User/Project/Main.lua"))
PrintResult(
    doc ~= nil and doc.index == 0,
    "Different case path finds open document (Main.lua)"
)

-- Test: dotdot path matches open document
doc = FindOpenDocumentByPath(Normalize("/home/user/project/sub/../main.lua"))
PrintResult(
    doc ~= nil and doc.index == 0,
    "Path with .. finds open document (main.lua)"
)

-- Test: different file does NOT match
doc = FindOpenDocumentByPath(Normalize("/home/user/project/other.lua"))
PrintResult(
    doc == nil,
    "Non-existent file returns nil (no false match)"
)

-- Test: untitled document does not match anything
doc = FindOpenDocumentByPath(Normalize("file" .. tostring(mockOpenDocuments[1003].editor)))
PrintResult(
    doc == nil,
    "Untitled synthetic name does not false-match"
)

-- Test: basename fallback when file not yet normalisable
-- Simulate: event has full path, doc has same basename but different dir
mockOpenDocuments[1004] = {
    editor   = { GetId = function() return 1004 end },
    filePath = "/different/path/helper.lua",
    index    = 3,
}
doc = FindOpenDocumentByPath(Normalize("/other/location/helper.lua"))
PrintResult(
    doc ~= nil and doc.index == 3,
    "Basename fallback finds unique match (helper.lua)"
)

-- Test: basename fallback does NOT match when ambiguous
mockOpenDocuments[1005] = {
    editor   = { GetId = function() return 1005 end },
    filePath = "/another/place/helper.lua",
    index    = 4,
}
doc = FindOpenDocumentByPath(Normalize("/yet/another/helper.lua"))
PrintResult(
    doc == nil,
    "Basename fallback returns nil when multiple candidates exist"
)

-- Cleanup extra mock docs
mockOpenDocuments[1004] = nil
mockOpenDocuments[1005] = nil

---------------------------------------------------------------------------
-- ignoredFilesList tests
---------------------------------------------------------------------------

print("\n=== ignoredFilesList normalisation tests ===\n")

local ignoredFilesList = {}

local function DebuggerIgnoreFile(fileName)
    local norm = Normalize(fileName)
    if not norm then return false end
    for idx, ignoreFile in pairs(ignoredFilesList) do
        if ignoreFile == norm then
            return true
        end
    end
    return false
end

-- Add file in one path format
table.insert(ignoredFilesList, Normalize("@/home/user/project/ignored.lua"))

-- Check with different format
PrintResult(
    DebuggerIgnoreFile("/home/user/project/ignored.lua"),
    "Ignored file recognised with absolute path (added with @ prefix)"
)

PrintResult(
    DebuggerIgnoreFile("@/Home/User/Project/Ignored.lua"),
    "Ignored file recognised with different case"
)

PrintResult(
    not DebuggerIgnoreFile("/home/user/project/other.lua"),
    "Non-ignored file correctly returns false"
)

---------------------------------------------------------------------------
-- Summary
---------------------------------------------------------------------------

print(string.format(
    "\n=== Results: %d/%d passed, %d failed ===\n",
    tests_passed, tests_run, tests_failed))

if tests_failed > 0 then
    os.exit(1)
end
