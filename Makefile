.PHONY: app run cli test clean

app:
	./scripts/build-app.sh

run: app
	open build/Offhand.app

cli:
	swift build -c release --product offhandctl
	@echo "CLI at $$(swift build -c release --show-bin-path)/offhandctl"

test:
	swift test

clean:
	rm -rf .build build
