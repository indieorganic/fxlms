SUMMARY = "ZU15MINI persistent static Ethernet configuration"
LICENSE = "CLOSED"
SRC_URI = "file://10-zu15-static.network"

do_install() {
    install -d ${D}${sysconfdir}/systemd/network
    install -m 0644 ${WORKDIR}/10-zu15-static.network ${D}${sysconfdir}/systemd/network/
}

FILES:${PN} = "${sysconfdir}/systemd/network/10-zu15-static.network"
CONFFILES:${PN} = "${sysconfdir}/systemd/network/10-zu15-static.network"
