THEOS_DEVICE_IP =
TARGET = iphone:clang:latest:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ChessCheat
ChessCheat_FILES = Tweak.xm
ChessCheat_CFLAGS = -fobjc-arc -Wno-unused-variable -Wno-deprecated-declarations
# БЕЗ substrate — используем встроенный ObjC runtime
ChessCheat_LDFLAGS = -lobjc

include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_ID = com.chess.iphone
BUNDLE_FILTER = com.chess.iphone
