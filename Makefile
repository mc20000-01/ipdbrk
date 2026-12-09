TARGET := iphone:clang:10.3:10.3
ARCHS := armv7
INSTALL_TARGET_PROCESSES := SpringBoard

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := PadStation

PadStation_FILES := main.m \
	PadPointer.m \
	PSDrawSettingsViewController.m \
	PSCalibrationViewController.m \
	PSEpub.m \
	PSBook.m \
	PSBookLibraryViewController.m \
	PSBookReaderViewController.m \
	PSBookSearchViewController.m \
	PSBluetoothLink.m \
	Theme.m \
	PSBluetoothViewController.m \
	MCMusicClient.m \
	MCAdminViewController.m \
	MCBrowseViewController.m \
	MCPlayer.m \
	PSKeychain.m \
	ReadViewController.m \
	DrawViewController.m \
	MusicViewController.m \
	NowPlayingViewController.m \
	MoreViewController.m
PadStation_FRAMEWORKS := UIKit Foundation CoreGraphics QuartzCore AVFoundation MediaPlayer SafariServices Security CoreBluetooth
PadStation_LIBRARIES := z
PadStation_CFLAGS := -fobjc-arc -fblocks -Wall
PadStation_LDFLAGS := -Wl,-U,_objc_msgSend_stret -lgcc_s.1
PadStation_INSTALL_PATH := /Applications

include $(THEOS_MAKE_PATH)/application.mk
