# File:		Makefile
# Purpose:	Build the wxLuaParseDebuggeeArg regression test
# Copyright: (c) 2025 wxLua contributors
# Licence:	wxWidgets licence

# ----------------------------------------------------------------------------
# Set path to root of wxLua
WXLUA_DIR = ..

# ----------------------------------------------------------------------------
# Include wxLua settings using wx-config for wxWidgets parameters

include $(WXLUA_DIR)/build/Makefile_wx-config.in

# ----------------------------------------------------------------------------

PROGRAM = test_debuggee_arg

SOURCES = test_debuggee_arg.cpp

OBJECTS  = $(SOURCES:.cpp=.o)
DEPFILES = $(OBJECTS:.o=.d)

# ----------------------------------------------------------------------------

.cpp.o:
	$(CXX) -c $(CXXFLAGS) $(APPEXTRADEFS) -o $@ $<

all: $(wxLuaALL_TARGETS) $(PROGRAM)

$(PROGRAM): $(OBJECTS)
	$(CXX) -o $@ $(OBJECTS) $(LDLIBS) $(APPEXTRALIBS)

# Convenience target: build and run the tests
check: $(PROGRAM)
	./$(PROGRAM)

clean:
	rm -f $(OBJECTS) $(DEPFILES) $(PROGRAM) core

# ----------------------------------------------------------------------------
# Include wxLua targets using wx-config for wxWidgets parameters

include $(WXLUA_DIR)/build/Makefile_wx-config_targets.in

-include $(DEPFILES)
