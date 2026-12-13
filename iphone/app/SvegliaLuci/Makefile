# SvegliaLuci - tasti volume -> luci (Activator), iPhone 5 armv7 iOS 10.3.4
TARGET := iphone:clang:10.3:10.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = SpringBoard
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SvegliaLuci
SvegliaLuci_FILES = Listener.m
SvegliaLuci_FRAMEWORKS = Foundation UIKit AudioToolbox
SvegliaLuci_CFLAGS = -fobjc-arc -Wall

include $(THEOS_MAKE_PATH)/tweak.mk
