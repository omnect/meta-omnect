FILESEXTRAPATHS:prepend := "${THISDIR}/linux:"

SRC_URI += "file://0001-feat-linux-imx-added-ramoops-for-tauril2.patch"

# Fix sporadic/console-timing-dependent eth0 naming race on Tauri-L: build the
# on-board Intel I210 (igb) as a module so FEC1 wins "eth0" and igb gets "eth1".
SRC_URI += "file://igb-as-module.cfg"

# The u-boot RAM timings of the phyCORE-i.MX8MM have only one frequency set
# point, and the kernel's DDR bus frequency scaling then corrupts memory under
# load on the phyGATE-Tauri-L.
# TODO: remove me, as soon as PHYTEC ships u-boot RAM timings (after phy25) or a kernel that fit together
SRC_URI += "file://disable-busfreq.cfg"
