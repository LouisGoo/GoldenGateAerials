APP := build/金门海峡墙纸.app
CONTENTS := $(APP)/Contents
MANAGER := $(CONTENTS)/MacOS/GoldenGateManager
HELPER := $(CONTENTS)/Helpers/GoldenGateAerials
SOURCES := Sources/Pair.swift Sources/Manager.swift Sources/Watcher.swift
SWIFTC := xcrun swiftc
FLAGS := -swift-version 5

.PHONY: all build test check status clean
all: build

build: $(CONTENTS)/_CodeSignature/CodeResources
	codesign --verify --deep --strict "$(APP)"

$(CONTENTS)/_CodeSignature/CodeResources: $(SOURCES) Resources/Info.plist Makefile
	plutil -lint Resources/Info.plist
	mkdir -p "$(CONTENTS)/MacOS" "$(CONTENTS)/Helpers" "$(CONTENTS)/Resources/Source"
	cp Resources/Info.plist "$(CONTENTS)/Info.plist"
	cp $(SOURCES) "$(CONTENTS)/Resources/Source/"
	$(SWIFTC) $(FLAGS) -O Sources/Pair.swift Sources/Manager.swift -o "$(MANAGER)"
	$(SWIFTC) $(FLAGS) -O Sources/Pair.swift Sources/Watcher.swift -o "$(HELPER)"
	codesign --force --sign - --identifier local.GoldenGateAerials "$(HELPER)"
	codesign --force --sign - "$(APP)"

build/PairTests: Sources/Pair.swift Tests/PairTests.swift Makefile
	mkdir -p build
	$(SWIFTC) $(FLAGS) Sources/Pair.swift Tests/PairTests.swift -o "$@"

test: build/PairTests
	./build/PairTests

check: test build

status: build
	"$(MANAGER)" --status

clean:
	rm -rf -- "$(APP)" build/PairTests
