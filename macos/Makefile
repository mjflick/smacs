STRADA       ?= strada
CLANG        ?= clang
STRADA_UI_DIR ?= /Users/mflickin/build/strada-ui
LIBUI_ROOT   ?= $(STRADA_UI_DIR)/libui
LIBUI_DIR    ?= $(LIBUI_ROOT)/vendor/libui-ng
LIBUI_A      ?= $(LIBUI_DIR)/build/meson-out/libui.a

LIBUI_CFLAGS  = -I$(LIBUI_DIR)
LIBUI_LDFLAGS = $(LIBUI_A) -Wl,-framework,Foundation -Wl,-framework,AppKit -lobjc

APP_BUNDLE = Smacs.app
APP_MACOS  = $(APP_BUNDLE)/Contents/MacOS
APP_RES    = $(APP_BUNDLE)/Contents/Resources

.PHONY: all app install clean

all: app

../smacs: ../smacs.strada ../lib/Smacs/*.strada
	$(MAKE) -C .. smacs

$(LIBUI_ROOT)/StradaGUI/LibUI.o $(LIBUI_A):
	$(MAKE) -C $(LIBUI_ROOT) lib

make_icon: make_icon.m
	$(CLANG) -O2 -framework Foundation -framework AppKit -framework CoreGraphics make_icon.m -o make_icon

AppIcon.icns: make_icon
	rm -rf Smacs.iconset
	./make_icon Smacs.iconset
	iconutil -c icns Smacs.iconset -o AppIcon.icns

macos_bridge.o: macos_bridge.m $(LIBUI_DIR)/ui.h
	$(CLANG) -O2 $(LIBUI_CFLAGS) -c macos_bridge.m -o macos_bridge.o

Smacs: smacs_gui.strada macos_bridge.o ../lib/Smacs/Term.strada ../lib/Smacs/Markdown.strada $(LIBUI_ROOT)/StradaGUI/LibUI.o $(LIBUI_A)
	$(STRADA) $(LIBUI_CFLAGS) smacs_gui.strada -o Smacs macos_bridge.o $(LIBUI_LDFLAGS)

app: ../smacs Smacs AppIcon.icns Info.plist
	rm -rf $(APP_BUNDLE)
	mkdir -p $(APP_MACOS) $(APP_RES)
	cp Smacs $(APP_MACOS)/Smacs
	cp ../smacs $(APP_MACOS)/smacs-core
	chmod 755 $(APP_MACOS)/Smacs $(APP_MACOS)/smacs-core
	cp Info.plist $(APP_BUNDLE)/Contents/Info.plist
	cp AppIcon.icns $(APP_RES)/AppIcon.icns
	cp -R ../syntax $(APP_RES)/syntax
	cp -R ../complete $(APP_RES)/complete
	cp ../smacsrc $(APP_RES)/smacsrc
	codesign --force --deep --sign - $(APP_BUNDLE)

install: app
	rm -rf /Applications/$(APP_BUNDLE)
	cp -R $(APP_BUNDLE) /Applications/$(APP_BUNDLE)

clean:
	rm -rf $(APP_BUNDLE) Smacs.iconset make_icon macos_bridge.o Smacs smacs_gui.c AppIcon.icns
