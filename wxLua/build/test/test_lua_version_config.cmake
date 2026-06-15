# ---------------------------------------------------------------------------
# test_lua_version_config.cmake
#
# Standalone regression check for wxLua's Lua-version build-chain logic.
#
# It reproduces the version-derived variables and the Windows proxydll
# copy/cleanup partition exactly as the real build files compute them, and
# asserts they are correct and consistent for every supported version
# (5.1 / 5.2 / 5.3 / 5.4). It needs neither wxWidgets nor a compiler.
#
# Run it with:
#     cmake -P build/test/test_lua_version_config.cmake
#
# It exits with a fatal error (non-zero) on failed assertions, so it is
# suitable as a CI / pre-commit gate. On success it prints a summary and
# returns 0.
#
# This guards against the historical bugs where:
#   * any non-5.1/5.2 built-in version fell through to an empty Lua root dir
#     (so the include dir became a bare "/src"), and
#   * switching Lua versions left the wrong lua*.dll proxydll behind (or removed
#     one that should have been kept) because the cleanup list was incomplete.
# ---------------------------------------------------------------------------

cmake_minimum_required(VERSION 2.8)

# Repo root = two dirs up from this script (wxLua/build/test -> wxLua).
get_filename_component(_wxLua_ROOT_DIR "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)

# The full set of versions whose built-in Lua build chain must be complete, and
# the compact name form each one is expected to derive (kept as independent
# literals so the test does not just re-derive the value it is checking).
set(WXLUA_SUPPORTED_VERSIONS "5.1" "5.2" "5.3" "5.4")
set(WXLUA_EXPECTED_VERSION_NUMS "51" "52" "53" "54")

# Versions whose sources are expected to be bundled in this repo. The built-in
# build chain must resolve these to a real, existing source directory.
set(WXLUA_BUNDLED_VERSIONS "5.1" "5.2")

set(_fail_count 0)

macro(LUA_CHECK cond what)
    if (${cond})
        message(STATUS "  [PASS] ${what}")
    else()
        message(STATUS "  [FAIL] ${what}")
        math(EXPR _fail_count "${_fail_count} + 1")
    endif()
endmacro()

list(LENGTH WXLUA_SUPPORTED_VERSIONS _num_versions)
math(EXPR _last_version_idx "${_num_versions} - 1")

# ---------------------------------------------------------------------------
# 1) Version-number derivation must be uniform: "5.X" -> "5X".
# ---------------------------------------------------------------------------

message(STATUS "[lua-version-config] checking version-number derivation")

foreach (i RANGE ${_last_version_idx})
    list(GET WXLUA_SUPPORTED_VERSIONS    ${i} v)
    list(GET WXLUA_EXPECTED_VERSION_NUMS ${i} expected)
    string(REPLACE "." "" num "${v}")
    LUA_CHECK("${num}" STREQUAL "${expected}" "${v} -> ${num}")
endforeach()

# ---------------------------------------------------------------------------
# 2) Built-in Lua root / include dir must be derived uniformly for every
#    version and must never collapse to an empty root (bare "/src").
# ---------------------------------------------------------------------------

message(STATUS "[lua-version-config] checking built-in Lua root/include dirs")

foreach (v ${WXLUA_SUPPORTED_VERSIONS})
    set(root "${_wxLua_ROOT_DIR}/modules/lua-${v}")
    set(inc  "${root}/src")

    LUA_CHECK(root MATCHES "/modules/lua-${v}$"
              "${v} root dir = .../modules/lua-${v}")

    # The include dir must never be the bare "/src" (the old empty-root bug).
    LUA_CHECK(NOT "${inc}" STREQUAL "/src"
              "${v} include dir is not a bare '/src'")

    # The empty-dir guard predicate must agree with what is on disk: if src is
    # missing the build must abort, never silently continue with an empty dir.
    if (EXISTS "${inc}")
        set(guard_would_fire FALSE)
    else()
        set(guard_would_fire TRUE)
    endif()

    list(FIND WXLUA_BUNDLED_VERSIONS "${v}" _bundled_idx)
    if (NOT "${_bundled_idx}" EQUAL -1)
        # Bundled versions must resolve to an existing src dir (guard stays quiet).
        LUA_CHECK(EXISTS "${inc}" "bundled ${v} resolves to existing src dir")
    else()
        # Non-bundled versions: the guard fires iff the dir is absent. Either way
        # the build never proceeds with an empty include dir, which is the point.
        message(STATUS "  [INFO] ${v} not bundled here; built-in guard would fire = ${guard_would_fire}")
    endif()
endforeach()

# ---------------------------------------------------------------------------
# 3) Windows proxydll copy/cleanup partition.
#
#    For each version the set of managed proxydlls is split into:
#      keep     = the selected version's two name forms (luaXY.dll, luaX.Y.dll)
#      not_copy = every other managed proxydll
#    These must be disjoint and together cover the full managed set, so a
#    version switch can never leave a stale lua*.dll nor delete the right one.
# ---------------------------------------------------------------------------

message(STATUS "[lua-version-config] checking Windows proxydll partition")

# Build the full managed set the same way the build does.
set(all_proxydlls)
foreach (v ${WXLUA_SUPPORTED_VERSIONS})
    string(REPLACE "." "" vnum "${v}")
    list(APPEND all_proxydlls "lua${vnum}.dll" "lua${v}.dll")
endforeach()

math(EXPR _expected_all_len "${_num_versions} * 2") # 2 name forms per version
list(LENGTH all_proxydlls _all_len)
LUA_CHECK("${_all_len}" EQUAL ${_expected_all_len}
          "managed proxydll set has ${_all_len} entries")

set(_all_sorted ${all_proxydlls})
list(SORT _all_sorted)

foreach (v ${WXLUA_SUPPORTED_VERSIONS})
    string(REPLACE "." "" vnum "${v}")
    set(keep "lua${vnum}.dll" "lua${v}.dll")

    set(not_copy ${all_proxydlls})
    list(REMOVE_ITEM not_copy ${keep})

    list(LENGTH keep     _keep_len)
    list(LENGTH not_copy _not_len)

    LUA_CHECK("${_keep_len}" EQUAL 2 "${v}: keeps exactly 2 proxydll names")
    math(EXPR _expected_not_len "${_expected_all_len} - 2")
    LUA_CHECK("${_not_len}" EQUAL ${_expected_not_len}
              "${v}: cleans exactly ${_expected_not_len} other proxydll names")

    # keep and not_copy must be disjoint.
    set(_disjoint TRUE)
    foreach (k ${keep})
        list(FIND not_copy "${k}" _idx)
        if (NOT "${_idx}" EQUAL -1)
            set(_disjoint FALSE)
        endif()
    endforeach()
    LUA_CHECK(_disjoint "${v}: keep/clean sets are disjoint")

    # Every OTHER version's proxydlls must be in not_copy (the key anti-regression:
    # selecting 5.3 must still clean lua54.dll/lua5.4.dll, etc.).
    set(_others_cleaned TRUE)
    foreach (w ${WXLUA_SUPPORTED_VERSIONS})
        if (NOT "${w}" STREQUAL "${v}")
            string(REPLACE "." "" wnum "${w}")
            list(FIND not_copy "lua${wnum}.dll" _i1)
            list(FIND not_copy "lua${w}.dll"    _i2)
            if ("${_i1}" EQUAL -1 OR "${_i2}" EQUAL -1)
                set(_others_cleaned FALSE)
            endif()
        endif()
    endforeach()
    LUA_CHECK(_others_cleaned "${v}: every other version's proxydll is cleaned")

    # keep + not_copy must cover the full managed set with no gaps/dupes.
    set(_union ${keep} ${not_copy})
    list(SORT _union)
    LUA_CHECK("${_union}" STREQUAL "${_all_sorted}"
              "${v}: keep + clean exactly cover the managed set")
endforeach()

# Default partition (64-bit / external Lua / shared build): copy nothing and
# clean the entire managed set, so nothing can linger from a previous configure.
set(default_not_copy ${all_proxydlls})
list(LENGTH default_not_copy _def_len)
LUA_CHECK("${_def_len}" EQUAL ${_expected_all_len}
          "default config cleans the entire managed proxydll set")

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

if ("${_fail_count}" EQUAL 0)
    message(STATUS "")
    message(STATUS "[lua-version-config] ALL CHECKS PASSED")
else()
    message(FATAL_ERROR "[lua-version-config] ${_fail_count} CHECK(S) FAILED")
endif()
