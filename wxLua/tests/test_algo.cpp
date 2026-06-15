// Standalone validation test for the wxLuaParseDebuggeeArg algorithm.
// This mirrors the exact logic in wxldtarg.cpp but uses std::string
// instead of wxString, so it can be compiled and run without wxWidgets.
//
// Build:  g++ -std=c++11 -o test_algo test_algo.cpp && ./test_algo
// Exit code 0 = all tests pass.

#include <string>
#include <cstdlib>
#include <cstdio>
#include <cerrno>

// ---- Minimal wxString-like wrapper for testing ----

using wxString = std::string;

static const int wxNOT_FOUND = -1;

// Simulate wxString::Find(ch, fromEnd)
static int wxFind(const wxString& s, char ch, bool fromEnd)
{
    if (fromEnd)
    {
        for (int i = (int)s.size() - 1; i >= 0; --i)
            if (s[i] == ch) return i;
        return wxNOT_FOUND;
    }
    else
    {
        for (int i = 0; i < (int)s.size(); ++i)
            if (s[i] == ch) return i;
        return wxNOT_FOUND;
    }
}

// Simulate wxString::Left(n)
static wxString wxLeft(const wxString& s, size_t n) { return s.substr(0, n); }

// Simulate wxString::Mid(from)
static wxString wxMid(const wxString& s, size_t from)
{
    if (from >= s.size()) return "";
    return s.substr(from);
}

// Simulate wxString::ToLong()
static bool wxToLong(const wxString& s, long* val)
{
    if (s.empty()) return false;
    char* end = nullptr;
    errno = 0;
    long v = strtol(s.c_str(), &end, 10);
    if (errno != 0 || end == s.c_str() || *end != '\0')
        return false;
    *val = v;
    return true;
}

// ---- The algorithm under test (mirrors wxLuaParseDebuggeeArg) ----

static wxString parseDebuggeeArg(const wxString& debugString,
                                 wxString& outHost, int& outPort)
{
    int lastColon = wxFind(debugString, ':', true);
    if (lastColon == wxNOT_FOUND)
    {
        return "Invalid debuggee argument '" + debugString +
               "': expected format host:port (missing ':' separator).";
    }

    wxString hostPart = wxLeft(debugString, lastColon);
    wxString portPart = wxMid(debugString, lastColon + 1);

    if (hostPart.empty())
    {
        return "Invalid debuggee argument '" + debugString +
               "': host name is empty. Expected format host:port.";
    }

    if (portPart.empty())
    {
        return "Invalid debuggee argument '" + debugString +
               "': port is empty. Expected format host:port.";
    }

    // Reject leading sign characters
    char firstCh = portPart[0];
    if (firstCh == '+' || firstCh == '-')
    {
        return "Invalid debuggee argument '" + debugString +
               "': port '" + portPart + "' is not a valid number.";
    }

    long portNumber = 0;
    if (!wxToLong(portPart, &portNumber))
    {
        return "Invalid debuggee argument '" + debugString +
               "': port '" + portPart + "' is not a valid number.";
    }

    if (portNumber < 1 || portNumber > 65535)
    {
        char buf[256];
        snprintf(buf, sizeof(buf),
                 "Invalid debuggee argument '%s': port %ld is out of range (1-65535).",
                 debugString.c_str(), portNumber);
        return buf;
    }

    outHost = hostPart;
    outPort = (int)portNumber;
    return ""; // success
}

// ---- Test harness ----

static int g_run = 0, g_pass = 0, g_fail = 0;

