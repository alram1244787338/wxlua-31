/////////////////////////////////////////////////////////////////////////////
// Purpose:     Shared parsing/validation of the -d[host]:[port] debuggee address
// Author:      wxLua maintainers
// Created:     2026
// Copyright:   (c) 2012 John Labenski. All rights reserved.
// Licence:     wxWidgets licence
/////////////////////////////////////////////////////////////////////////////

#ifndef WX_LUA_DEBUGGEE_ADDR_H
#define WX_LUA_DEBUGGEE_ADDR_H

// This header intentionally has NO wxWidgets dependency. Both the wxlua and
// wxluaedit applications start a debuggee with "-d[host]:[port]"; previously
// each parsed and validated that string with its own slightly different copy,
// which led to inconsistent behaviour and confusing errors. The pure logic
// below is the single source of truth shared by both entry points (and can be
// unit tested without linking wxWidgets).

#include <string>
#include <cstdlib>
#include <cstring>

/// Outcome of parsing a "host:port" debuggee address. Distinguishes a bad
/// host, a bad port, and an overall malformed argument so callers can report a
/// message that points at the actual problem.
enum wxLuaDebuggeeAddrResult
{
    wxLUA_DEBUGGEE_ADDR_OK = 0,             ///< host and port are both valid
    wxLUA_DEBUGGEE_ADDR_ERR_FORMAT,         ///< no ':' separator / nothing to parse
    wxLUA_DEBUGGEE_ADDR_ERR_HOST_EMPTY,     ///< the part before ':' is empty
    wxLUA_DEBUGGEE_ADDR_ERR_PORT_EMPTY,     ///< nothing after ':'
    wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER,///< the port is not a base-10 number
    wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE      ///< the port is not in 1..65535
};

/// Parse a debuggee address of the form "host:port" (as passed via
/// -d[host]:[port]). On success @a host receives the host and @a port the
/// validated port number; on failure both are reset and the specific reason is
/// returned. The host is taken as everything before the first ':'.
inline wxLuaDebuggeeAddrResult
wxLuaParseDebuggeeAddress(const char* arg, std::string& host, int& port)
{
    host.clear();
    port = 0;

    if (arg == NULL)
        return wxLUA_DEBUGGEE_ADDR_ERR_FORMAT;

    const char* colon = strchr(arg, ':');
    if (colon == NULL)
        return wxLUA_DEBUGGEE_ADDR_ERR_FORMAT; // no separator at all

    if (colon == arg)
        return wxLUA_DEBUGGEE_ADDR_ERR_HOST_EMPTY; // ":port"

    const char* portStr = colon + 1;
    if (*portStr == '\0')
        return wxLUA_DEBUGGEE_ADDR_ERR_PORT_EMPTY; // "host:"

    char* endPtr = NULL;
    const long value = strtol(portStr, &endPtr, 10);

    // Require the whole port substring to be consumed as a number; this rejects
    // "12ab", trailing junk, embedded extra ':' and similar garbage.
    if ((endPtr == NULL) || (endPtr == portStr) || (*endPtr != '\0'))
        return wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER;

    if ((value < 1) || (value > 65535))
        return wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE; // also catches strtol overflow

    host.assign(arg, (size_t)(colon - arg));
    port = (int)value;
    return wxLUA_DEBUGGEE_ADDR_OK;
}

/// Human-readable, single-source-of-truth message for a parse result so that
/// wxlua and wxluaedit always report the same thing for the same bad input.
/// The wording makes it clear whether the host, the port, or the overall
/// format is the problem.
inline const char* wxLuaDebuggeeAddrErrorMessage(wxLuaDebuggeeAddrResult result)
{
    switch (result)
    {
        case wxLUA_DEBUGGEE_ADDR_OK:
            return "";
        case wxLUA_DEBUGGEE_ADDR_ERR_FORMAT:
            return "The wxLua debugger argument is malformed, expected -d[host]:[port] (missing ':' separator).";
        case wxLUA_DEBUGGEE_ADDR_ERR_HOST_EMPTY:
            return "The wxLua debugger server host name is empty: -d[host]:[port].";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_EMPTY:
            return "The wxLua debugger server port is empty: -d[host]:[port].";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER:
            return "The wxLua debugger server port is not a number: -d[host]:[port].";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE:
            return "The wxLua debugger server port must be between 1 and 65535: -d[host]:[port].";
    }
    return "The wxLua debugger -d[host]:[port] argument is invalid.";
}

#endif // WX_LUA_DEBUGGEE_ADDR_H
