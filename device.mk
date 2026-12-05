LOCAL_PATH := device/samsung/a10eu

# 純正は Android 10 出荷 / Android 11 提供 (SDK 30)
PRODUCT_SHIPPING_API_LEVEL := 29

# super (dynamic partitions)
PRODUCT_USE_DYNAMIC_PARTITIONS := true

# fastbootd (TW_INCLUDE_FASTBOOTD := true)
PRODUCT_PACKAGES += \
    fastbootd \
    android.hardware.fastboot@1.0-impl-mock

PRODUCT_PRODUCT_PROPERTIES += \
    ro.fastbootd.available=true
