ARCHS = arm64
TARGET = iphone:clang:latest:14.0
FINALPACKAGE = 1

THEOS_PROJECT_NAME = flappybird-ios
TWEAK_NAME = flappybird_ios

flappybird_ios_FILES = FlappyBirdIOS.mm Cheats.c
flappybird_ios_CFLAGS = -fobjc-arc

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk