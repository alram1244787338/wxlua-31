/////////////////////////////////////////////////////////////////////////////
// Purpose:     Regression tests for wxLuaParseDebuggeeArg()
// Author:      wxLua contributors
// Created:     2025
// Licence:     wxWidgets licence
/////////////////////////////////////////////////////////////////////////////
//
// Minimal test program that exercises the shared -d[host]:[port] parser
// used by both wxlua and wxluaedit.  Build and run; the process exits
// with status 0 on success and non-zero on any failure.
//
// Both programs parse the same argument through the same function, so
// this single test covers both entry points for parsing consistency.
/////////////////////////////////////////////////////////////////////////////

#include "wx/wxprec.h"

#ifndef WX_PRECOMP
    #include "wx/wx.h"
#endif

#include "wxlua/debugger/wxldtarg.h"

#include <stdio.h>

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

static int g_tests_run    = 0;
static int g_tests_passed = 0;
static int g_tests_failed = 0;

#define EXPECT_OK(input, expectedHost, expectedPort)                          \
    do {                                                                      \
        g_tests_run++;                                                        \
        wxString host_;                                                       \
        int      port_ = 0;                                                   \
        wxString err_  = wxLuaParseDebuggeeArg(wxT(input), host_, port_);     \
        if (!err_.IsEmpty())                                                  \
        {                                                                     \
            g_tests_failed++;                                                 \
            fprintf(stderr, "FAIL [%d] %s:%d: input '%s' should be valid "    \
                    "but got error: %s\n",                                    \
                    g_tests_run, __FILE__, __LINE__, input,                   \
                    (const char*)err_.mb_str());                              \
        }                                                                     \
        else if (host_ != wxT(expectedHost))                                  \
        {                                                                     \
            g_tests_failed++;                                                 \
            fprintf(stderr, "FAIL [%d] %s:%d: input '%s': expected host "     \
                    "'%s' but got '%s'\n",                                    \
                    g_tests_run, __FILE__, __LINE__, input, expectedHost,     \
                    (const char*)host_.mb_str());                             \
        }                                                                     \
        else if (port_ != (expectedPort))                                     \
        {                                                                     \
            g_tests_failed++;                                                 \
            fprintf(stderr, "FAIL [%d] %s:%d: input '%s': expected port "     \
                    "%d but got %d\n",                                        \
                    g_tests_run, __FILE__, __LINE__, input, expectedPort,     \
                    port_);                                                   \
        }                                                                     \
        else                                                                  \
        {                                                                     \
            g_tests_passed++;                                                 \
            fprintf(stdout, "PASS [%d] valid '%s' -> host='%s' port=%d\n",    \
                    g_tests_run, input, (const char*)host_.mb_str(), port_);  \
        }                                                                     \
    } while (0)

#define EXPECT_FAIL(input, substring)                                         \
    do {                                                                      \
        g_tests_run++;                                                        \
        wxString host_;                                                       \
        int      port_ = 0;                                                   \
        wxString err_  = wxLuaParseDebuggeeArg(wxT(input), host_, port_);     \
        if (err_.IsEmpty())                                                   \
        {                                                                     \
            g_tests_failed++;                                                 \
            fprintf(stderr, "FAIL [%d] %s:%d: input '%s' should be invalid "  \
                    "but was accepted (host='%s', port=%d)\n",                \
                    g_tests_run, __FILE__, __LINE__, input,                   \
                    (const char*)host_.mb_str(), port_);                      \
        }                                                                     \
        else if (!err_.Contains(wxT(substring)))                              \
        {                                                                     \
            g_tests_failed++;                                                 \
            fprintf(stderr, "FAIL [%d] %s:%d: input '%s': error message "     \
                    "does not contain '%s'. Got: %s\n",                       \
                    g_tests_run, __FILE__, __LINE__, input, substring,        \
                    (const char*)err_.mb_str());                              \
        }                                                                     \
        else                                                                  \
        {                                                                     \
            g_tests_passed++;                                                 \
            fprintf(stdout, "PASS [%d] invalid '%s' -> '%s'\n",               \
                    g_tests_run, input, (const char*)err_.mb_str());          \
        }                                                                     \
    } while (0)

// ---------------------------------------------------------------------------
// wxAppConsole — no GUI needed for pure parsing tests
// ---------------------------------------------------------------------------

class TestApp : public wxAppConsole
{
public:
    virtual bool OnInit() wxOVERRIDE
    {
        fprintf(stdout, "=== wxLuaParseDebuggeeArg regression tests ===\n\n");

        // ---- valid inputs ----
        fprintf(stdout, "--- valid inputs ---\n");

        EXPECT_OK("localhost:1234",   "localhost",   1234);
        EXPECT_OK("127.0.0.1:5678",  "127.0.0.1",  5678);
        EXPECT_OK("my-host:80",       "my-host",     80);
        EXPECT_OK("my_host:443",      "my_host",    443);
        EXPECT_OK("a:1",              "a",            1);          // min port
        EXPECT_OK("host:65535",       "host",     65535);          // max port

        // IPv6 with bracket notation (split on last colon)
        EXPECT_OK("[::1]:1234",       "[::1]",     1234);
        EXPECT_OK("[fe80::1]:9999",   "[fe80::1]", 9999);

        // ---- invalid inputs: missing separator ----
        fprintf(stdout, "\n--- invalid: missing separator ---\n");

        EXPECT_FAIL("",              "missing ':'");   // empty string
        EXPECT_FAIL("localhost",     "missing ':'");   // no colon at all
        EXPECT_FAIL("12345",         "missing ':'");   // digits only, no colon
        EXPECT_FAIL("hostport",      "missing ':'");

        // ---- invalid inputs: empty host ----
        fprintf(stdout, "\n--- invalid: empty host ---\n");

        EXPECT_FAIL(":1234",         "host name is empty");
        EXPECT_FAIL(":0",            "host name is empty");

        // ---- invalid inputs: empty port ----
        fprintf(stdout, "\n--- invalid: empty port ---\n");

        EXPECT_FAIL("localhost:",    "port is empty");
        EXPECT_FAIL("host:",         "port is empty");

        // ---- invalid inputs: non-numeric port ----
        fprintf(stdout, "\n--- invalid: non-numeric port ---\n");

        EXPECT_FAIL("localhost:abc",     "not a valid number");
        EXPECT_FAIL("host:12.5",         "not a valid number");
        EXPECT_FAIL("host:12x",          "not a valid number");
        EXPECT_FAIL("host:port",         "not a valid number");
        EXPECT_FAIL("host:+1234",        "not a valid number");  // leading +

        // ---- invalid inputs: port out of range ----
        fprintf(stdout, "\n--- invalid: port out of range ---\n");

        EXPECT_FAIL("host:0",        "out of range");
        EXPECT_FAIL("host:-1",       "not a valid number");  // caught by sign check
        EXPECT_FAIL("host:65536",    "out of range");
        EXPECT_FAIL("host:99999",    "out of range");
        EXPECT_FAIL("host:100000",   "out of range");

        // ---- summary ----
        fprintf(stdout,
                "\n=== Results: %d/%d passed, %d failed ===\n",
                g_tests_passed, g_tests_run, g_tests_failed);

        return false; // return false to exit immediately (no main loop)
    }

    virtual int OnExit() wxOVERRIDE
    {
        return g_tests_failed;
    }
};

IMPLEMENT_APP_CONSOLE(TestApp)
