.PHONY: test test-relaybar test-reader test-shared relaybar
test:
	./scripts/test.sh
test-relaybar:
	./scripts/test.sh relaybar
test-reader:
	./scripts/test.sh reader
test-shared:
	./scripts/test.sh shared
relaybar:
	./scripts/build-app.sh
