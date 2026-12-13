# Sveglia - app per iPhone 5 (armv7, iOS 10.3.4, jailbreak Socket)
TARGET := iphone:clang:10.3:10.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Sveglia
# dpkg vecchio sull'iPhone: niente zstd/xz, usiamo gzip
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Sveglia
Sveglia_FILES = $(wildcard Sources/*.m) Sources/SVLeather.c
Sveglia_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation UserNotifications MediaPlayer
Sveglia_CFLAGS = -fobjc-arc -Wall -Wno-unused-variable
# firma finta con SHA-1 + SHA-256 (iOS 10 a 32 bit: SHA-1 come prima scelta)
# Ripiego se l'app non parte senza platform-application: make package SVEGLIA_PLATFORM=1
ifeq ($(SVEGLIA_PLATFORM),1)
Sveglia_CODESIGN_FLAGS = -Hsha1 -Hsha256 -Ich.isan.sveglia -Sentitlements-platform.plist
else
Sveglia_CODESIGN_FLAGS = -Hsha1 -Hsha256 -Ich.isan.sveglia -Sentitlements.plist
endif

include $(THEOS_MAKE_PATH)/application.mk
