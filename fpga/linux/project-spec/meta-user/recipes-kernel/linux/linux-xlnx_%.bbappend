FILESEXTRAPATHS:prepend := "${THISDIR}/${PN}:"

SRC_URI:append = " file://bsp.cfg"
KERNEL_FEATURES:append = " bsp.cfg"
SRC_URI += "file://user_2026-08-28-13-19-00.cfg \
            file://user_2026-08-28-14-44-00.cfg \
            file://user_2026-08-28-14-57-00.cfg \
            file://user_2026-08-28-15-29-00.cfg \
            file://user_2026-08-29-00-45-00.cfg \
            "

