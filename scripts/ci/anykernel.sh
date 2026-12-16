### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## Configured for Xiaomi POCO M5 / Redmi 11 Prime 4G (rock / stone - MT6789)

### AnyKernel setup
# global properties
properties() { '
kernel.string=__KERNEL_STRING__
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=rock
device.name2=stone
device.name3=POCO M5
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
# boot shell variables (Android boot header v4 GKI layout)
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# boot install — use split_boot/flash_boot to replace kernel image without touching ramdisk
split_boot;
ui_print " ";
ui_print "  __FEATURES_LINE__";
ui_print " ";
flash_boot;
## end boot install
