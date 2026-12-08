TARGET := iphone:clang:10.3:10.3
ARCHS := armv7
INSTALL_TARGET_PROCESSES := SpringBoard

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := PadStation

PadStation_FILES := main.m
PadStation_FRAMEWORKS := UIKit Foundation WebKit CoreGraphics
PadStation_CFLAGS := -fobjc-arc
PadStation_LDFLAGS := -Wl,-U,_objc_msgSend_stret
PadStation_INSTALL_PATH := /Applications

include $(THEOS_MAKE_PATH)/application.mk
