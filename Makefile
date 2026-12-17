CXX := clang++
CXXFLAGS := -std=c++20 -O2 -Wall -Wextra -fPIC -ObjC++ -mmacosx-version-min=15.0
ARCHES := -arch x86_64 -arch arm64
LDFLAGS := -dynamiclib -framework Foundation -framework Metal

BUILD_DIR := build
TARGET := $(BUILD_DIR)/d3dmetal-apple7.dylib

.PHONY: all install install-plugin release pkg uninstall clean

all: $(TARGET)

$(TARGET): src/d3dmetal_apple7.mm
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $(ARCHES) $< -o $@ $(LDFLAGS)
	codesign -f -s - $@

install: $(TARGET)
	./scripts/install.sh

install-plugin: $(TARGET)
	./scripts/install.sh --no-steam

release pkg: $(TARGET)
	./scripts/build_release.sh

uninstall:
	./scripts/uninstall.sh

clean:
	rm -rf $(BUILD_DIR) dist
