LOCAL_PATH := $(call my-dir)

ifeq ($(TARGET_DEVICE),a10eu)
include $(call all-subdir-makefiles,$(LOCAL_PATH))
endif
