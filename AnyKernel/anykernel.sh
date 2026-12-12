### Snady Kernel v1 - sand edition AnyKernel3 ramdisk mod
### Device: Xiaomi Redmi Y2 / Redmi S2 (ysl / msm8953)

### AnyKernel setup
# global properties
properties() { '
kernel.string=Snady Kernel v1 (ysl / msm8953)
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=ysl
device.name2=YSL
device.name3=mi8953
device.name4=Mi8953
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties


### AnyKernel install
## boot files attributes
boot_attributes() {
set_perm_recursive 0 0 755 644 $RAMDISK/*;
set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
} # end attributes

# boot shell variables
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=0;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

## sand storm splash
VARIANT="KSU";
[ -f variant ] && VARIANT=$(cat variant);
ui_print " ";
ui_print "  >  kernel : 4.19.325   device : ysl   blend : $VARIANT";
ui_print "  >  a dry wind moves over the dunes...";
ui_print " ";

dump_boot;

# memory / I/O tuning, appended to init.rc exactly once
if [ -f init.rc ]; then
  append_file init.rc "Snady Kernel v1 - memory & I/O tuning" snady_vm_tuning;
else
  ui_print "  !  init.rc not found, skipping memory tuning";
fi;

write_boot;
## end boot install

## dunes settle
ui_print " ";
ui_print "  .    .     .      .    .    .";
ui_print "     .      .   .      .   .";
ui_print "  ~  grains at rest, image written";
ui_print " ";
ui_print "  Snady Kernel v1 flashed by Priyanshu (@Priyanshu64875)";
ui_print " ";
