SCHEME       := DemoApp
PROJECT      := DemoApp/DemoApp.xcodeproj
TEST_PLAN    := DemoApp
DESTINATION  ?= platform=iOS Simulator,name=iPhone 17 Pro

# Load BEDROCK_API_KEY from .env if not already set in the environment
ifneq (,$(wildcard .env))
  include .env
  export
endif

.PHONY: ui-test

## Run DemoApp UI tests on the simulator.
## Override the destination with: make ui-test DESTINATION="platform=iOS Simulator,name=iPhone 17"
ui-test:
	xcodebuild test \
	  -project $(PROJECT) \
	  -scheme $(SCHEME) \
	  -testPlan $(TEST_PLAN) \
	  -only-testing DemoAppUITests \
	  -destination "$(DESTINATION)" \
	  -e BEDROCK_API_KEY="$(BEDROCK_API_KEY)"
