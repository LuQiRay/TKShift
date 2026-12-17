TARGET := iphone:clang:latest:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = TKShiftHook
TKShiftHook_FILES = Tweak.x
TKShiftHook_CFLAGS = -fobjc-arc
TKShiftHook_FRAMEWORKS = Foundation CoreTelephony

include $(THEOS_MAKE_PATH)/tweak.mk
