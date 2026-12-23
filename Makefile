.PHONY: test e2e app install clean
test:
	swift test
# Drives a headless Firefox with throwaway profiles in a temporary home folder.
e2e:
	FOXKEEPER_E2E=1 swift test --filter FirefoxE2E
app:
	./scripts/build-app.sh
install:
	./scripts/install.sh
clean:
	rm -rf .build build