static void expectOk(const char* input, const char* expHost, int expPort,
                     int line)
{
    g_run++;
    wxString host; int port = 0;
    wxString err = parseDebuggeeArg(input, host, port);
    if (!err.empty())
    {
        g_fail++;
        fprintf(stderr, "FAIL [%d] line %d: '%s' should be valid, got: %s\n",
                g_run, line, input, err.c_str());
    }
    else if (host != expHost)
    {
        g_fail++;
        fprintf(stderr, "FAIL [%d] line %d: '%s' host expected '%s' got '%s'\n",
                g_run, line, input, expHost, host.c_str());
    }
    else if (port != expPort)
    {
        g_fail++;
        fprintf(stderr, "FAIL [%d] line %d: '%s' port expected %d got %d\n",
                g_run, line, input, expPort, port);
    }
    else
    {
        g_pass++;
        fprintf(stdout, "PASS [%d] valid '%s' -> host='%s' port=%d\n",
                g_run, input, host.c_str(), port);
    }
}

static void expectFail(const char* input, const char* substr, int line)
{
    g_run++;
    wxString host; int port = 0;
    wxString err = parseDebuggeeArg(input, host, port);
    if (err.empty())
    {
        g_fail++;
        fprintf(stderr, "FAIL [%d] line %d: '%s' should be invalid, but accepted "
                "(host='%s', port=%d)\n", g_run, line, input, host.c_str(), port);
    }
    else if (err.find(substr) == wxString::npos)
    {
        g_fail++;
        fprintf(stderr, "FAIL [%d] line %d: '%s' error should contain '%s', got: %s\n",
                g_run, line, input, substr, err.c_str());
    }
    else
    {
        g_pass++;
        fprintf(stdout, "PASS [%d] invalid '%s' -> %s\n",
                g_run, input, err.c_str());
    }
}

#define OK(in, h, p)      expectOk(in, h, p, __LINE__)
#define FAIL(in, substr)   expectFail(in, substr, __LINE__)

int main()
{
    printf("=== wxLuaParseDebuggeeArg algorithm validation ===\n\n");

    // Valid inputs
    printf("--- valid inputs ---\n");
    OK("localhost:1234",    "localhost",    1234);
    OK("127.0.0.1:5678",   "127.0.0.1",   5678);
    OK("my-host:80",        "my-host",      80);
    OK("my_host:443",       "my_host",     443);
    OK("a:1",               "a",             1);
    OK("host:65535",        "host",      65535);
    OK("[::1]:1234",        "[::1]",      1234);
    OK("[fe80::1]:9999",    "[fe80::1]",  9999);

    // Missing separator
    printf("\n--- invalid: missing separator ---\n");
    FAIL("",              "missing ':'");
    FAIL("localhost",     "missing ':'");
    FAIL("12345",         "missing ':'");
    FAIL("hostport",      "missing ':'");

    // Empty host
    printf("\n--- invalid: empty host ---\n");
    FAIL(":1234",         "host name is empty");
    FAIL(":0",            "host name is empty");

    // Empty port
    printf("\n--- invalid: empty port ---\n");
    FAIL("localhost:",    "port is empty");
    FAIL("host:",         "port is empty");

    // Non-numeric port
    printf("\n--- invalid: non-numeric port ---\n");
    FAIL("localhost:abc",  "not a valid number");
    FAIL("host:12.5",      "not a valid number");
    FAIL("host:12x",       "not a valid number");
    FAIL("host:port",      "not a valid number");
    FAIL("host:+1234",     "not a valid number");

    // Port out of range
    printf("\n--- invalid: port out of range ---\n");
    FAIL("host:0",         "out of range");
    FAIL("host:-1",        "not a valid number");  // caught by sign check
    FAIL("host:65536",     "out of range");
    FAIL("host:99999",     "out of range");
    FAIL("host:100000",    "out of range");

    // Server-generated format: exactly what StartClient() produces
    printf("\n--- server-generated format (what StartClient() sends) ---\n");
    OK("myhost:1561",      "myhost",    1561);
    OK("DESKTOP-ABC:49152","DESKTOP-ABC", 49152);

    printf("\n=== Results: %d/%d passed, %d failed ===\n",
           g_pass, g_run, g_fail);

    return g_fail ? 1 : 0;
}
