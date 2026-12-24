.PHONY: test e2e uitest screenshots app install clean
test:
	swift test
# Drives a headless Firefox with throwaway profiles in a temporary home folder.
e2e:
	FOXKEEPER_E2E=1 swift test --filter FirefoxE2E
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
