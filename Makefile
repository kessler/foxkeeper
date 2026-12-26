.PHONY: test e2e record-defaults uitest screenshots app install clean
test:
	swift test
# Drives a headless Firefox with throwaway profiles in a temporary home folder.
e2e:
	FOXKEEPER_E2E=1 swift test --filter FirefoxE2E
# After a Firefox update: writes down its default settings again.
record-defaults:
	FOXKEEPER_RECORD=1 swift test --filter RecordDefaults
uitest:
	./scripts/uitest.sh
screenshots:
	./scripts/screenshots.sh
app:
	./scripts/build-app.sh
install:
	./scripts/install.sh
clean:
	rm -rf .build build
