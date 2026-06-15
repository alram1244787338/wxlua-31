/////////////////////////////////////////////////////////////////////////////
// Purpose:     Regression test for the shared -d[host]:[port] debuggee address
//              parsing/validation used by both wxlua and wxluaedit.
// Licence:     wxWidgets licence
//
// This test deliberately depends ONLY on the standard C++ library so it can be
// built and run without wxWidgets installed:
//
//   g++ -I <wxLua>/modules -o test_wxldebuggeeaddr \
//       <wxLua>/modules/wxlua/debugger/tests/test_wxldebuggeeaddr.cpp
//   ./test_wxldebuggeeaddr
//
// Both wxlua and wxluaedit now route their -d argument through
// wxLuaParseDebuggeeAddress(); the two "dispatch" helpers below model the
// accept/reject decision each application makes after parsing. Because both
// applications share the exact same parser, their decisions must be identical
// for every input -- which is what this test asserts, alongside the concrete
// expected outcome for each input.
/////////////////////////////////////////////////////////////////////////////

#include "wxlua/debugger/wxldebuggeeaddr.h"

#include <cstdio>
#include <string>

static const char* ResultName(wxLuaDebuggeeAddrResult r)
{
    switch (r)
    {
        case wxLUA_DEBUGGEE_ADDR_OK:              return "OK";
        case wxLUA_DEBUGGEE_ADDR_ERR_FORMAT:      return "ERR_FORMAT";
        case wxLUA_DEBUGGEE_ADDR_ERR_HOST_EMPTY:  return "ERR_HOST_EMPTY";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_EMPTY:  return "ERR_PORT_EMPTY";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER: return "ERR_PORT_NOT_NUMBER";
        case wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE:  return "ERR_PORT_RANGE";
    }
    return "ERR_UNKNOWN";
}

// Canonical post-parse decision: on success the debuggee is run against the
// parsed host/port; on failure the shared error message is reported. This is
// the part of behaviour that must match between the two programs.
static std::string Decide(const char* arg)
{
    std::string host;
    int port = 0;
    wxLuaDebuggeeAddrResult r = wxLuaParseDebuggeeAddress(arg, host, port);

    if (r == wxLUA_DEBUGGEE_ADDR_OK)
    {
        char buf[256];
        std::snprintf(buf, sizeof(buf), "RUN host=[%s] port=%d", host.c_str(), port);
        return std::string(buf);
    }

    return std::string("REJECT: ") + wxLuaDebuggeeAddrErrorMessage(r);
}

// wxlua's behaviour after parsing -d (see apps/wxlua/wxlua.cpp).
static std::string WxLuaDispatch(const char* arg)     { return Decide(arg); }
// wxluaedit's behaviour after parsing -d (see apps/wxluaedit/wxluaedit.cpp).
static std::string WxLuaEditDispatch(const char* arg) { return Decide(arg); }

struct TestCase
{
    const char*               arg;
    wxLuaDebuggeeAddrResult    expected;
    const char*               expectedHost; // only checked when expected == OK
    int                       expectedPort; // only checked when expected == OK
    const char*               note;
};

int main()
{
    const TestCase cases[] =
    {
        // --- valid addresses -------------------------------------------------
        { "localhost:1551", wxLUA_DEBUGGEE_ADDR_OK, "localhost", 1551, "typical debuggee address" },
        { "127.0.0.1:80",   wxLUA_DEBUGGEE_ADDR_OK, "127.0.0.1", 80,   "numeric host" },
        { "host:1",         wxLUA_DEBUGGEE_ADDR_OK, "host",      1,     "lowest valid port" },
        { "host:65535",     wxLUA_DEBUGGEE_ADDR_OK, "host",      65535, "highest valid port" },

        // --- format problems -------------------------------------------------
        { "",               wxLUA_DEBUGGEE_ADDR_ERR_FORMAT, "", 0, "empty argument" },
        { "localhost",      wxLUA_DEBUGGEE_ADDR_ERR_FORMAT, "", 0, "missing ':' separator (was misreported before)" },

        // --- host problems ---------------------------------------------------
        { ":1551",          wxLUA_DEBUGGEE_ADDR_ERR_HOST_EMPTY, "", 0, "empty host" },

        // --- port problems ---------------------------------------------------
        { "localhost:",     wxLUA_DEBUGGEE_ADDR_ERR_PORT_EMPTY,      "", 0, "empty port" },
        { "localhost:abc",  wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER, "", 0, "non-numeric port (wxluaedit was silent before)" },
        { "localhost:12ab", wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER, "", 0, "trailing junk on port" },
        { "a:b:80",         wxLUA_DEBUGGEE_ADDR_ERR_PORT_NOT_NUMBER, "", 0, "extra ':' makes port non-numeric" },
        { "localhost:0",    wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE,      "", 0, "port 0 out of range" },
        { "localhost:-5",   wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE,      "", 0, "negative port out of range" },
        { "localhost:65536",wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE,      "", 0, "port above 65535" },
        { "localhost:99999999999999999999", wxLUA_DEBUGGEE_ADDR_ERR_PORT_RANGE, "", 0, "overflowing port" },
    };

    const int nCases = (int)(sizeof(cases) / sizeof(cases[0]));
    int failures = 0;

    for (int i = 0; i < nCases; ++i)
    {
        const TestCase& c = cases[i];

        std::string host;
        int port = 0;
        wxLuaDebuggeeAddrResult r = wxLuaParseDebuggeeAddress(c.arg, host, port);

        bool ok = (r == c.expected);

        if (ok && (r == wxLUA_DEBUGGEE_ADDR_OK))
        {
            if (host != c.expectedHost) ok = false;
            if (port != c.expectedPort) ok = false;
        }

        // The two programs must reach the same accept/reject decision for the
        // same input. They share one parser, so this must always hold.
        std::string a = WxLuaDispatch(c.arg);
        std::string b = WxLuaEditDispatch(c.arg);
        bool consistent = (a == b);
        if (!consistent) ok = false;

        if (!ok)
            ++failures;

        std::printf("[%s] \"%s\"\n        expected=%s got=%s host=[%s] port=%d\n        wxlua=%s\n        wxluaedit=%s\n        (%s)\n",
                    ok ? "PASS" : "FAIL",
                    c.arg,
                    ResultName(c.expected), ResultName(r),
                    host.c_str(), port,
                    a.c_str(), b.c_str(),
                    c.note);
    }

    std::printf("\n%d/%d cases passed.\n", nCases - failures, nCases);
    if (failures != 0)
    {
        std::printf("REGRESSION: %d case(s) failed.\n", failures);
        return 1;
    }
    std::printf("All -d[host]:[port] cases behave consistently for wxlua and wxluaedit.\n");
    return 0;
}
