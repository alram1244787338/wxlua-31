# ---------------------------------------------------------------------------
# wxLua CMake built-in Lua version validation script
# ---------------------------------------------------------------------------
# This script validates that the CMake configuration for built-in Lua
# versions 5.1/5.2/5.3/5.4 is consistent. It checks:
#   - wxLua_LUA_ROOT_DIR points to an existing directory
#   - wxLua_LUA_INCLUDE_DIR points to an existing directory
#   - Source file lists are defined for the selected version
#   - Proxy DLL files exist for Windows builds
#
# Usage (as a post-configure check, included from the root CMakeLists.txt):
#   include(build/CMakeLuaVersionValidate.cmake)
#
# Or standalone validation (run from the build directory):
#   cmake -P build/CMakeLuaVersionValidate.cmake
#     -DwxLua_LUA_LIBRARY_USE_BUILTIN=TRUE
#     -DwxLua_LUA_LIBRARY_VERSION=5.3
#     -DwxLua_ROOT_DIR=/path/to/wxLua
# ---------------------------------------------------------------------------

# Only validate when using built-in Lua
if (NOT wxLua_LUA_LIBRARY_USE_BUILTIN)
    return()
endif()

set(_errors 0)
set(_version ${wxLua_LUA_LIBRARY_VERSION})

# --- Check wxLua_LUA_ROOT_DIR ---
if (NOT wxLua_LUA_ROOT_DIR OR NOT EXISTS "${wxLua_LUA_ROOT_DIR}")
    message(WARNING "[wxLua-validate] wxLua_LUA_ROOT_DIR is empty or does not exist for Lua ${_version}: '${wxLua_LUA_ROOT_DIR}'")
    math(EXPR _errors "${_errors} + 1")
endif()

# --- Check wxLua_LUA_INCLUDE_DIR ---
if (NOT wxLua_LUA_INCLUDE_DIR OR NOT EXISTS "${wxLua_LUA_INCLUDE_DIR}")
    message(WARNING "[wxLua-validate] wxLua_LUA_INCLUDE_DIR is empty or does not exist for Lua ${_version}: '${wxLua_LUA_INCLUDE_DIR}'")
    math(EXPR _errors "${_errors} + 1")
endif()

# --- Check that lua.h exists in the include dir ---
if (wxLua_LUA_INCLUDE_DIR AND EXISTS "${wxLua_LUA_INCLUDE_DIR}")
    if (NOT EXISTS "${wxLua_LUA_INCLUDE_DIR}/lua.h")
        message(WARNING "[wxLua-validate] lua.h not found in wxLua_LUA_INCLUDE_DIR: '${wxLua_LUA_INCLUDE_DIR}/lua.h'")
        math(EXPR _errors "${_errors} + 1")
    endif()
endif()

# --- Check version number mapping ---
if (NOT wxLua_LUA_LIBRARY_VERSION_NUM)
    message(WARNING "[wxLua-validate] wxLua_LUA_LIBRARY_VERSION_NUM is not set for Lua ${_version}")
    math(EXPR _errors "${_errors} + 1")
endif()

# --- Check source file list is defined ---
if (DEFINED wxLua_LUA_LIBRARY_VERSION_NUM)
    set(_srcvar "LuaLib_ADD_LIBRARY_FULL_FILES_${wxLua_LUA_LIBRARY_VERSION_NUM}")
    # Note: This variable is set in modules/CMakeLists.txt, so it may not
    # be available during standalone validation. We only check if we can.
    if (DEFINED ${_srcvar})
        list(LENGTH ${_srcvar} _srccount)
        if (_srccount LESS 1)
            message(WARNING "[wxLua-validate] Source file list ${_srcvar} is empty for Lua ${_version}")
            math(EXPR _errors "${_errors} + 1")
        endif()
    endif()
endif()

# --- Check Lua source directory exists ---
if (wxLua_LUA_ROOT_DIR AND EXISTS "${wxLua_LUA_ROOT_DIR}")
    if (NOT EXISTS "${wxLua_LUA_ROOT_DIR}/src")
        message(WARNING "[wxLua-validate] Lua source subdirectory not found: '${wxLua_LUA_ROOT_DIR}/src'")
        math(EXPR _errors "${_errors} + 1")
    endif()
endif()

# --- Check proxy DLL files (Windows only) ---
if (WIN32 AND wxLua_ROOT_DIR)
    set(_proxydir "${wxLua_ROOT_DIR}/modules/luaproxydll")
    if (EXISTS "${_proxydir}")
        if (wxLua_LUA_LIBRARY_VERSION_NUM)
            if (NOT EXISTS "${_proxydir}/lua${wxLua_LUA_LIBRARY_VERSION_NUM}.dll")
                message(WARNING "[wxLua-validate] Proxy DLL not found: '${_proxydir}/lua${wxLua_LUA_LIBRARY_VERSION_NUM}.dll'")
                math(EXPR _errors "${_errors} + 1")
            endif()
        endif()
        if (wxLua_LUA_LIBRARY_VERSION)
            if (NOT EXISTS "${_proxydir}/lua${wxLua_LUA_LIBRARY_VERSION}.dll")
                message(WARNING "[wxLua-validate] Proxy DLL not found: '${_proxydir}/lua${wxLua_LUA_LIBRARY_VERSION}.dll'")
                math(EXPR _errors "${_errors} + 1")
            endif()
        endif()
    endif()
endif()

# --- Summary ---
if (_errors GREATER 0)
    message(WARNING "[wxLua-validate] Built-in Lua ${_version} configuration validation found ${_errors} issue(s).")
else()
    message(STATUS "[wxLua-validate] Built-in Lua ${_version} configuration is valid.")
endif()
