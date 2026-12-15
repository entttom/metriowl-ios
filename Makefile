# make check   everything CI runs: generated files up to date, build, all unit and UI tests on a simulator.
# make project writes MetriOwl.xcodeproj (XcodeGen); make open opens it.
.PHONY: project open check generated test test-ipad clean

project:
	xcodegen generate --quiet

open: project
	open MetriOwl.xcodeproj

generated:
	python3 scripts/operations.py --check
	python3 scripts/colors.py --check
	python3 scripts/l10n.py --check

test: project
	scripts/test.sh

test-ipad: project
	scripts/test-ipad.sh

check: generated test test-ipad

clean:
	rm -rf MetriOwl.xcodeproj build DerivedData
