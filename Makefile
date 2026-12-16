.PHONY: build universal package publish sync-tap run test preview screenshots profile

build:
	./Scripts/build.sh

universal:
	./Scripts/build.sh universal

package: universal
	./Scripts/package.sh

publish:
	./Scripts/publish.sh
	$(MAKE) sync-tap

sync-tap:
	python3 Scripts/update_tap.py

run: build
	open dist/DiskSee.app

test:
	./Scripts/test.sh

preview:
	./Scripts/build.sh debug
	.build/preview/DiskSee.app/Contents/MacOS/DiskSee --render

screenshots: preview
	mkdir -p Docs/Images
	cp .build/AppIcon.iconset/icon_128x128@2x.png Docs/Images/AppIcon.png
	cp .build/previews/dashboard.png Docs/Images/Overview.png
	cp .build/previews/dashboard-dark.png Docs/Images/Overview-Dark.png
	cp .build/previews/history-expanded.png Docs/Images/History.png
	cp .build/previews/growth.png Docs/Images/Growth.png
	cp .build/previews/menu-style.png Docs/Images/MenuStyles.png
	cp .build/previews/menu-style-dark.png Docs/Images/MenuStyles-Dark.png
	cp .build/previews/time-ranges.png Docs/Images/TimeRanges.png
	cp .build/previews/process-totals-dark.png Docs/Images/ProcessTotals.png

DURATION ?= 30
profile:
	swift Scripts/Measure.swift "$(DURATION)"
