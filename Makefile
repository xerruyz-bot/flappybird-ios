ARCHS = arm64
TARGET = iphone:clang:latest:14.0
FINALPACKAGE = 1

THEOS_PROJECT_NAME = flappybird-ios
TWEAK_NAME = flappybird-ios

FlappyBirdIOS_FILES = FlappyBirdIOS.mm
FlappyBirdIOS_CFLAGS = -fobjc-arc

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk