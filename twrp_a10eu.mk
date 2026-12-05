# TWRP product for Samsung Galaxy A21 (NTT docomo SC-42A, codename a10eu)

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/base.mk)
$(call inherit-product, vendor/twrp/config/common.mk)
$(call inherit-product, device/samsung/a10eu/device.mk)

PRODUCT_RELEASE_NAME := a10eu

PRODUCT_NAME := twrp_a10eu
PRODUCT_DEVICE := a10eu
PRODUCT_BRAND := samsung
PRODUCT_MODEL := SC-42A
PRODUCT_MANUFACTURER := samsung
PRODUCT_GMS_CLIENTID_BASE := android-samsung
